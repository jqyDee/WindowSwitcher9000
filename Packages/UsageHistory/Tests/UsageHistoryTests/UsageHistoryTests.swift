import Foundation
import Testing
@testable import UsageHistory

@Suite("Usage history")
struct UsageHistoryTests {
    let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    let day: TimeInterval = 24 * 3600

    @Test func unknownKeysScoreZero() {
        #expect(UsageHistory().frecency(of: "x", at: start) == 0)
        #expect(UsageHistory().lastUsed("x") == nil)
    }

    @Test func eachUseCountsOne() {
        var history = UsageHistory()
        for _ in 0..<3 { history.record("a", name: "A", at: start) }
        #expect(history.frecency(of: "a", at: start) == 3)
        #expect(history.lastUsed("a") == start)
    }

    @Test("Counts halve every half-life")
    func decay() {
        var history = UsageHistory()
        for _ in 0..<4 { history.record("a", name: "A", at: start) }
        #expect(abs(history.frecency(of: "a", at: start + UsageHistory.halfLife) - 2) < 1e-9)
        #expect(abs(history.frecency(of: "a", at: start + 2 * UsageHistory.halfLife) - 1) < 1e-9)
    }

    @Test("A new use adds to the decayed count")
    func recordAfterDecay() {
        var history = UsageHistory()
        history.record("a", name: "A", at: start)
        history.record("a", name: "A", at: start + UsageHistory.halfLife)
        #expect(abs(history.frecency(of: "a", at: start + UsageHistory.halfLife) - 1.5) < 1e-9)
    }

    @Test("Recent use beats old heavy use")
    func recencyMatters() {
        var history = UsageHistory()
        for _ in 0..<10 { history.record("old", name: "Old", at: start) }
        for _ in 0..<3 { history.record("new", name: "New", at: start + 25 * day) }
        let now = start + 25 * day
        #expect(history.frecency(of: "new", at: now) > history.frecency(of: "old", at: now))
        #expect(history.top(1, at: now).first?.key == "new")
    }

    @Test("Entries unused for 30 days are dropped")
    func pruneByAge() {
        var history = UsageHistory()
        history.record("old", name: "Old", at: start)
        history.record("new", name: "New", at: start + 31 * day)
        #expect(history.entries.keys.sorted() == ["new"])
    }

    @Test("At most maxEntries are kept, the weakest go")
    func pruneByCount() {
        var history = UsageHistory()
        history.record("strong", name: "S", at: start)
        history.record("strong", name: "S", at: start)
        for i in 0..<UsageHistory.maxEntries { history.record("k\(i)", name: "K", at: start) }
        #expect(history.entries.count == UsageHistory.maxEntries)
        #expect(history.entries["strong"] != nil)
    }

    @Test func roundTripsThroughJSON() throws {
        var history = UsageHistory()
        history.record("a", name: "A", at: start)
        let decoded = try JSONDecoder().decode(UsageHistory.self, from: JSONEncoder().encode(history))
        #expect(decoded == history)
    }
}
