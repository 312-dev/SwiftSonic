// LyricsTests.swift — SwiftSonicTests
//
// Tests for getLyrics (legacy) and getLyricsBySongId (OpenSubsonic songLyrics extension).

import Testing
import Foundation
@testable import SwiftSonic

// MARK: - getLyrics

@Suite("getLyrics")
struct GetLyricsTests {

    @Test("getLyrics decodes artist, title, and value")
    func decodesFields() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyrics")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let lyrics = try await client.getLyrics(artist: "Nine Inch Nails", title: "Hurt")

        let result = try #require(lyrics)
        #expect(result.artist == "Nine Inch Nails")
        #expect(result.title == "Hurt")
        #expect(result.value?.hasPrefix("I hurt myself today") == true)
    }

    @Test("getLyrics sends artist and title params")
    func sendsArtistAndTitleParams() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyrics")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        _ = try await client.getLyrics(artist: "Nine Inch Nails", title: "Hurt")

        #expect(mock.queryItem(named: "artist") == "Nine Inch Nails")
        #expect(mock.queryItem(named: "title") == "Hurt")
    }

    @Test("getLyrics sends correct endpoint")
    func sendsCorrectEndpoint() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyrics")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        _ = try await client.getLyrics(artist: "Nine Inch Nails", title: "Hurt")

        #expect(mock.lastRequest?.url?.path.hasSuffix("/rest/getLyrics.view") == true)
    }

    @Test("getLyrics sends no params when both are nil")
    func sendsNoParamsWhenBothNil() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyrics_notfound")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        _ = try await client.getLyrics()

        #expect(mock.queryItem(named: "artist") == nil)
        #expect(mock.queryItem(named: "title") == nil)
    }

    @Test("getLyrics returns nil when server returns empty lyrics object")
    func returnsNilWhenNotFound() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyrics_notfound")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let lyrics = try await client.getLyrics(artist: "Unknown", title: "Unknown")

        #expect(lyrics == nil)
    }

    @Test("getLyrics returns nil when value is empty string")
    func returnsNilWhenValueIsEmpty() async throws {
        let emptyValueFixture = """
        {"subsonic-response":{"status":"ok","version":"1.16.1","lyrics":{"artist":"NIN","title":"Hurt","value":""}}}
        """.data(using: .utf8)!

        let mock = MockHTTPTransport()
        mock.enqueue(emptyValueFixture)

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let lyrics = try await client.getLyrics(artist: "NIN", title: "Hurt")

        #expect(lyrics == nil)
    }
}

// MARK: - getLyricsBySongId

@Suite("getLyricsBySongId")
struct GetLyricsBySongIdTests {

    @Test("getLyricsBySongId sends enhanced=true only when asked")
    func sendsEnhanced() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_synced")
        mock.enqueue(fixture: "getLyricsBySongId_enhanced")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        _ = try await client.getLyricsBySongId(id: "song-1")
        #expect(mock.queryItem(named: "enhanced") == nil)
        _ = try await client.getLyricsBySongId(id: "song-1", enhanced: true)
        #expect(mock.queryItem(named: "enhanced") == "true")
        #expect(mock.queryItem(named: "id") == "song-1")
    }

    @Test("getLyricsBySongId decodes word timing, line ends and kind from the enhanced response")
    func decodesCueLines() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_enhanced")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let list = try await client.getLyricsBySongId(id: "song-1", enhanced: true)

        let main = try #require(list.structuredLyrics.first)
        #expect(main.kind == "main" && main.offset == 100)
        #expect(main.line[0].end == 2400 && main.line[1].end == nil)
        #expect(main.cueLine.count == 2)
        let first = main.cueLine[0]
        #expect(first.index == 0 && first.start == 1000 && first.end == 2400 && first.agentId == nil)
        #expect(first.cue.map(\.value) == ["Hello", "world"])
        #expect(first.cue[1] == Cue(start: 1600, end: 2400, value: "world", byteStart: 6, byteEnd: 11))
        // Byte offsets count UTF-8 bytes: "Café" is five.
        #expect(main.cueLine[1].cue[0].byteEnd == 5)
        #expect(main.cueLine[1].cue[1] == Cue(start: 3500, value: "ok"))

        let translation = try #require(list.structuredLyrics.last)
        #expect(translation.kind == "translation" && translation.cueLine.isEmpty)
    }

    @Test("lyrics without word timing decode as before")
    func plainResponseHasNoCues() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_synced")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let set = try #require(try await client.getLyricsBySongId(id: "song-1").structuredLyrics.first)
        #expect(set.cueLine.isEmpty && set.kind == nil && set.line.allSatisfy { $0.end == nil })
    }

    @Test("getLyricsBySongId decodes synced lyrics with start times")
    func decodesSyncedLyrics() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_synced")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let list = try await client.getLyricsBySongId(id: "song-1")

        #expect(list.structuredLyrics.count == 1)

        let set = try #require(list.structuredLyrics.first)
        #expect(set.lang == "en")
        #expect(set.synced == true)
        #expect(set.displayArtist == "Nine Inch Nails")
        #expect(set.displayTitle == "Hurt")
        #expect(set.offset == 0)
        #expect(set.line.count == 4)

        let firstLine = try #require(set.line.first)
        #expect(firstLine.value == "I hurt myself today")
        #expect(firstLine.start == 0)

        let secondLine = set.line[1]
        #expect(secondLine.value == "To see if I still feel")
        #expect(secondLine.start == 3500)
    }

    @Test("getLyricsBySongId decodes unsynced lyrics without start times")
    func decodesUnsyncedLyrics() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_unsynced")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let list = try await client.getLyricsBySongId(id: "song-2")

        let set = try #require(list.structuredLyrics.first)
        #expect(set.lang == "en")
        #expect(set.synced == false)
        #expect(set.line.count == 4)

        // Unsynced lines must not carry start timestamps
        for line in set.line {
            #expect(line.start == nil)
        }

        #expect(set.line[0].value == "I hurt myself today")
        #expect(set.line[3].value == "The only thing that's real")
    }

    @Test("getLyricsBySongId decodes multiple language sets")
    func decodesMultipleLangSets() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_multilang")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let list = try await client.getLyricsBySongId(id: "song-3")

        #expect(list.structuredLyrics.count == 2)

        let langs = Set(list.structuredLyrics.map(\.lang))
        #expect(langs.contains("en"))
        #expect(langs.contains("fr"))
    }

    @Test("getLyricsBySongId returns empty structuredLyrics when absent from response")
    func returnsEmptyWhenAbsent() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_empty")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let list = try await client.getLyricsBySongId(id: "song-4")

        #expect(list.structuredLyrics.isEmpty)
    }

    @Test("getLyricsBySongId sends correct endpoint")
    func sendsCorrectEndpoint() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_unsynced")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        _ = try await client.getLyricsBySongId(id: "song-1")

        #expect(mock.lastRequest?.url?.path.hasSuffix("/rest/getLyricsBySongId.view") == true)
    }

    @Test("getLyricsBySongId sends id param")
    func sendsIdParam() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_unsynced")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        _ = try await client.getLyricsBySongId(id: "track-42")

        #expect(mock.queryItem(named: "id") == "track-42")
    }

    @Test("getLyricsBySongId applies defaults when optional fields are absent")
    func decodesDefaults() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_defaults")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let list = try await client.getLyricsBySongId(id: "song-5")

        let set = try #require(list.structuredLyrics.first)
        #expect(set.lang == nil)
        #expect(set.synced == false)
        #expect(set.offset == 0)
        #expect(set.displayArtist == nil)
        #expect(set.displayTitle == nil)
        #expect(set.line.count == 1)
        #expect(set.line[0].value == "Just a line, no metadata")
        #expect(set.line[0].start == nil)
    }

    @Test("getLyricsBySongId preserves lang value xxx without transformation")
    func preservesXxxLang() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(fixture: "getLyricsBySongId_xxx_lang")

        let client = SwiftSonicClient(configuration: .test, transport: mock)
        let list = try await client.getLyricsBySongId(id: "song-6")

        let set = try #require(list.structuredLyrics.first)
        #expect(set.lang == "xxx")
    }
}
