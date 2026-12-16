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
    #expect(past.resetCountdownText(from: now) == "Resetting soon")
}
