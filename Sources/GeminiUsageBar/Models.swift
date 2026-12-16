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
        let seconds = Int(resetTime.timeIntervalSince(now))
        if seconds <= 0 {
            return "Resetting soon"
        }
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

public enum ProviderStatus: Equatable {
    case loaded(plan: String?, account: String?, groups: [QuotaGroup], note: String? = nil)
    case tokenFallback(summary: TokenUsageSummary, note: String)
    case needsSignIn(message: String)
    case unavailable(reason: String)
    
    public var maxUsedPercent: Double? {
        switch self {
        case .loaded(_, _, let groups, _):
            let values = groups.flatMap(\.buckets).map(\.usedPercent)
            return values.max() ?? 0.0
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
