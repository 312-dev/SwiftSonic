// Genre.swift — SwiftSonic
//
// Data model for genres as returned by the getGenres endpoint.
//
// Note: the genre name is in the "value" key (original Subsonic spec quirk),
// not "name". For the ItemGenre type used on Album/Song, see SharedModels.swift.

import Foundation

// MARK: - Genre

/// A genre with song and album counts, as returned by ``SwiftSonicClient/getGenres()``.
///
/// Note that the genre name is in ``value`` (a legacy Subsonic naming quirk).
/// For per-track/per-album genre tags, see ``ItemGenre``.
public struct Genre: Codable, Sendable {
    /// Number of songs tagged with this genre.
    public let songCount: Int

    /// Number of albums tagged with this genre.
    public let albumCount: Int

    /// The genre name.
    ///
    /// Named `value` to match the Subsonic JSON field name.
    public let value: String

    /// Makes the model from its fields, for code that builds one without decoding a response.
    public init(
        songCount: Int,
        albumCount: Int,
        value: String
    ) {
        self.songCount = songCount
        self.albumCount = albumCount
        self.value = value
    }
}

// MARK: - Indexes (getIndexes response)

/// The result of ``SwiftSonicClient/getIndexes(musicFolderId:ifModifiedSince:)``.
///
/// Uses folder-based (non-ID3) browsing. Prefer ``SwiftSonicClient/getArtists()``
/// for ID3-tagged metadata.
public struct Indexes: Codable, Sendable {
    /// Last-modified timestamp in milliseconds since epoch.
    public let lastModified: Int?

    /// Articles ignored when sorting (e.g. `"The El La"`).
    public let ignoredArticles: String?

    /// Artist index buckets.
    public let index: [ArtistIndex]?

    /// Shortcut (pinned) artists.
    public let shortcut: [IndexArtist]?

    /// Top-level files not inside any folder.
    public let child: [Song]?

    /// Makes the model from its fields, for code that builds one without decoding a response.
    public init(
        lastModified: Int? = nil,
        ignoredArticles: String? = nil,
        index: [ArtistIndex]? = nil,
        shortcut: [IndexArtist]? = nil,
        child: [Song]? = nil
    ) {
        self.lastModified = lastModified
        self.ignoredArticles = ignoredArticles
        self.index = index
        self.shortcut = shortcut
        self.child = child
    }
}

/// A minimal artist reference used in folder-based indexes.
public struct IndexArtist: Codable, Sendable, Identifiable {
    /// The unique identifier.
    public let id: String

    /// The artist name.
    public let name: String

    /// Cover art ID.
    public let coverArt: String?

    /// Date starred by the current user, if starred.
    public let starred: Date?

    /// User rating (1–5).
    public let userRating: Int?

    /// Average community rating.
    public let averageRating: Double?

    /// Makes the model from its fields, for code that builds one without decoding a response.
    public init(
        id: String,
        name: String,
        coverArt: String? = nil,
        starred: Date? = nil,
        userRating: Int? = nil,
        averageRating: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.coverArt = coverArt
        self.starred = starred
        self.userRating = userRating
        self.averageRating = averageRating
    }
}
