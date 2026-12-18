// DecodeOnlyModelInitTests.swift — SwiftSonicTests
//
// The models a server answer produces can also be built from their fields, by a client that
// speaks another server's API and maps it into these models. Imported without `@testable`, so
// each initialiser here must be public.

import Testing
import Foundation
import SwiftSonic

@Suite("Decode-only models: public initialisers")
struct DecodeOnlyModelInitTests {
    let song = Song(id: "s1", title: "Song")
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("account, scan and error models")
    func accountModels() {
        let user = User(username: "gray", adminRole: true, downloadRole: true)
        #expect(user.username == "gray" && user.adminRole && user.downloadRole && !user.shareRole)
        #expect(user.email == nil && user.folder == nil)

        let scan = ScanStatus(scanning: false, count: 12)
        #expect(!scan.scanning && scan.count == 12 && scan.lastScan == nil)

        let error = SubsonicAPIError(code: .notFound, message: "gone", endpoint: "getPlaylist")
        #expect(error.code == .notFound && error.message == "gone" && error.serverHost == nil)
    }

    @Test("library models")
    func libraryModels() {
        let artist = ArtistID3(id: "a1", name: "Artist")
        #expect(Starred2(song: [song]).song?.first?.id == "s1")
        #expect(SearchResult3(artist: [artist]).artist?.first?.id == "a1")
        #expect(Genre(songCount: 3, albumCount: 1, value: "Jazz").value == "Jazz")
        let indexes = Indexes(lastModified: 5, index: [ArtistIndex(name: "A", artist: [artist])],
                              shortcut: [IndexArtist(id: "a1", name: "Artist")])
        #expect(indexes.lastModified == 5 && indexes.index?.first?.name == "A" && indexes.shortcut?.count == 1)
        let directory = MusicDirectory(id: "d1", name: "Dir", child: [song])
        #expect(directory.id == "d1" && directory.parent == nil && directory.child?.count == 1)
        let info = ArtistInfo(biography: "Bio", similarArtist: [artist])
        #expect(info.biography == "Bio" && info.similarArtist?.count == 1 && info.lastFmUrl == nil)
    }

    @Test("playback, radio and share models")
    func playbackModels() {
        let bookmark = Bookmark(position: 42, username: "gray", created: date, changed: date, entry: song)
        #expect(bookmark.position == 42 && bookmark.entry.id == "s1" && bookmark.comment == nil)
        let queue = SavedPlayQueue(entry: [song], current: "s1", position: 3, username: "gray", changed: date, changedBy: "Vamp")
        #expect(queue.entry.count == 1 && queue.current == "s1" && queue.changedBy == "Vamp")
        let station = InternetRadioStation(id: "r1", name: "Radio", streamUrl: "https://radio.example.com/live")
        #expect(station.streamUrl == "https://radio.example.com/live" && station.homePageUrl == nil)
        let share = Share(id: "sh1", url: "https://example.com/s/1", username: "gray", created: date, visitCount: 0)
        #expect(share.entry.isEmpty && share.expires == nil)
    }
}
