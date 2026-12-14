// NavidromeNativePlaylistAPI.swift — SwiftSonic
//
// Navidrome's native `/api/playlist` resource: create, read, update and delete playlists,
// including smart (rules-based) playlists, which the Subsonic API cannot create.
// Verified against Navidrome 0.65.0. Uses the HTTPTransport seam, like NavidromeNativeAPI.

import Foundation
import os

private let logger = Logger(subsystem: "swiftsonic", category: "NavidromeNativePlaylistAPI")

/// Errors from ``NavidromeNativePlaylistAPI``. No description contains a token or a credential.
public enum NavidromeNativePlaylistError: Error, Sendable, Equatable {
    /// 401: the JWT expired or was refused. Log in again with
    /// ``NavidromeNativeAPI/authenticate(baseURL:username:password:)``.
    case unauthorized
    /// 404: no such playlist, or it belongs to another user.
    case notFound
    /// Any other non-2xx status. 422 means Navidrome rejected the rules
    /// (both `all` and `any` at the top level, an empty group, or an unknown operator).
    case requestFailed(statusCode: Int)
    case invalidResponse
    case networkError(String)
}

extension NavidromeNativePlaylistError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .unauthorized: return "Navidrome refused the session; sign in again."
        case .notFound: return "Navidrome has no such playlist for this user."
        case .requestFailed(let status):
            return status == 422
                ? "Navidrome rejected the playlist rules."
                : "Navidrome playlist request failed with HTTP \(status)."
        case .invalidResponse: return "Navidrome returned an unrecognisable response."
        case .networkError(let message): return "Network error during Navidrome request: \(message)"
        }
    }
}

/// Client for Navidrome's native playlist resource.
///
/// Every call takes the JWT from ``NavidromeNativeAPI/authenticate(baseURL:username:password:)``
/// and sends it as `x-nd-authorization: Bearer <token>` (Navidrome ignores `Authorization` on
/// `/api/`).
///
/// > Important: Navidrome documents smart playlists as beta. An unknown field name in the rules is
/// > accepted and simply matches nothing, so callers should validate field names themselves.
public struct NavidromeNativePlaylistAPI: Sendable {

    private let transport: any HTTPTransport

    public init(transport: any HTTPTransport = URLSessionTransport()) {
        self.transport = transport
    }

    /// `POST /api/playlist`. Returns the new playlist's id. The calling user owns it.
    public func createPlaylist(
        baseURL: URL,
        token: String,
        name: String,
        comment: String? = nil,
        isPublic: Bool? = nil,
        rules: NavidromeCriteria?
    ) async throws -> String {
        let body = PlaylistBody(name: name, comment: comment, isPublic: isPublic, rules: rules)
        let data = try await send("POST", path: "api/playlist", baseURL: baseURL, token: token, body: body)
        guard let created = try? JSONDecoder().decode(CreatedBody.self, from: data) else {
            throw NavidromeNativePlaylistError.invalidResponse
        }
        return created.id
    }

    /// `PUT /api/playlist/{id}`. A partial update: a `nil` argument leaves that property as it is
    /// on the server (verified: a body without `rules` keeps the rules).
    public func updatePlaylist(
        baseURL: URL,
        token: String,
        id: String,
        name: String? = nil,
        comment: String? = nil,
        isPublic: Bool? = nil,
        rules: NavidromeCriteria? = nil
    ) async throws {
        let body = PlaylistBody(name: name, comment: comment, isPublic: isPublic, rules: rules)
        _ = try await send("PUT", path: "api/playlist/\(id)", baseURL: baseURL, token: token, body: body)
    }

    /// `GET /api/playlist/{id}`. ``NavidromeNativePlaylist/rules`` is `nil` on an ordinary playlist.
    public func getPlaylist(baseURL: URL, token: String, id: String) async throws -> NavidromeNativePlaylist {
        let data = try await send("GET", path: "api/playlist/\(id)", baseURL: baseURL, token: token, body: Optional<PlaylistBody>.none)
        do {
            return try JSONDecoder().decode(NavidromeNativePlaylist.self, from: data)
        } catch {
            throw NavidromeNativePlaylistError.invalidResponse
        }
    }

    /// The number of tracks the playlist holds now, from the `X-Total-Count` header of
    /// `GET /api/playlist/{id}/tracks?_start=0&_end=1`. For a smart playlist this read evaluates
    /// the rules if the refresh delay has passed, or if the rules changed since the last read.
    public func trackCount(baseURL: URL, token: String, id: String) async throws -> Int {
        var components = URLComponents(url: baseURL.appendingPathComponent("api/playlist/\(id)/tracks"), resolvingAgainstBaseURL: false)
        components?.queryItems = [URLQueryItem(name: "_start", value: "0"), URLQueryItem(name: "_end", value: "1")]
        guard let url = components?.url else { throw NavidromeNativePlaylistError.invalidResponse }
        let (_, response) = try await perform(request(method: "GET", url: url, token: token, body: nil))
        guard let header = response.value(forHTTPHeaderField: "X-Total-Count"), let count = Int(header) else {
            throw NavidromeNativePlaylistError.invalidResponse
        }
        return count
    }

    /// `DELETE /api/playlist/{id}`.
    public func deletePlaylist(baseURL: URL, token: String, id: String) async throws {
        _ = try await send("DELETE", path: "api/playlist/\(id)", baseURL: baseURL, token: token, body: Optional<PlaylistBody>.none)
    }

    // MARK: - Private

    private func send<Body: Encodable>(
        _ method: String,
        path: String,
        baseURL: URL,
        token: String,
        body: Body?
    ) async throws -> Data {
        let encoded: Data?
        if let body {
            do { encoded = try JSONEncoder().encode(body) } catch { throw NavidromeNativePlaylistError.invalidResponse }
        } else {
            encoded = nil
        }
        let url = baseURL.appendingPathComponent(path)
        return try await perform(request(method: method, url: url, token: token, body: encoded)).0
    }

    private func request(method: String, url: URL, token: String, body: Data?) -> URLRequest {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "x-nd-authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = body
        }
        return request
    }

    private func perform(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let data: Data
        let response: HTTPURLResponse
        do {
            (data, response) = try await transport.data(for: request)
        } catch {
            throw NavidromeNativePlaylistError.networkError(error.localizedDescription)
        }
        let method = request.httpMethod ?? "?"
        let path = request.url?.path ?? ""
        logger.debug("NavidromeNativePlaylistAPI: \(method, privacy: .public) \(path, privacy: .public) status=\(response.statusCode, privacy: .public)")
        switch response.statusCode {
        case 200...299: return (data, response)
        case 401: throw NavidromeNativePlaylistError.unauthorized
        case 404: throw NavidromeNativePlaylistError.notFound
        default: throw NavidromeNativePlaylistError.requestFailed(statusCode: response.statusCode)
        }
    }
}

// MARK: - Private Codable helpers

private struct PlaylistBody: Encodable {
    let name: String?
    let comment: String?
    let isPublic: Bool?
    let rules: NavidromeCriteria?

    enum CodingKeys: String, CodingKey {
        case name, comment, rules
        case isPublic = "public"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(name, forKey: .name)
        try container.encodeIfPresent(comment, forKey: .comment)
        try container.encodeIfPresent(isPublic, forKey: .isPublic)
        try container.encodeIfPresent(rules, forKey: .rules)
    }
}

private struct CreatedBody: Decodable {
    let id: String
}
