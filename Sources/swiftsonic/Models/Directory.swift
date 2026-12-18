// Directory.swift — SwiftSonic
//
// Data model for music directories, returned by getMusicDirectory.
//
// A directory contains child entries which can be either subdirectories
// or audio files — both are represented by the Song type (with isDir: Bool).

import Foundation

// MARK: - MusicDirectory

/// A music library directory, as returned by ``SwiftSonicClient/getMusicDirectory(id:)``.
public struct MusicDirectory: Codable, Sendable, Identifiable {
    /// The unique identifier for this directory.
    public let id: String

    /// The parent directory ID, if any.
    public let parent: String?

    /// The directory name.
    public let name: String

    /// Date starred by the current user, if starred.
    public let starred: Date?

    /// User rating (1–5).
    public let userRating: Int?

    /// Average community rating.
    public let averageRating: Double?

    /// Play count for this directory node.
    public let playCount: Int?

    /// Child entries (subdirectories and/or audio files).
    ///
    /// Check ``Song/isDir`` on each child to distinguish directories from files.
    public let child: [Song]?

    /// Makes the model from its fields, for code that builds one without decoding a response.
    public init(
        id: String,
        parent: String? = nil,
        name: String,
        starred: Date? = nil,
        userRating: Int? = nil,
        averageRating: Double? = nil,
        playCount: Int? = nil,
        child: [Song]? = nil
    ) {
        self.id = id
        self.parent = parent
        self.name = name
        self.starred = starred
        self.userRating = userRating
        self.averageRating = averageRating
        self.playCount = playCount
        self.child = child
    }
}
