// DateDecodingBenchmark.swift — SwiftSonicTests
//
// Times response decoding of a large, date-heavy read. Opt-in: SWIFTSONIC_BENCH=1.

import Testing
import Foundation
@testable import SwiftSonic

/// Decodes ten 1,000-song `search3` pages shaped like Navidrome's and prints the time.
/// Runs only with SWIFTSONIC_BENCH=1 so the normal suite stays fast.
@Suite("Date decoding benchmark")
struct DateDecodingBenchmark {

    static func searchPage(songs: Int) -> Data {
        let song = """
        {"id":"%@","parent":"p","isDir":false,"title":"Title %d","album":"Album","artist":"Artist",
         "track":1,"year":2001,"genre":"Rock","coverArt":"mf-1","size":9000000,"contentType":"audio/flac",
         "suffix":"flac","duration":240,"bitRate":900,"path":"a/b.flac","playCount":3,
         "played":"2026-04-16T01:58:42.961446802Z","discNumber":1,"created":"2024-11-02T10:11:12.123456789Z",
         "albumId":"al","artistId":"ar","type":"music","isVideo":false}
        """
        let entries = (0 ..< songs).map { String(format: song, "s\($0)", $0) }.joined(separator: ",")
        let json = #"{"subsonic-response":{"status":"ok","version":"1.16.1","searchResult3":{"song":["# + entries + "]}}}"
        return Data(json.utf8)
    }

    @Test("ten 1,000-song pages", .enabled(if: ProcessInfo.processInfo.environment["SWIFTSONIC_BENCH"] == "1"))
    func tenPages() async throws {
        let page = Self.searchPage(songs: 1000)
        let mock = MockHTTPTransport()
        for _ in 0 ..< 10 { mock.enqueue(page) }
        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let clock = ContinuousClock()
        var total = 0
        let elapsed = try await clock.measure {
            for _ in 0 ..< 10 {
                total += try await client.search3("", songCount: 1000).song?.count ?? 0
            }
        }
        #expect(total == 10_000)
        print("BENCH search3 10x1000 songs: \(elapsed)")
    }
}
