import Foundation

public struct QuotaBucket: Identifiable, Equatable {
    public let id: String
    public let label: String
    public let usedPercent: Double
    public let resetTime: Date?
    public let resetLabel: String?
    
    public init(id: String, label: String, usedPercent: Double, resetTime: Date? = nil, resetLabel: String? = nil) {
        self.id = id
        self.label = label
        self.usedPercent = min(max(usedPercent, 0.0), 100.0)
        self.resetTime = resetTime
        self.resetLabel = resetLabel
    }
    
    public func resetCountdownText(from now: Date = Date()) -> String? {
        guard let resetTime = resetTime else { return resetLabel }
        let interval = resetTime.timeIntervalSince(now)
        if interval <= 0 {
            return "Resets in 0m"
        }
        let seconds = Int(interval)
        let days = seconds / 86400
        let hours = (seconds % 86400) / 3600
        let minutes = (seconds % 3600) / 60
        
        if days > 0 {
            return "Resets in \(days)d \(hours)h"
        } else if hours > 0 {
            return "Resets in \(hours)h \(minutes)m"
        } else if minutes > 0 {
            return "Resets in \(minutes)m"
        } else {
            return "Resets in <1m"
        }
    }
    
    public func isResetExpired(at now: Date = Date()) -> Bool {
        guard let resetTime = resetTime else { return false }
        return resetTime <= now
    }
    
    /// Returns the effective usage percentage at `now`. Once `resetTime` has elapsed,
    /// the prior window has reset and should render as 0% instead of staying stuck full.
    public func effectiveUsedPercent(at now: Date = Date()) -> Double {
        isResetExpired(at: now) ? 0.0 : usedPercent
    }
}

public struct QuotaGroup: Identifiable, Equatable {
    public let id: String
    public let title: String
    public let buckets: [QuotaBucket]
    
    public init(id: String, title: String, buckets: [QuotaBucket]) {
        self.id = id
        self.title = title
        self.buckets = buckets
    }
}

public struct TokenUsageSummary: Equatable {
    public let todayTokens: Int
    public let weeklyTokens: Int
    public let todayRequests: Int
    public let weeklyRequests: Int
    
    public init(todayTokens: Int, weeklyTokens: Int, todayRequests: Int, weeklyRequests: Int) {
        self.todayTokens = todayTokens
        self.weeklyTokens = weeklyTokens
        self.todayRequests = todayRequests
        self.weeklyRequests = weeklyRequests
    }
}

public struct MenuBarQuotaMetrics: Equatable {
    public let weeklyPercent: Double?
    public let hourlyPercent: Double?
    
    public init(weeklyPercent: Double? = nil, hourlyPercent: Double? = nil) {
        self.weeklyPercent = weeklyPercent
        self.hourlyPercent = hourlyPercent
    }
    
    public var isAvailable: Bool {
        weeklyPercent != nil || hourlyPercent != nil
    }
}

public enum ProviderStatus: Equatable {
    case loaded(plan: String?, account: String?, groups: [QuotaGroup], note: String? = nil)
    case tokenFallback(summary: TokenUsageSummary, note: String)
    case needsSignIn(message: String)
    case unavailable(reason: String)
    
    public var maxUsedPercent: Double? {
        maxUsedPercent(at: Date())
    }
    
    public func maxUsedPercent(at now: Date) -> Double? {
        switch self {
        case .loaded(_, _, let groups, _):
            let values = groups.flatMap(\.buckets).map { $0.effectiveUsedPercent(at: now) }
            return values.max() ?? 0.0
        case .tokenFallback, .needsSignIn, .unavailable:
            return nil
        }
    }
    
    /// Split menu bar quotas for Antigravity (scoped to Gemini pools so Claude does not dominate):
    /// left half = Weekly, right half = 5-Hour.
    public func antigravityMenuBarQuotas(at now: Date = Date()) -> MenuBarQuotaMetrics {
        switch self {
        case .loaded(_, _, let groups, _):
            let buckets = groups.flatMap(\.buckets)
            let geminiBuckets = buckets.filter { bucket in
                bucket.id.hasPrefix("agy-gemini-pool") || bucket.label.lowercased().contains("gemini")
            }
            guard !geminiBuckets.isEmpty else { return MenuBarQuotaMetrics() }
            
            let fiveHour = geminiBuckets.first(where: {
                let text = "\($0.id) \($0.label)".lowercased()
                return $0.id == "agy-gemini-pool-5h" || text.contains("5-hour") || text.contains("5h")
            })
            let weekly = geminiBuckets.first(where: {
                let text = "\($0.id) \($0.label)".lowercased()
                return $0.id == "agy-gemini-pool-weekly" || text.contains("week") || text.contains("7-day") || text.contains("7d")
            })
            
            if fiveHour != nil || weekly != nil {
                return MenuBarQuotaMetrics(
                    weeklyPercent: weekly?.effectiveUsedPercent(at: now),
                    hourlyPercent: fiveHour?.effectiveUsedPercent(at: now)
                )
            }
            return MenuBarQuotaMetrics(
                weeklyPercent: nil,
                hourlyPercent: geminiBuckets.map { $0.effectiveUsedPercent(at: now) }.max()
            )
        case .tokenFallback, .needsSignIn, .unavailable:
            return MenuBarQuotaMetrics()
        }
    }
    
    /// Menu bar percentage for Antigravity, scoped to Gemini models (preferring the 5-hour bucket)
    /// so Claude quota usage and slow-moving weekly quotas do not dominate the indicator.
    public var antigravityMenuBarUsedPercent: Double? {
        antigravityMenuBarUsedPercent(at: Date())
    }
    
    public func antigravityMenuBarUsedPercent(at now: Date) -> Double? {
        let quotas = antigravityMenuBarQuotas(at: now)
        return quotas.hourlyPercent ?? quotas.weeklyPercent
    }
    
    /// Split menu bar quotas for Gemini: left half = Weekly, right half = 5-Hour.
    public func geminiMenuBarQuotas(at now: Date = Date()) -> MenuBarQuotaMetrics {
        switch self {
        case .loaded(_, _, let groups, _):
            let buckets = groups.flatMap(\.buckets)
            guard !buckets.isEmpty else { return MenuBarQuotaMetrics() }
            
            let fiveHour = buckets.first(where: {
                let text = "\($0.id) \($0.label)".lowercased()
                return $0.id == "gemini-app-5h" || text.contains("5-hour") || text.contains("5h")
            })
            let weekly = buckets.first(where: {
                let text = "\($0.id) \($0.label)".lowercased()
                return $0.id == "gemini-app-weekly" || text.contains("week") || text.contains("7-day") || text.contains("7d")
            })
            
            if fiveHour != nil || weekly != nil {
                return MenuBarQuotaMetrics(
                    weeklyPercent: weekly?.effectiveUsedPercent(at: now),
                    hourlyPercent: fiveHour?.effectiveUsedPercent(at: now)
                )
            }
            return MenuBarQuotaMetrics(
                weeklyPercent: nil,
                hourlyPercent: buckets.map { $0.effectiveUsedPercent(at: now) }.max()
            )
        case .tokenFallback, .needsSignIn, .unavailable:
            return MenuBarQuotaMetrics()
        }
    }
    
    /// Menu bar percentage for Gemini, preferring the 5-hour bucket over weekly.
    public var geminiMenuBarUsedPercent: Double? {
        geminiMenuBarUsedPercent(at: Date())
    }
    
    public func geminiMenuBarUsedPercent(at now: Date) -> Double? {
        switch self {
        case .loaded(_, _, let groups, _):
            let buckets = groups.flatMap(\.buckets)
            guard !buckets.isEmpty else { return 0.0 }
            let quotas = geminiMenuBarQuotas(at: now)
            return quotas.hourlyPercent ?? quotas.weeklyPercent
        case .tokenFallback, .needsSignIn, .unavailable:
            return nil
        }
    }
    
    /// Returns true if any loaded bucket has a resetTime at or before `now`.
    public func hasExpiredReset(at now: Date = Date()) -> Bool {
        switch self {
        case .loaded(_, _, let groups, _):
            return groups.flatMap(\.buckets).contains { $0.isResetExpired(at: now) }
        case .tokenFallback, .needsSignIn, .unavailable:
            return false
        }
    }
    
    /// Returns the earliest upcoming resetTime strictly after `now` across all loaded buckets.
    public func nextUpcomingResetTime(after now: Date = Date()) -> Date? {
        switch self {
        case .loaded(_, _, let groups, _):
            return groups.flatMap(\.buckets)
                .compactMap(\.resetTime)
                .filter { $0 > now }
                .min()
        case .tokenFallback, .needsSignIn, .unavailable:
            return nil
        }
    }
}

public struct UsageResult: Equatable {
    public let antigravity: ProviderStatus
    public let gemini: ProviderStatus
    
    public init(antigravity: ProviderStatus, gemini: ProviderStatus) {
        self.antigravity = antigravity
        self.gemini = gemini
    }
}
