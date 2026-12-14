// NavidromeSmartCriteria.swift — SwiftSonic
//
// Wire model for Navidrome smart playlist rules (Navidrome's `model/criteria` package): the
// `rules` object of the native `/api/playlist` resource and the body of a `.nsp` file.
// Navidrome-specific; not part of the Subsonic or OpenSubsonic specifications.

import Foundation

/// A JSON value carried through a Navidrome smart playlist's rules unchanged.
///
/// Rules created by another client (Feishin, a `.nsp` file) can use fields, operators and value
/// shapes a client's editor may not offer. Holding them as plain JSON lets a client edit the rows it
/// understands and send the rest back exactly as it found them.
public enum NavidromeJSONValue: Codable, Hashable, Sendable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case array([NavidromeJSONValue])
    case object([String: NavidromeJSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([NavidromeJSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: NavidromeJSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }

    public var intValue: Int? {
        if case .number(let value) = self, value.rounded() == value { return Int(value) }
        if case .string(let text) = self { return Int(text) }
        return nil
    }

    public var stringValue: String? {
        switch self {
        case .string(let value): return value
        case .number: return intValue.map(String.init)
        default: return nil
        }
    }

    public var boolValue: Bool? {
        switch self {
        case .bool(let value): return value
        case .string(let text): return Bool(text.lowercased())
        case .number(let value): return value == 1 ? true : (value == 0 ? false : nil)
        default: return nil
        }
    }
}

/// How a group of Navidrome rules combines.
public enum NavidromeMatch: String, Codable, Hashable, Sendable, CaseIterable {
    case all
    case any
}

/// One node of a Navidrome smart playlist's rules (the `model/criteria` package): a nested
/// `all`/`any` group, or one operator applied to one field.
public indirect enum NavidromeExpression: Hashable, Sendable {
    case group(NavidromeMatch, [NavidromeExpression])
    /// `{"<op>": {"<field>": <value>}}`, for example `{"inTheRange": {"year": [1980, 1989]}}`.
    case condition(op: String, field: String, value: NavidromeJSONValue)
    /// Anything else, such as an operator object naming several fields. Sent back untouched.
    case opaque([String: NavidromeJSONValue])
}

extension NavidromeExpression: Codable {
    public init(from decoder: Decoder) throws {
        let object = try [String: NavidromeJSONValue](from: decoder)
        self = Self.parse(object)
    }

    public func encode(to encoder: Encoder) throws {
        try jsonObject.encode(to: encoder)
    }

    public static func parse(_ object: [String: NavidromeJSONValue]) -> NavidromeExpression {
        guard object.count == 1, let (key, value) = object.first else { return .opaque(object) }
        if let match = NavidromeMatch(rawValue: key.lowercased()), case .array(let items) = value {
            let children = items.compactMap { item -> NavidromeExpression? in
                guard case .object(let child) = item else { return nil }
                return parse(child)
            }
            if children.count == items.count { return .group(match, children) }
            return .opaque(object)
        }
        if case .object(let operand) = value, operand.count == 1, let (field, argument) = operand.first {
            return .condition(op: key, field: field, value: argument)
        }
        return .opaque(object)
    }

    public var jsonObject: [String: NavidromeJSONValue] {
        switch self {
        case .group(let match, let children):
            return [match.rawValue: .array(children.map { .object($0.jsonObject) })]
        case .condition(let op, let field, let value):
            return [op: .object([field: value])]
        case .opaque(let object):
            return object
        }
    }
}

/// A Navidrome smart playlist's rules: the `rules` object of `/api/playlist`, and the body of a
/// `.nsp` file without its name and comment.
///
/// Navidrome requires exactly one top-level `all` or `any` with at least one expression; both at
/// once, or an empty list, is rejected with 422. Keys not modelled here (`limitPercent`,
/// `offset`, `refreshDelay`) are kept in ``extra`` and written back as they came.
public struct NavidromeCriteria: Hashable, Sendable {
    public var match: NavidromeMatch
    public var expressions: [NavidromeExpression]
    /// One field, or a comma-separated list where `-` before a field sorts it descending.
    public var sort: String?
    /// `asc` or `desc`; `desc` reverses every field in ``sort``.
    public var order: String?
    /// The most tracks to keep; `nil` keeps every match.
    public var limit: Int?
    public var extra: [String: NavidromeJSONValue]

    public init(
        match: NavidromeMatch = .all,
        expressions: [NavidromeExpression] = [],
        sort: String? = nil,
        order: String? = nil,
        limit: Int? = nil,
        extra: [String: NavidromeJSONValue] = [:]
    ) {
        self.match = match
        self.expressions = expressions
        self.sort = sort
        self.order = order
        self.limit = limit
        self.extra = extra
    }
}

extension NavidromeCriteria: Codable {
    private static let knownKeys: Set<String> = ["all", "any", "sort", "order", "limit"]

    public init(from decoder: Decoder) throws {
        var object = try [String: NavidromeJSONValue](from: decoder)
        if case .array(let items)? = object["any"] {
            match = .any
            expressions = items.compactMap { if case .object(let o) = $0 { return NavidromeExpression.parse(o) } else { return nil } }
        } else if case .array(let items)? = object["all"] {
            match = .all
            expressions = items.compactMap { if case .object(let o) = $0 { return NavidromeExpression.parse(o) } else { return nil } }
        } else {
            match = .all
            expressions = []
        }
        sort = object["sort"]?.stringValue
        order = object["order"]?.stringValue
        limit = object["limit"]?.intValue.flatMap { $0 > 0 ? $0 : nil }
        for key in Self.knownKeys { object.removeValue(forKey: key) }
        extra = object
    }

    public func encode(to encoder: Encoder) throws {
        var object = extra
        object[match.rawValue] = .array(expressions.map { .object($0.jsonObject) })
        if let sort, !sort.isEmpty { object["sort"] = .string(sort) }
        if let order, !order.isEmpty { object["order"] = .string(order) }
        if let limit, limit > 0 { object["limit"] = .number(Double(limit)) }
        try object.encode(to: encoder)
    }
}

/// A smart playlist as Navidrome's native API returns it from `GET /api/playlist/{id}`.
public struct NavidromeNativePlaylist: Decodable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let comment: String?
    public let songCount: Int?
    public let ownerId: String?
    public let ownerName: String?
    public let isPublic: Bool?
    /// `nil` on an ordinary playlist: the rules are what make a playlist smart.
    public let rules: NavidromeCriteria?

    public init(
        id: String,
        name: String,
        comment: String? = nil,
        songCount: Int? = nil,
        ownerId: String? = nil,
        ownerName: String? = nil,
        isPublic: Bool? = nil,
        rules: NavidromeCriteria? = nil
    ) {
        self.id = id
        self.name = name
        self.comment = comment
        self.songCount = songCount
        self.ownerId = ownerId
        self.ownerName = ownerName
        self.isPublic = isPublic
        self.rules = rules
    }

    enum CodingKeys: String, CodingKey {
        case id, name, comment, songCount, ownerId, ownerName, rules
        case isPublic = "public"
    }
}
