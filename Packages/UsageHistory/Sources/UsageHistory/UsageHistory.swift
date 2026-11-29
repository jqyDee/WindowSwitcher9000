//
//  UsageHistory.swift
//  UsageHistory
//
//  How often and how recently things (windows, apps) were used, as "frecency": every use counts 1,
//  and counts lose half their weight every `halfLife`. Old habits fade, and entries unused for
//  `maxAge` are dropped, so the history stays small and current.
//

import Foundation

public struct UsageHistory: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        /// Shown in Settings, e.g. "Safari" or "Safari — Apple".
        public var name: String
        /// The decayed use count as of `lastUsed`.
        public var count: Double
        public var lastUsed: Date
    }

    public static let halfLife: TimeInterval = 7 * 24 * 3600
    public static let maxAge: TimeInterval = 30 * 24 * 3600
    public static let maxEntries = 300

    public private(set) var entries: [String: Entry] = [:]

    public init() {}

    /// Counts one use of `key` at `date`.
    public mutating func record(_ key: String, name: String, at date: Date = .now) {
        let previous = frecency(of: key, at: date)
        entries[key] = Entry(name: name, count: previous + 1, lastUsed: max(date, entries[key]?.lastUsed ?? date))
        prune(at: date)
    }

    /// The use count of `key`, decayed to `date`: 0 if never used.
    public func frecency(of key: String, at date: Date = .now) -> Double {
        guard let entry = entries[key] else { return 0 }
        let age = max(date.timeIntervalSince(entry.lastUsed), 0)
        return entry.count * pow(0.5, age / Self.halfLife)
    }

    public func lastUsed(_ key: String) -> Date? { entries[key]?.lastUsed }

    /// Entries by frecency, highest first.
    public func top(_ count: Int, at date: Date = .now) -> [(key: String, entry: Entry, frecency: Double)] {
        entries.map { (key: $0.key, entry: $0.value, frecency: frecency(of: $0.key, at: date)) }
            .sorted { $0.frecency > $1.frecency }
            .prefix(count)
            .map { $0 }
    }

    /// Drops entries unused for `maxAge`, then the weakest beyond `maxEntries`.
    public mutating func prune(at date: Date = .now) {
        entries = entries.filter { date.timeIntervalSince($0.value.lastUsed) < Self.maxAge }
        if entries.count > Self.maxEntries {
            let keep = Set(top(Self.maxEntries, at: date).map(\.key))
            entries = entries.filter { keep.contains($0.key) }
        }
    }
}
