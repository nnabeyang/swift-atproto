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
/// authorities, as described in
/// https://atproto.com/specs/lexicon#lexicon-publication-and-resolution.
public struct DNSLexiconResolver: PublishedLexiconResolver {
  private let lookup: any TXTRecordLookup
  private let http: any HTTPGetting

  public init() {
    self.init(lookup: SystemTXTRecordLookup(), http: URLSessionHTTPGetting())
  }

  init(lookup: any TXTRecordLookup, http: any HTTPGetting) {
    self.lookup = lookup
    self.http = http
  }

  public func lexicons(selectedBy selector: PublishedLexiconSelector) async throws -> [PublishedLexicon] {
    let did = try await resolveLexiconAuthority(selector.authority, lookup: lookup)
    let documentURL = try didDocumentURL(for: did)
    let (document, status) = try await http.get(documentURL)
    guard status == 200 else {
      throw PublishedLexiconFetchError.requestFailed(url: documentURL.absoluteString, status: status)
    }
    let fetcher = LexiconRecordFetcher(http: http, pds: try pdsEndpoint(fromDIDDocument: document, did: did), did: did)
    switch selector {
    case .nsid(let nsid):
      return [try await fetcher.record(nsid: nsid).lexicon()]
    case .group(let authority):
      let records = lexiconRecords(try await fetcher.allRecords(), inGroup: authority)
      guard !records.isEmpty else {
        throw PublishedLexiconFetchError.noRecords(group: authority, did: did)
      }
      return try records.map { try $0.lexicon() }
    }
  }
}
