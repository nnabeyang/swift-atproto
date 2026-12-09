import Foundation

#if canImport(FoundationNetworking)
  import FoundationNetworking
#endif

/// Sends HTTP GET requests.
///
/// Fetching published Lexicons takes one as a parameter so that tests can run
/// without a network.
protocol HTTPGetting: Sendable {
  /// Returns the body and status code of the response to a GET of `url`.
  func get(_ url: URL) async throws -> (body: Data, status: Int)
}

/// Sends requests with `URLSession`.
struct URLSessionHTTPGetting: HTTPGetting {
  // Ephemeral, because the shared session's disk cache lives in
  // ~/Library/Caches, which the plugin sandbox does not let the command write:
  // every response would log an error. A fetch is rare enough not to need a
  // cache anyway.
  private static let session = URLSession(configuration: .ephemeral)

  func get(_ url: URL) async throws -> (body: Data, status: Int) {
    var request = URLRequest(url: url)
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    // The completion-handler API, rather than `data(for:)`, is available in
    // every FoundationNetworking this package builds with.
    return try await withCheckedThrowingContinuation { continuation in
      Self.session.dataTask(with: request) { data, response, error in
        if let error {
          continuation.resume(throwing: error)
        } else {
          let status = (response as? HTTPURLResponse)?.statusCode ?? 0
          continuation.resume(returning: (data ?? Data(), status))
        }
      }.resume()
    }
  }
}

public enum PublishedLexiconFetchError: Error, CustomStringConvertible, Equatable {
  case unsupportedDIDMethod(did: String)
  case requestFailed(url: String, status: Int)
  case noPDS(did: String)
  case recordNotFound(nsid: String, did: String)
  case noRecords(group: String, did: String)
  case invalidRecord(uri: String, reason: String)

  public var description: String {
    switch self {
    case .unsupportedDIDMethod(let did):
      "Cannot resolve \(did): only did:plc and did:web are supported."
    case .requestFailed(let url, let status):
      "GET \(url) failed with status \(status)."
    case .noPDS(let did):
      "The DID document of \(did) names no #atproto_pds service."
    case .recordNotFound(let nsid, let did):
      "\(did) publishes no Lexicon \(nsid)."
    case .noRecords(let group, let did):
      "\(did) publishes no Lexicon in the group \(group).*."
    case .invalidRecord(let uri, let reason):
      "The Lexicon record \(uri) is invalid: \(reason)"
    }
  }
}

/// The URL of the DID document of `did`, following
/// https://atproto.com/specs/did. `did:plc` documents come from the PLC
/// directory; a `did:web` document is served by its host, which atproto limits
/// to a hostname with no path.
func didDocumentURL(for did: String) throws -> URL {
  if did.hasPrefix("did:plc:") {
    return URL(string: "https://plc.directory/\(did)")!
  }
  if did.hasPrefix("did:web:") {
    let host = did.dropFirst("did:web:".count)
    guard !host.contains(":"), let url = URL(string: "https://\(host)/.well-known/did.json") else {
      throw PublishedLexiconFetchError.unsupportedDIDMethod(did: did)
    }
    return url
  }
  throw PublishedLexiconFetchError.unsupportedDIDMethod(did: did)
}

/// Only the services of a DID document are read: the PDS is all that fetching
/// Lexicons needs.
private struct DIDDocument: Decodable {
  struct Service: Decodable {
    let id: String
    let type: String
    let serviceEndpoint: String
  }

  let id: String
  let service: [Service]?

  private enum CodingKeys: String, CodingKey {
    case id
    case service
  }

  // A service whose `serviceEndpoint` is not a string (the DID core spec also
  // allows maps and sets) cannot be a PDS, so it is skipped rather than
  // failing the whole document.
  init(from decoder: any Decoder) throws {
    let container = try decoder.container(keyedBy: CodingKeys.self)
    id = try container.decode(String.self, forKey: .id)
    var services = [Service]()
    if var array = try? container.nestedUnkeyedContainer(forKey: .service) {
      while !array.isAtEnd {
        if let service = try? array.decode(Service.self) {
          services.append(service)
        } else {
          _ = try array.decode(Skipped.self)
        }
      }
    }
    service = services
  }

  private struct Skipped: Decodable {}
}

/// The PDS endpoint named by the `#atproto_pds` service of a DID document.
func pdsEndpoint(fromDIDDocument data: Data, did: String) throws -> URL {
  let document = try JSONDecoder().decode(DIDDocument.self, from: data)
  let pds = document.service?.first { service in
    (service.id == "#atproto_pds" || service.id == did + "#atproto_pds")
      && service.type == "AtprotoPersonalDataServer"
  }
  guard let pds, let url = URL(string: pds.serviceEndpoint), url.scheme != nil, url.host != nil else {
    throw PublishedLexiconFetchError.noPDS(did: did)
  }
  return url
}

/// A `com.atproto.lexicon.schema` record as `getRecord` and `listRecords`
/// return it. The value is kept as raw JSON, since it is written out rather
/// than interpreted.
struct LexiconSchemaRecord {
  let uri: String
  let value: [String: Any]

  /// The record key, which for a Lexicon schema record is the NSID.
  var recordKey: String {
    String(uri.split(separator: "/").last ?? "")
  }

  init(json: Any) throws {
    guard let object = json as? [String: Any], let uri = object["uri"] as? String,
      let value = object["value"] as? [String: Any]
    else {
      throw PublishedLexiconFetchError.invalidRecord(uri: "(unknown)", reason: "not a record")
    }
    self.uri = uri
    self.value = value
  }

  /// The Lexicon document: the record's value without `$type`, after checking
  /// that the `id` it declares is its record key. A mismatch would install the
  /// file at the wrong path.
  func lexicon() throws -> PublishedLexicon {
    guard let id = value["id"] as? String else {
      throw PublishedLexiconFetchError.invalidRecord(uri: uri, reason: "it has no id")
    }
    guard id == recordKey else {
      throw PublishedLexiconFetchError.invalidRecord(
        uri: uri, reason: "its id \(id) is not its record key \(recordKey)")
    }
    var document = value
    document.removeValue(forKey: "$type")
    let json = try JSONSerialization.data(
      withJSONObject: document, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
    return PublishedLexicon(nsid: id, json: json)
  }
}

/// Fetches Lexicon schema records from the repository of `did` on `pds`.
struct LexiconRecordFetcher {
  static let collection = "com.atproto.lexicon.schema"

  let http: any HTTPGetting
  let pds: URL
  let did: String

  /// The record of one NSID, through `com.atproto.repo.getRecord`.
  func record(nsid: String) async throws -> LexiconSchemaRecord {
    let url = xrpcURL(
      "com.atproto.repo.getRecord",
      query: [("repo", did), ("collection", Self.collection), ("rkey", nsid)])
    let (body, status) = try await http.get(url)
    // A missing record is reported as 400 with the error RecordNotFound.
    if status == 400 || status == 404 {
      throw PublishedLexiconFetchError.recordNotFound(nsid: nsid, did: did)
    }
    guard status == 200 else {
      throw PublishedLexiconFetchError.requestFailed(url: url.absoluteString, status: status)
    }
    return try LexiconSchemaRecord(json: JSONSerialization.jsonObject(with: body))
  }

  /// Every record in the collection, through `com.atproto.repo.listRecords`,
  /// following the cursor to the end.
  func allRecords() async throws -> [LexiconSchemaRecord] {
    var records = [LexiconSchemaRecord]()
    var cursor: String?
    repeat {
      var query = [("repo", did), ("collection", Self.collection), ("limit", "100")]
      if let cursor { query.append(("cursor", cursor)) }
      let url = xrpcURL("com.atproto.repo.listRecords", query: query)
      let (body, status) = try await http.get(url)
      guard status == 200 else {
        throw PublishedLexiconFetchError.requestFailed(url: url.absoluteString, status: status)
      }
      let page = try JSONSerialization.jsonObject(with: body) as? [String: Any] ?? [:]
      let pageRecords = page["records"] as? [Any] ?? []
      records += try pageRecords.map(LexiconSchemaRecord.init(json:))
      let next = page["cursor"] as? String
      // A server that repeats its cursor, or returns one with an empty page,
      // would otherwise keep this loop going forever.
      cursor = (next == cursor || pageRecords.isEmpty) ? nil : next
    } while cursor != nil
    return records
  }

  private func xrpcURL(_ method: String, query: [(String, String)]) -> URL {
    var components = URLComponents(url: pds, resolvingAgainstBaseURL: false)!
    components.path =
      (components.path.hasSuffix("/") ? String(components.path.dropLast()) : components.path)
      + "/xrpc/" + method
    components.queryItems = query.map { URLQueryItem(name: $0.0, value: $0.1) }
    return components.url!
  }
}

/// The records of `records` that belong to exactly the group `authority`, in
/// NSID order: a record of a deeper group is left out. A record whose key is
/// not an NSID is skipped with a warning, since it cannot name a file.
func lexiconRecords(
  _ records: [LexiconSchemaRecord], inGroup authority: String,
  warn: (String) -> Void = { FileHandle.standardError.write(Data("warning: \($0)\n".utf8)) }
) -> [LexiconSchemaRecord] {
  records.filter { record in
    let key = record.recordKey
    guard NSIDSyntax.isValidNSID(key), let dot = key.lastIndex(of: ".") else {
      warn("skipping \(record.uri): its record key is not an NSID")
      return false
    }
    // Authorities are domain names, so they compare case-insensitively.
    return key[..<dot].lowercased() == authority.lowercased()
  }
  .sorted { $0.recordKey < $1.recordKey }
}
