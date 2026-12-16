import Foundation
import Combine
import ServiceManagement

@MainActor
public final class UsageStore: ObservableObject {
    public static let refreshCooldown: TimeInterval = 60.0
    
    @Published public var antigravityStatus: ProviderStatus = .unavailable(reason: "Loading...")
    @Published public var geminiStatus: ProviderStatus = .unavailable(reason: "Loading...")
    
    @Published public var isRefreshing: Bool = false
    @Published public var lastUpdated: Date? = nil
    @Published public var launchAtLogin: Bool = false
    
    private var refreshTask: Task<Void, Never>?
    
    public init() {
        checkLaunchAtLoginStatus()
        refresh(force: true)
    }
    
    public func cooldownSecondsRemaining(at now: Date = Date()) -> Int {
        guard let lastUpdated = lastUpdated else { return 0 }
        let elapsed = now.timeIntervalSince(lastUpdated)
        if elapsed >= Self.refreshCooldown { return 0 }
        return max(1, Int(ceil(Self.refreshCooldown - elapsed)))
    }
    
    public func refresh(force: Bool = false) {
        guard !isRefreshing else { return }
        if !force, cooldownSecondsRemaining() > 0 {
            return
        }
        
        isRefreshing = true
        checkLaunchAtLoginStatus()
        
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            async let agy = AntigravityUsageProvider.fetchUsage()
            async let gem = GeminiUsageProvider.fetchUsage()
            let (agyResult, gemResult) = await (agy, gem)
            
            guard !Task.isCancelled, let self = self else { return }
            self.antigravityStatus = agyResult
            self.geminiStatus = gemResult
            self.lastUpdated = Date()
            self.isRefreshing = false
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
