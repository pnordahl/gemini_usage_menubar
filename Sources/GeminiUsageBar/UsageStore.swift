import Foundation
import AppKit
import Combine
import ServiceManagement

@MainActor
public final class UsageStore: ObservableObject {
    public static let refreshCooldown: TimeInterval = 60.0
    public static let expiredResetRetryCooldown: TimeInterval = 10.0
    public static let postResetRefreshBuffer: TimeInterval = 5.0
    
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
    
    private var refreshTask: Task<Void, Never>?
    private var resetRefreshTask: Task<Void, Never>?
    private var wakeObserver: NSObjectProtocol?
    
    public convenience init() {
        self.init(
            fetchAntigravity: { await AntigravityUsageProvider.fetchUsage() },
            fetchGemini: { await GeminiUsageProvider.fetchUsage() },
            nowProvider: { Date() },
            postResetBuffer: Self.postResetRefreshBuffer,
            autoStart: true
        )
    }
    
    internal init(
        fetchAntigravity: @escaping @Sendable () async -> ProviderStatus,
        fetchGemini: @escaping @Sendable () async -> ProviderStatus,
        nowProvider: @escaping @Sendable () -> Date = { Date() },
        postResetBuffer: TimeInterval? = nil,
        autoStart: Bool = false
    ) {
        self.fetchAntigravity = fetchAntigravity
        self.fetchGemini = fetchGemini
        self.nowProvider = nowProvider
        self.postResetBuffer = postResetBuffer ?? Self.postResetRefreshBuffer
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
        guard shouldRefresh(force: force) else { return }
        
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
        guard let nextReset = nextUpcomingResetTime(after: now) else { return }
        let delay = max(0.05, nextReset.timeIntervalSince(now) + postResetBuffer)
        let nanos = UInt64(min(delay, Double(UInt64.max / 1_000_000_000)) * 1_000_000_000)
        
        resetRefreshTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, let self = self else { return }
            self.refresh(force: true)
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
