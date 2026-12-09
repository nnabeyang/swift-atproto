import Foundation

/// A Lexicon fetched from its author's repository, as the JSON to install.
public struct PublishedLexicon: Sendable {
  /// The NSID the Lexicon declares as its `id`.
  public let nsid: String
  /// The Lexicon document.
  public let json: Data

  public init(nsid: String, json: Data) {
    self.nsid = nsid
    self.json = json
  }
}

/// Fetches the Lexicons a published dependency selects.
///
/// `main(configurationURL:outdir:publishedResolver:)` takes one as a parameter
/// so that tests can install published Lexicons without DNS or a network.
public protocol PublishedLexiconResolver: Sendable {
  /// Returns every Lexicon `selector` selects. Throws when it selects none.
  func lexicons(selectedBy selector: PublishedLexiconSelector) async throws -> [PublishedLexicon]
}

/// Resolves published Lexicons through the `_lexicon` TXT records of their
/// authorities.
public struct DNSLexiconResolver: PublishedLexiconResolver {
  public init() {}

  public func lexicons(selectedBy selector: PublishedLexiconSelector) async throws -> [PublishedLexicon] {
    throw PublishedLexiconError.unsupported(selector: selector.rawValue)
  }
}

public enum PublishedLexiconError: Error, CustomStringConvertible, Equatable {
  case unsupported(selector: String)

  public var description: String {
    switch self {
    case .unsupported(let selector):
      "Cannot fetch \"\(selector)\": resolving published Lexicons is not supported yet."
    }
  }
}
