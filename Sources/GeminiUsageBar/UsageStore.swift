import Foundation
import AppKit
import Combine
import ServiceManagement

@MainActor
public final class UsageStore: ObservableObject {
    public static let refreshCooldown: TimeInterval = 60.0
    public static let expiredResetRetryCooldown: TimeInterval = 10.0
    public static let postResetRefreshBuffer: TimeInterval = 5.0
    public static let maxExpiredResetAutoRetries: Int = 3
    
    @Published public var antigravityStatus: ProviderStatus = .unavailable(reason: "Loading...")
    @Published public var geminiStatus: ProviderStatus = .unavailable(reason: "Loading...")
    
    @Published public var isRefreshing: Bool = false
    @Published public var isRefreshingAntigravity: Bool = false
    @Published public var isRefreshingGemini: Bool = false
    @Published public var lastUpdated: Date? = nil
    @Published public var launchAtLogin: Bool = false
    
    private let fetchAntigravity: @Sendable () async -> ProviderStatus
    private let fetchGemini: @Sendable () async -> ProviderStatus
    private let nowProvider: @Sendable () -> Date
    private let postResetBuffer: TimeInterval
    private let expiredResetRetryDelay: TimeInterval
    
    private var refreshTask: Task<Void, Never>?
    private var resetRefreshTask: Task<Void, Never>?
    private var expiredResetRetryCount: Int = 0
    private var wakeObserver: NSObjectProtocol?
    
    public convenience init() {
        self.init(
            fetchAntigravity: { await AntigravityUsageProvider.fetchUsage() },
            fetchGemini: { await GeminiUsageProvider.fetchUsage() },
            nowProvider: { Date() },
            postResetBuffer: Self.postResetRefreshBuffer,
            expiredResetRetryDelay: Self.expiredResetRetryCooldown,
            autoStart: true
        )
    }
    
    internal init(
        fetchAntigravity: @escaping @Sendable () async -> ProviderStatus,
        fetchGemini: @escaping @Sendable () async -> ProviderStatus,
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        postResetBuffer: TimeInterval? = nil,
        expiredResetRetryDelay: TimeInterval? = nil,
        autoStart: Bool = false
    ) {
        self.fetchAntigravity = fetchAntigravity
        self.fetchGemini = fetchGemini
        self.nowProvider = nowProvider
        self.postResetBuffer = postResetBuffer ?? Self.postResetRefreshBuffer
        self.expiredResetRetryDelay = expiredResetRetryDelay ?? Self.expiredResetRetryCooldown
        if autoStart {
            checkLaunchAtLoginStatus()
            observeSystemWake()
            refresh(force: true)
        }
    }
    
    public func cooldownSecondsRemaining(at now: Date? = nil) -> Int {
        let reference = now ?? nowProvider()
        guard let lastUpdated = lastUpdated else { return 0 }
        let elapsed = reference.timeIntervalSince(lastUpdated)
        if elapsed >= Self.refreshCooldown { return 0 }
        return max(1, Int(ceil(Self.refreshCooldown - elapsed)))
    }
    
    public func hasExpiredReset(at now: Date? = nil) -> Bool {
        let reference = now ?? nowProvider()
        return antigravityStatus.hasExpiredReset(at: reference)
            || geminiStatus.hasExpiredReset(at: reference)
    }
    
    public func shouldRefresh(force: Bool = false, at now: Date? = nil) -> Bool {
        let reference = now ?? nowProvider()
        guard !isRefreshing else { return false }
        if force { return true }
        if cooldownSecondsRemaining(at: reference) == 0 {
            return true
        }
        // If a cached bucket's reset time has already elapsed, bypass the 60s cooldown
        // (with a short retry floor) so clicking the menu bar does not stay stuck on "Resets in 0m".
        if hasExpiredReset(at: reference) {
            guard let lastUpdated = lastUpdated else { return true }
            return reference.timeIntervalSince(lastUpdated) >= Self.expiredResetRetryCooldown
        }
        return false
    }
    
    public func refresh(force: Bool = false) {
        performRefresh(force: force, isAutoRetry: false)
    }
    
    private func performRefresh(force: Bool, isAutoRetry: Bool) {
        guard shouldRefresh(force: force) else { return }
        
        if !isAutoRetry {
            expiredResetRetryCount = 0
        }
        
        isRefreshing = true
        isRefreshingAntigravity = true
        isRefreshingGemini = true
        resetRefreshTask?.cancel()
        resetRefreshTask = nil
        checkLaunchAtLoginStatus()
        
        let agyFetcher = fetchAntigravity
        let gemFetcher = fetchGemini
        
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            // Fetch both providers concurrently and publish each result as soon as it arrives
            // so fast local Antigravity data does not sit stale behind Gemini's WebView probe.
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    let result = await agyFetcher()
                    await MainActor.run { [weak self] in
                        guard !Task.isCancelled, let self = self else { return }
                        self.antigravityStatus = result
                        self.isRefreshingAntigravity = false
                    }
                }
                group.addTask {
                    let result = await gemFetcher()
                    await MainActor.run { [weak self] in
                        guard !Task.isCancelled, let self = self else { return }
                        self.geminiStatus = result
                        self.isRefreshingGemini = false
                    }
                }
            }
            
            guard !Task.isCancelled, let self = self else { return }
            self.lastUpdated = self.nowProvider()
            self.isRefreshing = false
            self.scheduleNextResetRefresh()
        }
    }
    
    internal func waitForCurrentRefresh() async {
        await refreshTask?.value
    }
    
    internal func handleSystemWake() {
        let now = nowProvider()
        if hasExpiredReset(at: now) || cooldownSecondsRemaining(at: now) == 0 {
            refresh(force: true)
        } else {
            scheduleNextResetRefresh()
        }
    }
    
    internal func nextUpcomingResetTime(after now: Date? = nil) -> Date? {
        let reference = now ?? nowProvider()
        return [
            antigravityStatus.nextUpcomingResetTime(after: reference),
            geminiStatus.nextUpcomingResetTime(after: reference)
        ].compactMap { $0 }.min()
    }
    
    private func scheduleNextResetRefresh() {
        resetRefreshTask?.cancel()
        resetRefreshTask = nil
        
        let now = nowProvider()
        let upcomingDelay = nextUpcomingResetTime(after: now)
            .map { max(0.05, $0.timeIntervalSince(now) + postResetBuffer) }
        
        // If a provider still returned an already-expired reset timestamp (e.g. stale cache
        // right after rollover), schedule a bounded backoff retry instead of waiting for the
        // next weekly reset.
        if hasExpiredReset(at: now) {
            if expiredResetRetryCount < Self.maxExpiredResetAutoRetries {
                expiredResetRetryCount += 1
                let backoff = expiredResetRetryDelay * Double(1 << (expiredResetRetryCount - 1))
                let delay = min(backoff, upcomingDelay ?? backoff)
                scheduleResetTask(after: max(0.05, delay), isAutoRetry: true)
                return
            }
        } else {
            expiredResetRetryCount = 0
        }
        
        guard let delay = upcomingDelay else { return }
        scheduleResetTask(after: delay, isAutoRetry: false)
    }
    
    private func scheduleResetTask(after delay: TimeInterval, isAutoRetry: Bool) {
        let nanos = UInt64(min(delay, Double(UInt64.max / 1_000_000_000)) * 1_000_000_000)
        resetRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self = self else { return }
            self.performRefresh(force: true, isAutoRetry: isAutoRetry)
        }
    }
    
    private func observeSystemWake() {
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.handleSystemWake()
            }
        }
    }
    
    public func checkLaunchAtLoginStatus() {
        if #available(macOS 13.0, *) {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }
    
    public func toggleLaunchAtLogin() {
        if #available(macOS 13.0, *) {
            do {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                    launchAtLogin = false
                } else {
                    try SMAppService.mainApp.register()
                    launchAtLogin = true
                }
            } catch {
                print("Failed to toggle launch at login:", error)
                launchAtLogin = SMAppService.mainApp.status == .enabled
            }
        }
    }
}
