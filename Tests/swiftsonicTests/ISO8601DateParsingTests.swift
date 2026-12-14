// ISO8601DateParsingTests.swift — SwiftSonicTests
//
// Freezes the accepted date formats of the response decoder (ISO8601DateParsing).
// The reference is the strategy the client used before: an ISO8601DateFormatter
// with [.withInternetDateTime, .withFractionalSeconds], then one with
// [.withInternetDateTime]. Every input must give the same Date, bit for bit, or
// fail the same way.

import Testing
import Foundation
@testable import SwiftSonic

// MARK: - Reference

/// The pre-existing strategy, kept verbatim as the oracle.
private func referenceParse(_ string: String) -> Date? {
    let withFractional = ISO8601DateFormatter()
    withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    if let date = withFractional.date(from: string) { return date }
    let basic = ISO8601DateFormatter()
    basic.formatOptions = [.withInternetDateTime]
    return basic.date(from: string)
}

/// The same oracle with its formatters built once, for the large corpus (building
/// them per string costs about a millisecond each).
private final class CachedReference: @unchecked Sendable {
    let withFractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()
    let basic: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
    func parse(_ string: String) -> Date? {
        withFractional.date(from: string) ?? basic.date(from: string)
    }
}

private func sameDate(_ lhs: Date?, _ rhs: Date?) -> Bool {
    switch (lhs, rhs) {
    case (nil, nil): return true
    case let (l?, r?):
        return l.timeIntervalSinceReferenceDate.bitPattern == r.timeIntervalSinceReferenceDate.bitPattern
    default: return false
    }
}

/// Deterministic generator so a failing corpus entry reproduces.
private struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

// MARK: - Tests

@Suite("ISO 8601 date parsing")
struct ISO8601DateParsingTests {

    /// Shapes seen from servers, plus the formatter's edge cases and quirks.
    static let samples: [String] = [
        // Accepted
        "2026-10-01T12:34:56Z",
        "2026-10-01T12:34:56.7Z",
        "2026-10-01T12:34:56.78Z",
        "2026-10-01T12:34:56.789Z",
        "2026-10-01T12:34:56.7891Z",
        "2026-04-16T01:58:42.961446802Z",          // Navidrome, nanoseconds
        "2026-10-01T12:34:56.000000000Z",
        "2026-10-01T12:34:56.9999Z",
        "1898-03-25T13:49:10.8412330234Z",         // ten digits: the formatter overflows
        "2026-10-01T12:34:56.12345678901234Z",
        "2026-10-01T12:34:56+02:00",
        "2026-10-01T12:34:56.123-05:30",
        "2026-10-01T12:34:56.123456789+01:00",
        "2026-10-01T12:34:56-00:00",
        "2026-10-01T12:34:56+14:00",
        "2024-02-29T23:59:59Z",                    // leap day
        "2000-02-29T00:00:00Z",
        "1970-01-01T00:00:00Z",
        "1969-12-31T23:59:59.999Z",
        "1600-01-01T00:00:00Z",
        "9999-12-31T23:59:59.999Z",
        // Accepted by the formatter only through its own leniency (fallback path)
        "2026-10-01T12:34:56+0200",
        "2026-10-01T12:34:56+02",
        "2026-02-30T00:00:00Z",                    // rolled over to March
        "2026-10-01T24:00:00Z",
        " 2026-10-01T12:34:56Z",
        "2026-10-01T12:34:56Zjunk",
        "2026-10-01T12:34:56GMT",
        "2026-10-01T12:34:56UTC",
        "2026-10-01T12:34:56+25:00",
        "2026-1-1T1:2:3Z",
        "-2026-10-01T12:34:56Z",
        "0001-01-01T00:00:00Z",                    // Julian calendar
        "1582-10-10T00:00:00Z",
        "2023-02-29T00:00:00Z",
        // Rejected
        "2026-10-01 12:34:56Z",
        "2026-10-01t12:34:56z",
        "2026-10-01T12:34:56",
        "2026-10-01",
        "2026-13-01T00:00:00Z",
        "2026-10-01T23:59:60Z",
        "20261001T123456Z",
        "2026-10-01T12:34Z",
        "2026-10-01T12:34:56.Z",
        "2026-10-01T12:34:56,789Z",
        "not-a-date",
        " ",
    ]

    @Test("every sample parses exactly as the formatters do", arguments: samples)
    func matchesReference(_ sample: String) {
        let expected = referenceParse(sample)
        let actual = ISO8601DateParsing.parse(sample)
        #expect(sameDate(actual, expected), "\(sample): got \(String(describing: actual)), expected \(String(describing: expected))")
    }

    @Test("a generated corpus parses exactly as the formatters do")
    func corpusMatchesReference() {
        let reference = CachedReference()
        var rng = SplitMix64(state: 0x5EED)
        var fastHits = 0
        var mismatches: [String] = []
        for _ in 0 ..< 40_000 {
            let year = Int.random(in: 1500 ... 9999, using: &rng)
            let month = Int.random(in: 0 ... 13, using: &rng)
            let day = Int.random(in: 0 ... 32, using: &rng)
            let hour = Int.random(in: 0 ... 24, using: &rng)
            let minute = Int.random(in: 0 ... 60, using: &rng)
            let second = Int.random(in: 0 ... 60, using: &rng)
            var string = String(format: "%04d-%02d-%02dT%02d:%02d:%02d", year, month, day, hour, minute, second)
            let fractionLength = Int.random(in: 0 ... 10, using: &rng)
            if fractionLength > 0 {
                string += "." + (0 ..< fractionLength).map { _ in String(Int.random(in: 0 ... 9, using: &rng)) }.joined()
            }
            switch Int.random(in: 0 ... 3, using: &rng) {
            case 0, 1: string += "Z"
            case 2: string += String(format: "+%02d:%02d", Int.random(in: 0 ... 15, using: &rng), Int.random(in: 0 ... 60, using: &rng))
            default: string += String(format: "-%02d:%02d", Int.random(in: 0 ... 15, using: &rng), Int.random(in: 0 ... 60, using: &rng))
            }
            if ISO8601DateParsing.fastParse(string) != nil { fastHits += 1 }
            if !sameDate(ISO8601DateParsing.parse(string), reference.parse(string)) {
                mismatches.append(string)
            }
        }
        #expect(mismatches.isEmpty, "first mismatches: \(mismatches.prefix(5))")
        // The corpus must exercise the fast path, or it proves nothing about it.
        #expect(fastHits > 20_000)
    }

    @Test("the shapes servers send take the fast path")
    func commonShapesAreFast() {
        #expect(ISO8601DateParsing.fastParse("2026-04-16T01:58:42.961446802Z") != nil)
        #expect(ISO8601DateParsing.fastParse("2026-10-01T12:34:56Z") != nil)
        #expect(ISO8601DateParsing.fastParse("2026-10-01T12:34:56.123+01:00") != nil)
    }

    @Test("a date decodes through the client in every accepted shape")
    func decodesThroughClient() async throws {
        for sample in ["2026-10-01T12:34:56Z", "2026-10-01T12:34:56.789Z", "2026-10-01T14:34:56+02:00", "2026-10-01T14:34:56+0200"] {
            let json = """
            {"subsonic-response": {"status": "ok", "version": "1.16.1",
              "song": {"id": "1", "title": "Track", "played": "\(sample)"}}}
            """
            let mock = MockHTTPTransport()
            mock.enqueue(Data(json.utf8))
            let client = SwiftSonicClient(configuration: .test, transport: mock)
            let song = try await client.getSong(id: "1")
            let played = try #require(song.played, "\(sample)")
            #expect(abs(played.timeIntervalSince1970 - 1_790_858_096) < 1, "\(sample)")
        }
    }
}
