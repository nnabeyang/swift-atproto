import Foundation

public struct GenerateOption: OptionSet, Codable, Sendable {
  public let rawValue: UInt8

  public init(rawValue: UInt8) {
    self.rawValue = rawValue
  }

  public init(from decoder: any Decoder) throws {
    var options: GenerateOption = []
    let names: [String]
    do {
      names = try [String](from: decoder)
    } catch DecodingError.typeMismatch {
      names = try [String(from: decoder)]
    }
    for name in names {
      switch name {
      case "client":
        options.insert(.client)
      case "server":
        options.insert(.server)
      default:
        throw DecodingError.dataCorrupted(.init(codingPath: [], debugDescription: "Unknown generate option: \(name)"))
      }
    }
    self = options
  }

  public func encode(to encoder: any Encoder) throws {
    switch self {
    case .client:
      try "client".encode(to: encoder)
    case .server:
      try "server".encode(to: encoder)
    default:
      throw EncodingError.invalidValue("\(self)", EncodingError.Context(codingPath: [], debugDescription: "Unhandled generate option"))
    }
  }

  public static let client = Self(rawValue: 1 << 0)
  public static let server = Self(rawValue: 1 << 1)
}

public enum AccessModifier: String, Codable, Sendable {
  case `internal`
  case package
  case `public`
}

public struct LexiconConfig: Encodable, DecodableWithConfiguration, Sendable {
  public let dependencies: [LexiconDependency]
  public let module: String
  public let generate: GenerateOption
  public let accessModifier: AccessModifier

  enum CodingKeys: String, CodingKey {
    case dependencies
    case module
    case generate
    case accessModifier
  }

  public init(from decoder: Decoder, configuration outdir: String?) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    dependencies = try container.decode([LexiconDependency].self, forKey: .dependencies)
    module = try outdir ?? container.decodeIfPresent(String.self, forKey: .module) ?? Self.defaultModule
    generate = try container.decodeIfPresent(GenerateOption.self, forKey: .generate) ?? .client
    accessModifier = try container.decodeIfPresent(AccessModifier.self, forKey: .accessModifier) ?? .public
  }

  private static let defaultModule = "."
}

/// One entry of `dependencies` in `.atproto.json`.
///
/// An entry with a `resolve` key is a published dependency; any other entry is
/// a source dependency. Telling them apart by `resolve` rather than by the
/// absence of `location` keeps a source entry that is missing a key an error
/// about that key, instead of turning it into a published dependency.
public enum LexiconDependency: Codable, Sendable {
  /// Lexicon files taken from a Git repository or a local directory.
  case source(SourceLexiconDependency)
  /// Lexicons published as `com.atproto.lexicon.schema` records and found
  /// through DNS.
  case published(PublishedLexiconDependency)

  private enum CodingKeys: String, CodingKey {
    case resolve
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    if container.contains(.resolve) {
      self = try .published(PublishedLexiconDependency(from: decoder))
    } else {
      self = try .source(SourceLexiconDependency(from: decoder))
    }
  }

  public func encode(to encoder: any Encoder) throws {
    switch self {
    case .source(let dependency):
      try dependency.encode(to: encoder)
    case .published(let dependency):
      try dependency.encode(to: encoder)
    }
  }
}

/// A dependency on Lexicons that are published as records in their author's
/// repository, resolved as described in
/// https://atproto.com/specs/lexicon#lexicon-publication-and-resolution.
public struct PublishedLexiconDependency: Codable, Sendable {
  /// How the authority of each entry of ``nsIds`` is resolved to a DID.
  public enum Resolver: String, Codable, Sendable {
    /// The `_lexicon` TXT record of the authority's domain.
    case dns
  }

  public let resolve: Resolver
  /// What to fetch; never empty.
  public let nsIds: [PublishedLexiconSelector]

  private enum CodingKeys: String, CodingKey {
    case resolve
    case nsIds
  }

  public init(resolve: Resolver = .dns, nsIds: [PublishedLexiconSelector]) {
    self.resolve = resolve
    self.nsIds = nsIds
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    resolve = try container.decode(Resolver.self, forKey: .resolve)
    nsIds = try container.decode([PublishedLexiconSelector].self, forKey: .nsIds)
    // Unlike a source dependency, a published one has no "take everything"
    // form: resolution needs an NSID or a group to start from.
    if nsIds.isEmpty {
      throw DecodingError.dataCorruptedError(
        forKey: .nsIds, in: container, debugDescription: "`nsIds` must list at least one NSID or group")
    }
  }
}

/// An entry of a published dependency's `nsIds`: either one NSID, or a group
/// written as an NSID authority followed by `.*`.
///
/// A group matches only NSIDs whose authority is exactly the group's, not
/// those of a deeper group, because each level of a namespace can resolve to a
/// different DID.
public enum PublishedLexiconSelector: Codable, Sendable, Hashable, CustomStringConvertible {
  /// A single NSID, such as `dev.example.feed.post`.
  case nsid(String)
  /// Every NSID directly under an authority, such as `dev.example.feed` for
  /// `dev.example.feed.*`. The authority is kept in NSID order, not reversed.
  case group(String)

  /// Parses `rawValue`, returning `nil` when it is neither a valid NSID nor a
  /// valid group.
  public init?(rawValue: String) {
    if rawValue.hasSuffix(".*") {
      let authority = String(rawValue.dropLast(2))
      guard NSIDSyntax.isValidAuthority(authority) else { return nil }
      self = .group(authority)
    } else {
      guard NSIDSyntax.isValidNSID(rawValue) else { return nil }
      self = .nsid(rawValue)
    }
  }

  /// The selector as written in `.atproto.json`.
  public var rawValue: String {
    switch self {
    case .nsid(let nsid): nsid
    case .group(let authority): authority + ".*"
    }
  }

  /// The authority whose `_lexicon` record publishes the selected Lexicons, in
  /// NSID order.
  public var authority: String {
    switch self {
    case .nsid(let nsid): String(nsid[..<nsid.lastIndex(of: ".")!])
    case .group(let authority): authority
    }
  }

  public var description: String { rawValue }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.singleValueContainer()
    let raw = try container.decode(String.self)
    guard let selector = Self(rawValue: raw) else {
      throw DecodingError.dataCorruptedError(
        in: container,
        debugDescription: "\"\(raw)\" is neither an NSID nor a group such as \"com.example.*\"")
    }
    self = selector
  }

  public func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    try container.encode(rawValue)
  }
}

/// A dependency on Lexicon files in a Git repository or a local directory.
public struct SourceLexiconDependency: Codable, Sendable {
  public struct Lexicon: Codable, Sendable {
    /// Source-repo-relative directory that holds the lexicon JSON files. The
    /// install step reads each JSON's `id`, joins it as `<id-as-path>.json`
    /// onto `.lexicons/lexicons/`, and copies (or symlinks, for local deps)
    /// the file there. No transformation of `path` beyond this is performed.
    public let path: String
    /// Optional allowlist. When present, only the listed NSIDs are installed,
    /// each found by the `id` declared inside a `.json` file anywhere under
    /// `<path>`; a listed NSID that no file declares is an error. When absent,
    /// every `.json` file under `<path>` is discovered recursively and
    /// installed based on its own `id`.
    public let nsIds: [NSID]?

    public init(path: String, nsIds: [NSID]? = nil) {
      self.path = path
      self.nsIds = nsIds
    }
  }

  public enum SourceState: Codable, Sendable {
    case tag(String)
    case revision(String)

    enum CodingKeys: String, CodingKey {
      case tag
      case revision
    }

    public init(from decoder: Decoder) throws {
      let container = try decoder.container(keyedBy: CodingKeys.self)
      guard container.allKeys.count == 1 else {
        throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Exactly one of 'tag' or 'revision' must be specified"))
      }
      switch container.allKeys[0] {
      case .tag:
        self = try .tag(container.decode(String.self, forKey: .tag))
      case .revision:
        self = try .revision(container.decode(String.self, forKey: .revision))
      }
    }

    public func encode(to encoder: any Encoder) throws {
      var container = encoder.container(keyedBy: CodingKeys.self)
      switch self {
      case .tag(let value):
        try container.encode(value, forKey: .tag)
      case .revision(let value):
        try container.encode(value, forKey: .revision)
      }
    }

    public var tag: String? {
      switch self {
      case .tag(let tag):
        tag
      case .revision:
        nil
      }
    }
  }

  public let location: URL
  public let lexicons: [Lexicon]
  public let state: SourceState
}
