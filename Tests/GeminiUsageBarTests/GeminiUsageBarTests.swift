import Testing
@testable import GeminiUsageBar

@Test func quotaBucketClampsPercentUsed() async throws {
    let low = QuotaBucket(id: "a", label: "5-Hour", usedPercent: -12)
    let high = QuotaBucket(id: "b", label: "Weekly", usedPercent: 145)
    #expect(low.usedPercent == 0)
    #expect(high.usedPercent == 100)
}

@Test func quotaBucketFormatsResetCountdown() async throws {
    let now = Date(timeIntervalSince1970: 1_700_000_000)
    let in2h15m = QuotaBucket(id: "a", label: "5-Hour", usedPercent: 40, resetTime: now.addingTimeInterval(2 * 3600 + 15 * 60))
    let in3d4h = QuotaBucket(id: "b", label: "Weekly", usedPercent: 75, resetTime: now.addingTimeInterval(3 * 86400 + 4 * 3600))
    let past = QuotaBucket(id: "c", label: "5-Hour", usedPercent: 100, resetTime: now.addingTimeInterval(-10))

    #expect(in2h15m.resetCountdownText(from: now) == "Resets in 2h 15m")
    #expect(in3d4h.resetCountdownText(from: now) == "Resets in 3d 4h")
    #expect(past.resetCountdownText(from: now) == "Resets in 0m")
}

@Test func antigravityMenuBarPrefersGeminiFiveHourAndIgnoresClaude() async throws {
    let group = QuotaGroup(
        id: "agy-pools",
        title: "Quota Pools",
        buckets: [
            QuotaBucket(id: "agy-gemini-pool-5h", label: "Gemini (5-Hour)", usedPercent: 18),
            QuotaBucket(id: "agy-gemini-pool-weekly", label: "Gemini (Weekly)", usedPercent: 45),
            QuotaBucket(id: "agy-claude-pool-5h", label: "Claude (5-Hour)", usedPercent: 0),
            QuotaBucket(id: "agy-claude-pool-weekly", label: "Claude (Weekly)", usedPercent: 80)
        ]
    )
    let status = ProviderStatus.loaded(plan: "Pro", account: nil, groups: [group])
    #expect(status.antigravityMenuBarUsedPercent == 18)
    #expect(status.maxUsedPercent == 80)
}

@Test func antigravityMenuBarFallsBackToGeminiWeeklyWhenFiveHourMissing() async throws {
    let group = QuotaGroup(
        id: "agy-pools",
        title: "Quota Pools",
        buckets: [
            QuotaBucket(id: "agy-gemini-pool-weekly", label: "Gemini (Weekly)", usedPercent: 22),
            QuotaBucket(id: "agy-claude-pool-5h", label: "Claude (5-Hour)", usedPercent: 80)
        ]
    )
    let status = ProviderStatus.loaded(plan: "Pro", account: nil, groups: [group])
    #expect(status.antigravityMenuBarUsedPercent == 22)
}

@Test func antigravityMenuBarReturnsNilWhenOnlyClaudeExists() async throws {
    let group = QuotaGroup(
        id: "agy-pools",
        title: "Quota Pools",
        buckets: [
            QuotaBucket(id: "agy-claude-pool-weekly", label: "Claude (Weekly)", usedPercent: 50)
        ]
    )
    let status = ProviderStatus.loaded(plan: "Pro", account: nil, groups: [group])
    #expect(status.antigravityMenuBarUsedPercent == nil)
}

@Test func geminiMenuBarPrefersFiveHourBucket() async throws {
    let group = QuotaGroup(
        id: "gemini-app",
        title: "Usage Limits",
        buckets: [
            QuotaBucket(id: "gemini-app-5h", label: "5-Hour", usedPercent: 12),
            QuotaBucket(id: "gemini-app-weekly", label: "Weekly", usedPercent: 64)
        ]
    )
    let status = ProviderStatus.loaded(plan: "Pro", account: nil, groups: [group])
    #expect(status.geminiMenuBarUsedPercent == 12)
}

@Test func geminiMenuBarFallsBackToMaxWhenFiveHourMissing() async throws {
    let group = QuotaGroup(
        id: "gemini-app",
        title: "Usage Limits",
        buckets: [
            QuotaBucket(id: "gemini-app-weekly", label: "Weekly", usedPercent: 64)
        ]
    )
    let status = ProviderStatus.loaded(plan: "Pro", account: nil, groups: [group])
    #expect(status.geminiMenuBarUsedPercent == 64)
}
