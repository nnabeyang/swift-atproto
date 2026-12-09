import Foundation

public struct LexiconsStore: Codable {
  public let originHash: String?
  public let generator: String
  public let module: String
  public let dependencies: [ResolvedLexiconDependency]

  public init(originHash: String, generator: String, module: String, dependencies: [ResolvedLexiconDependency]) {
    self.originHash = originHash
    self.generator = generator
    self.module = module
    self.dependencies = dependencies
  }

  public func write(to url: URL) throws {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    let data = try encoder.encode(self)
    try data.write(to: url)
  }

  public static func load(from url: URL) throws -> Self {
    let data = try Data(contentsOf: url)
    let decoder = JSONDecoder()
    return try decoder.decode(Self.self, from: data)
  }
}

/// One dependency as the last fetch resolved it.
///
/// A published dependency is recorded as written in the configuration. Its DID
/// and the CIDs of its records are left out: the PDS serves only the current
/// version of a record, so they could not be used to fetch that version again.
public enum ResolvedLexiconDependency: Codable {
  case source(ResolvedSourceLexiconDependency)
  case published(PublishedLexiconDependency)

  private enum CodingKeys: String, CodingKey {
    case resolve
  }

  public init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    if container.contains(.resolve) {
      self = try .published(PublishedLexiconDependency(from: decoder))
    } else {
      self = try .source(ResolvedSourceLexiconDependency(from: decoder))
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

/// A source dependency with the commit its `state` resolved to.
public struct ResolvedSourceLexiconDependency: Codable {
  public struct SourceState: Codable {
    public let tag: String?
    public let revision: String
  }

  public let location: URL
  public let lexicons: [SourceLexiconDependency.Lexicon]
  public let state: SourceState

  public init(config: SourceLexiconDependency, revision: String) {
    location = config.location
    lexicons = config.lexicons
    state = SourceState(tag: config.state.tag, revision: revision)
  }
}
