import Foundation

public struct NSID: Codable, ExpressibleByStringLiteral, Sendable {
  let rawValue: String

  public init(rawValue: String) {
    self.rawValue = rawValue
  }

  public init(stringLiteral value: String) {
    self = .init(rawValue: value)
  }

  public init(from decoder: any Decoder) throws {
    self.rawValue = try String(from: decoder)
  }

  public func encode(to encoder: any Encoder) throws {
    try rawValue.encode(to: encoder)
  }

  public var authoritiy: String {
    let parts = rawValue.split(separator: ".")
    guard parts.count >= 2 else { return "" }
    return parts.dropLast().reversed().joined(separator: ".")
  }

  public var name: String {
    let parts = rawValue.split(separator: ".")
    return String(parts[parts.count - 1])
  }

  public func url(from baseURL: URL) -> URL {
    baseURL.appending(component: rawValue.replacingOccurrences(of: ".", with: "/") + ".json")
  }
}

/// The NSID grammar of https://atproto.com/specs/nsid, enough to reject a
/// malformed `nsIds` entry before anything is looked up in DNS.
///
/// SourceControl does not depend on SwiftAtproto, which has the full NSID
/// type, so the checks are repeated here.
enum NSIDSyntax {
  /// An NSID is a domain authority of at least two segments followed by a
  /// name segment.
  static func isValidNSID(_ value: String) -> Bool {
    guard value.utf8.count <= 317, let dot = value.lastIndex(of: ".") else { return false }
    return isValidAuthority(String(value[..<dot])) && isValidName(value[value.index(after: dot)...])
  }

  /// The authority of an NSID, written in NSID order (`com.example`).
  static func isValidAuthority(_ value: String) -> Bool {
    guard value.utf8.count <= 253 else { return false }
    let segments = value.split(separator: ".", omittingEmptySubsequences: false)
    guard segments.count >= 2 else { return false }
    // The first segment is the top-level domain, which may not start with a
    // digit.
    if let first = segments[0].first, first.isASCII, first.isNumber { return false }
    return segments.allSatisfy(isValidDomainSegment)
  }

  private static func isValidDomainSegment(_ segment: Substring) -> Bool {
    guard (1...63).contains(segment.utf8.count), segment.first != "-", segment.last != "-" else {
      return false
    }
    return segment.utf8.allSatisfy { isASCIILetterOrDigit($0) || $0 == UInt8(ascii: "-") }
  }

  private static func isValidName(_ name: Substring) -> Bool {
    guard (1...63).contains(name.utf8.count), let first = name.utf8.first, !isASCIIDigit(first) else {
      return false
    }
    return name.utf8.allSatisfy(isASCIILetterOrDigit)
  }

  private static func isASCIIDigit(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
  }

  private static func isASCIILetterOrDigit(_ byte: UInt8) -> Bool {
    isASCIIDigit(byte) || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
      || (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte)
  }
}
