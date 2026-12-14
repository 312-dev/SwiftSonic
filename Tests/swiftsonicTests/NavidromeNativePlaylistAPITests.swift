// NavidromeNativePlaylistAPITests.swift — SwiftSonicTests
//
// Unit tests for NavidromeNativePlaylistAPI and the smart playlist rules model. Request and
// response shapes match what Navidrome 0.65.0 sent and accepted on a test server.

import Testing
import Foundation
@testable import SwiftSonic

private let base = URL(string: "https://music.example.com")!

private func bodyJSON(_ request: URLRequest?) throws -> [String: Any] {
    let data = try #require(request?.httpBody)
    return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
}

@Suite("NavidromeCriteria coding")
struct NavidromeCriteriaCodingTests {

    @Test("decodes the docs' nested example and re-encodes it to the same JSON")
    func roundTripsNestedRules() throws {
        let json = #"""
        {"all":[{"any":[{"is":{"loved":true}},{"gt":{"rating":3}}]},{"inTheRange":{"year":[1981,1990]}}],
         "sort":"year","order":"desc","limit":25,"refreshDelay":"1d"}
        """#
        let criteria = try JSONDecoder().decode(NavidromeCriteria.self, from: Data(json.utf8))
        #expect(criteria.match == .all)
        #expect(criteria.sort == "year")
        #expect(criteria.order == "desc")
        #expect(criteria.limit == 25)
        #expect(criteria.extra["refreshDelay"] == .string("1d"))
        #expect(criteria.expressions == [
            .group(.any, [
                .condition(op: "is", field: "loved", value: .bool(true)),
                .condition(op: "gt", field: "rating", value: .number(3)),
            ]),
            .condition(op: "inTheRange", field: "year", value: .array([.number(1981), .number(1990)])),
        ])

        let reencoded = try JSONEncoder().encode(criteria)
        let original = try JSONSerialization.jsonObject(with: Data(json.utf8)) as! NSDictionary
        let again = try JSONSerialization.jsonObject(with: reencoded) as! NSDictionary
        #expect(original == again)
    }

    @Test("an operator object naming two fields is kept as opaque JSON")
    func multiFieldOperatorIsOpaque() throws {
        let json = #"{"any":[{"is":{"genre":"Rock","year":1994}}]}"#
        let criteria = try JSONDecoder().decode(NavidromeCriteria.self, from: Data(json.utf8))
        guard case .opaque(let object) = criteria.expressions.first else {
            Issue.record("expected opaque, got \(String(describing: criteria.expressions.first))")
            return
        }
        #expect(object["is"] == .object(["genre": .string("Rock"), "year": .number(1994)]))
    }
}

@Suite("NavidromeNativePlaylistAPI")
struct NavidromeNativePlaylistAPITests {

    @Test("createPlaylist POSTs name and rules with the x-nd-authorization header")
    func createSendsRules() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(Data(#"{"id":"pl1"}"#.utf8))
        let api = NavidromeNativePlaylistAPI(transport: mock)
        let rules = NavidromeCriteria(expressions: [.condition(op: "is", field: "genre", value: .string("Rock"))], sort: "title", limit: 50)

        let id = try await api.createPlaylist(baseURL: base, token: "jwt", name: "Rock", isPublic: false, rules: rules)

        #expect(id == "pl1")
        let request = try #require(mock.lastRequest)
        #expect(request.httpMethod == "POST")
        #expect(request.url?.path == "/api/playlist")
        #expect(request.value(forHTTPHeaderField: "x-nd-authorization") == "Bearer jwt")
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let body = try bodyJSON(request)
        #expect(body["name"] as? String == "Rock")
        #expect(body["public"] as? Bool == false)
        #expect(body["comment"] == nil)
        let sentRules = try #require(body["rules"] as? [String: Any])
        #expect(sentRules["sort"] as? String == "title")
        #expect(sentRules["limit"] as? Int == 50)
        #expect((sentRules["all"] as? [[String: Any]])?.count == 1)
    }

    @Test("updatePlaylist PUTs only what it is given")
    func updateIsPartial() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(Data(#"{"id":"pl1"}"#.utf8))
        let api = NavidromeNativePlaylistAPI(transport: mock)

        try await api.updatePlaylist(baseURL: base, token: "jwt", id: "pl1", name: "Renamed")

        let request = try #require(mock.lastRequest)
        #expect(request.httpMethod == "PUT")
        #expect(request.url?.path == "/api/playlist/pl1")
        let body = try bodyJSON(request)
        #expect(Set(body.keys) == ["name"])
    }

    @Test("getPlaylist decodes rules, and an ordinary playlist has none")
    func getDecodesRules() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(Data(#"""
        {"id":"pl1","name":"Probe","comment":"","songCount":0,"ownerName":"admin","ownerId":"u1","public":false,
         "rules":{"all":[{"is":{"genre":"Rock"}}],"sort":"title","order":"asc","limit":50},"evaluatedAt":null}
        """#.utf8))
        mock.enqueue(Data(#"{"id":"pl2","name":"Plain","public":true}"#.utf8))
        let api = NavidromeNativePlaylistAPI(transport: mock)

        let smart = try await api.getPlaylist(baseURL: base, token: "jwt", id: "pl1")
        let plain = try await api.getPlaylist(baseURL: base, token: "jwt", id: "pl2")

        #expect(smart.rules?.expressions == [.condition(op: "is", field: "genre", value: .string("Rock"))])
        #expect(smart.rules?.limit == 50)
        #expect(smart.isPublic == false)
        #expect(plain.rules == nil)
        #expect(plain.isPublic == true)
    }

    @Test("trackCount reads X-Total-Count from the first page of tracks")
    func trackCountReadsHeader() async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(Data("[]".utf8), statusCode: 200, headers: ["X-Total-Count": "42"])
        let api = NavidromeNativePlaylistAPI(transport: mock)

        let count = try await api.trackCount(baseURL: base, token: "jwt", id: "pl1")

        #expect(count == 42)
        let url = try #require(mock.lastRequest?.url)
        #expect(url.path == "/api/playlist/pl1/tracks")
        #expect(url.query?.contains("_end=1") == true)
    }

    @Test("status codes map to typed errors", arguments: [
        (401, NavidromeNativePlaylistError.unauthorized),
        (404, .notFound),
        (422, .requestFailed(statusCode: 422)),
    ])
    func statusErrors(status: Int, expected: NavidromeNativePlaylistError) async throws {
        let mock = MockHTTPTransport()
        mock.enqueue(Data(#"{"error":"x"}"#.utf8), statusCode: status)
        let api = NavidromeNativePlaylistAPI(transport: mock)

        await #expect(throws: expected) {
            try await api.deletePlaylist(baseURL: base, token: "jwt", id: "pl1")
        }
    }

    @Test("no error description carries the token")
    func errorsDoNotLeakToken() async throws {
        let mock = MockHTTPTransport()
        mock.enqueueError(URLError(.timedOut))
        let api = NavidromeNativePlaylistAPI(transport: mock)
        do {
            _ = try await api.getPlaylist(baseURL: base, token: "canary-token-123", id: "pl1")
            Issue.record("expected a throw")
        } catch {
            #expect(!String(describing: error).contains("canary-token-123"))
            #expect(!(error.localizedDescription.contains("canary-token-123")))
        }
    }
}
