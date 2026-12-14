// NavidromeSmartPlaylistLiveTests.swift — SwiftSonicTests
//
// Live round trip of a smart playlist against a THROWAWAY Navidrome you run yourself: it creates,
// updates, counts and deletes a playlist, so never point it at a real library.
// SKIPPED unless NAVIDROME_SMART_LIVE_URL, _USER and _PASSWORD are set:
//
//   NAVIDROME_SMART_LIVE_URL=http://127.0.0.1:4602 NAVIDROME_SMART_LIVE_USER=admin \
//   NAVIDROME_SMART_LIVE_PASSWORD=... swift test --filter NavidromeSmartPlaylistLive

import Testing
import Foundation
import SwiftSonic

private let env = ProcessInfo.processInfo.environment
private let liveURL = env["NAVIDROME_SMART_LIVE_URL"].flatMap(URL.init(string:))

@Suite(
    "NavidromeSmartPlaylistLive",
    .enabled(if: liveURL != nil, "Set NAVIDROME_SMART_LIVE_URL, _USER and _PASSWORD to run")
)
struct NavidromeSmartPlaylistLiveTests {

    @Test("create, read back, update, count and delete a rules playlist")
    func roundTrip() async throws {
        let base = try #require(liveURL)
        let token = try await NavidromeNativeAPI().authenticate(
            baseURL: base,
            username: env["NAVIDROME_SMART_LIVE_USER"] ?? "",
            password: env["NAVIDROME_SMART_LIVE_PASSWORD"] ?? ""
        )
        let api = NavidromeNativePlaylistAPI()
        let rules = NavidromeCriteria(
            match: .any,
            expressions: [
                .condition(op: "inTheRange", field: "year", value: .array([.number(1900), .number(2100)])),
            ],
            sort: "-year,title",
            limit: 3
        )
        let id = try await api.createPlaylist(baseURL: base, token: token, name: "SwiftSonic live test", rules: rules)
        do {
            let read = try await api.getPlaylist(baseURL: base, token: token, id: id)
            #expect(read.rules == rules)
            #expect(try await api.trackCount(baseURL: base, token: token, id: id) <= 3)

            var narrower = rules
            narrower.limit = 1
            try await api.updatePlaylist(baseURL: base, token: token, id: id, rules: narrower)
            #expect(try await api.getPlaylist(baseURL: base, token: token, id: id).rules?.limit == 1)
            #expect(try await api.trackCount(baseURL: base, token: token, id: id) <= 1)
        } catch {
            try? await api.deletePlaylist(baseURL: base, token: token, id: id)
            throw error
        }
        try await api.deletePlaylist(baseURL: base, token: token, id: id)
        await #expect(throws: NavidromeNativePlaylistError.notFound) {
            _ = try await api.getPlaylist(baseURL: base, token: token, id: id)
        }
    }
}
