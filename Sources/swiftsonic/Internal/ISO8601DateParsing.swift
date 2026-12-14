// ISO8601DateParsing.swift — SwiftSonic (Internal)
//
// The date decoding strategy every response is decoded with.
//
// The accepted formats are whatever two `ISO8601DateFormatter`s accept, tried in
// this order:
//   1. [.withInternetDateTime, .withFractionalSeconds]
//   2. [.withInternetDateTime]
//
// Creating those formatters is far more expensive than parsing with them, and
// parsing with them is itself slow (about 0.2 ms a date), which made date
// decoding most of the client-side cost of a large response: 1,000 songs carry
// 2,000 or more dates. So:
//   - The common shape servers actually send, `YYYY-MM-DDTHH:MM:SS[.f…](Z|±HH:MM)`
//     with in-range fields, one to nine fraction digits and a year from 1600, is
//     parsed by hand. The result is bit-identical to the formatters' (fraction
//     truncated to milliseconds, computed in Unix milliseconds the way ICU does),
//     which ISO8601DateParsingTests checks against the formatters on a large corpus.
//   - Everything else (other offsets such as `+0200`, out-of-range fields the
//     formatter rolls over, ten or more fraction digits, years before 1600 where it
//     switches to the Julian calendar, garbage) goes to the two formatters, created
//     once and used under a lock because `ISO8601DateFormatter` is not `Sendable`.

import Foundation

enum ISO8601DateParsing {

    /// The `JSONDecoder` date strategy used by `SwiftSonicClient`.
    static let strategy: JSONDecoder.DateDecodingStrategy = .custom { decoder in
        let container = try decoder.singleValueContainer()
        let string = try container.decode(String.self)
        if let date = parse(string) { return date }
        throw DecodingError.dataCorrupted(
            DecodingError.Context(
                codingPath: decoder.codingPath,
                debugDescription: "Cannot parse ISO8601 date: \(string)"
            )
        )
    }

    /// Parses `string` exactly as the two formatters in the file header would.
    static func parse(_ string: String) -> Date? {
        if let date = fastParse(string) { return date }
        return Fallback.shared.parse(string)
    }

    // MARK: - Fast path

    /// Seconds from 1970-01-01 to 2001-01-01, Foundation's reference date.
    private static let referenceDateOffset = 978_307_200

    /// Parses the strict common shape, or returns `nil` to hand the string to the
    /// formatters. Never returns a date the formatters would not.
    static func fastParse(_ string: String) -> Date? {
        var string = string
        return string.withUTF8 { bytes -> Date? in
            let count = bytes.count
            guard count >= 20 else { return nil }

            func digits(_ start: Int, _ length: Int) -> Int? {
                var value = 0
                for index in start ..< start + length {
                    let byte = bytes[index]
                    guard byte >= 0x30, byte <= 0x39 else { return nil }
                    value = value * 10 + Int(byte - 0x30)
                }
                return value
            }

            guard let year = digits(0, 4), bytes[4] == 0x2D,           // -
                  let month = digits(5, 2), bytes[7] == 0x2D,          // -
                  let day = digits(8, 2), bytes[10] == 0x54,           // T
                  let hour = digits(11, 2), bytes[13] == 0x3A,         // :
                  let minute = digits(14, 2), bytes[16] == 0x3A,       // :
                  let second = digits(17, 2)
            else { return nil }

            var index = 19
            var milliseconds = 0
            if bytes[index] == 0x2E {                                  // .
                index += 1
                let start = index
                while index < count, bytes[index] >= 0x30, bytes[index] <= 0x39 { index += 1 }
                let fractionLength = index - start
                // Ten or more digits overflow inside the formatter and give odd results;
                // leave those to it.
                guard (1 ... 9).contains(fractionLength) else { return nil }
                // The formatter keeps milliseconds and drops the rest (truncation).
                for position in 0 ..< 3 {
                    let digit = position < fractionLength ? Int(bytes[start + position] - 0x30) : 0
                    milliseconds = milliseconds * 10 + digit
                }
            }

            guard index < count else { return nil }
            var offsetSeconds = 0
            switch bytes[index] {
            case 0x5A:                                                  // Z
                index += 1
            case 0x2B, 0x2D:                                            // + or -
                guard index + 6 == count,
                      let offsetHours = digits(index + 1, 2), bytes[index + 3] == 0x3A,
                      let offsetMinutes = digits(index + 4, 2),
                      offsetHours <= 14, offsetMinutes <= 59
                else { return nil }
                let sign = bytes[index] == 0x2B ? 1 : -1
                offsetSeconds = sign * (offsetHours * 3600 + offsetMinutes * 60)
                index += 6
            default:
                return nil
            }
            guard index == count else { return nil }

            guard year >= 1600, (1 ... 12).contains(month),
                  hour <= 23, minute <= 59, second <= 59
            else { return nil }
            let isLeap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            let daysInMonth: Int
            switch month {
            case 2: daysInMonth = isLeap ? 29 : 28
            case 4, 6, 9, 11: daysInMonth = 30
            default: daysInMonth = 31
            }
            guard day >= 1, day <= daysInMonth else { return nil }

            let unixSeconds = daysSinceUnixEpoch(year: year, month: month, day: day) * 86_400
                + hour * 3600 + minute * 60 + second - offsetSeconds
            // Computed in Unix milliseconds and then converted, as ICU does, so the
            // Double comes out bit-identical to the formatter's.
            let unixMilliseconds = Double(unixSeconds * 1000 + milliseconds)
            return Date(timeIntervalSinceReferenceDate:
                unixMilliseconds / 1000 - Double(referenceDateOffset))
        }
    }

    /// Days from 1970-01-01 to the given proleptic Gregorian date
    /// (Howard Hinnant's `days_from_civil`).
    private static func daysSinceUnixEpoch(year: Int, month: Int, day: Int) -> Int {
        let shiftedYear = month <= 2 ? year - 1 : year
        let era = (shiftedYear >= 0 ? shiftedYear : shiftedYear - 399) / 400
        let yearOfEra = shiftedYear - era * 400
        let shiftedMonth = (month + 9) % 12
        let dayOfYear = (153 * shiftedMonth + 2) / 5 + day - 1
        let dayOfEra = yearOfEra * 365 + yearOfEra / 4 - yearOfEra / 100 + dayOfYear
        return era * 146_097 + dayOfEra - 719_468
    }

    // MARK: - Fallback

    /// The two formatters, created once. `ISO8601DateFormatter` is not `Sendable`,
    /// so every use goes through the lock.
    final class Fallback: @unchecked Sendable {
        static let shared = Fallback()

        private let lock = NSLock()
        private let withFractionalSeconds: ISO8601DateFormatter
        private let basic: ISO8601DateFormatter

        init() {
            withFractionalSeconds = ISO8601DateFormatter()
            withFractionalSeconds.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            basic = ISO8601DateFormatter()
            basic.formatOptions = [.withInternetDateTime]
        }

        func parse(_ string: String) -> Date? {
            lock.lock()
            defer { lock.unlock() }
            return withFractionalSeconds.date(from: string) ?? basic.date(from: string)
        }
    }
}
