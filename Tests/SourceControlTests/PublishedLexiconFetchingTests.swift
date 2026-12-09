#if os(macOS) || os(Linux)

  import Foundation
  import Testing

  @testable import SourceControl

  struct PublishedLexiconFetchingTests {
    private static let did = "did:plc:abcdefghijklmnopqrstuvwx"
    private static let pds = "https://pds.example.com"

    private struct FakeLookup: TXTRecordLookup {
      func txtRecords(named name: String) async throws -> [String] {
        ["did=\(PublishedLexiconFetchingTests.did)"]
      }
    }

    // Answers by path and query, and records every URL it was asked for.
    private actor FakeHTTP: HTTPGetting {
      let responses: [String: (String, Int)]
      private(set) var requested = [String]()

      init(_ responses: [String: (String, Int)]) {
        self.responses = responses
      }

      func get(_ url: URL) async throws -> (body: Data, status: Int) {
        requested.append(url.absoluteString)
        guard let (body, status) = responses[url.absoluteString] else {
          return (Data(), 404)
        }
        return (Data(body.utf8), status)
      }
    }

    private static let didDocument = """
      {
        "id": "\(did)",
        "service": [
          {"id": "#other", "type": "Other", "serviceEndpoint": {"uri": "https://example.com"}},
          {"id": "#atproto_pds", "type": "AtprotoPersonalDataServer", "serviceEndpoint": "\(pds)"}
        ]
      }
      """

    private static func record(_ nsid: String, id: String? = nil) -> String {
      """
      {"uri": "at://\(did)/com.atproto.lexicon.schema/\(nsid)", "cid": "bafy",
       "value": {"$type": "com.atproto.lexicon.schema", "lexicon": 1, "id": "\(id ?? nsid)", "defs": {}}}
      """
    }

    private static func listURL(cursor: String? = nil) -> String {
      "\(pds)/xrpc/com.atproto.repo.listRecords?repo=\(did)&collection=com.atproto.lexicon.schema&limit=100"
        + (cursor.map { "&cursor=\($0)" } ?? "")
    }

    private static func getURL(_ nsid: String) -> String {
      "\(pds)/xrpc/com.atproto.repo.getRecord?repo=\(did)&collection=com.atproto.lexicon.schema&rkey=\(nsid)"
    }

    private static func json(_ lexicon: PublishedLexicon) throws -> [String: Any] {
      try JSONSerialization.jsonObject(with: lexicon.json) as! [String: Any]
    }

    @Test(arguments: [
      ("did:plc:abcd", "https://plc.directory/did:plc:abcd"),
      ("did:web:example.com", "https://example.com/.well-known/did.json"),
    ])
    func didDocumentLocation(did: String, url: String) throws {
      #expect(try didDocumentURL(for: did).absoluteString == url)
    }

    @Test(arguments: ["did:key:zabc", "did:web:example.com:user"])
    func unsupportedDIDs(did: String) {
      #expect(throws: PublishedLexiconFetchError.unsupportedDIDMethod(did: did)) {
        try didDocumentURL(for: did)
      }
    }

    @Test func readsThePDSFromTheDIDDocument() throws {
      let url = try pdsEndpoint(fromDIDDocument: Data(Self.didDocument.utf8), did: Self.did)
      #expect(url.absoluteString == Self.pds)

      let withFullID = #"{"id": "\#(Self.did)", "service": [{"id": "\#(Self.did)#atproto_pds", "type": "AtprotoPersonalDataServer", "serviceEndpoint": "\#(Self.pds)"}]}"#
      #expect(try pdsEndpoint(fromDIDDocument: Data(withFullID.utf8), did: Self.did).absoluteString == Self.pds)
    }

    @Test func documentWithoutAPDSIsAnError() {
      let document = #"{"id": "\#(Self.did)", "service": []}"#
      #expect(throws: PublishedLexiconFetchError.noPDS(did: Self.did)) {
        try pdsEndpoint(fromDIDDocument: Data(document.utf8), did: Self.did)
      }
    }

    @Test func groupKeepsOnlyItsOwnLevel() throws {
      let records = try ["dev.example.b", "dev.example.a", "dev.example.feed.post", "dev.other.a", "not an nsid"]
        .map { try LexiconSchemaRecord(json: JSONSerialization.jsonObject(with: Data(Self.record($0).utf8))) }
      var warnings = [String]()

      let selected = lexiconRecords(records, inGroup: "Dev.Example") { warnings.append($0) }

      #expect(selected.map(\.recordKey) == ["dev.example.a", "dev.example.b"])
      #expect(warnings.count == 1)
    }

    @Test func lexiconDropsTypeAndChecksTheID() throws {
      let record = try LexiconSchemaRecord(json: JSONSerialization.jsonObject(with: Data(Self.record("dev.example.a").utf8)))
      let lexicon = try record.lexicon()
      #expect(lexicon.nsid == "dev.example.a")
      #expect(try Self.json(lexicon)["$type"] == nil)
      #expect(try Self.json(lexicon)["id"] as? String == "dev.example.a")

      let mismatched = try LexiconSchemaRecord(
        json: JSONSerialization.jsonObject(with: Data(Self.record("dev.example.a", id: "dev.example.b").utf8)))
      #expect(throws: PublishedLexiconFetchError.self) {
        try mismatched.lexicon()
      }
    }

    @Test func groupFollowsTheCursor() async throws {
      let http = FakeHTTP([
        "https://plc.directory/\(Self.did)": (Self.didDocument, 200),
        Self.listURL(): (#"{"cursor": "next", "records": [\#(Self.record("dev.example.a"))]}"#, 200),
        Self.listURL(cursor: "next"): (#"{"records": [\#(Self.record("dev.example.b"))]}"#, 200),
      ])
      let resolver = DNSLexiconResolver(lookup: FakeLookup(), http: http)

      let lexicons = try await resolver.lexicons(selectedBy: .group("dev.example"))

      #expect(lexicons.map(\.nsid) == ["dev.example.a", "dev.example.b"])
    }

    @Test func emptyGroupIsAnError() async {
      let http = FakeHTTP([
        "https://plc.directory/\(Self.did)": (Self.didDocument, 200),
        Self.listURL(): (#"{"records": [\#(Self.record("dev.example.feed.post"))]}"#, 200),
      ])
      let resolver = DNSLexiconResolver(lookup: FakeLookup(), http: http)

      await #expect(throws: PublishedLexiconFetchError.noRecords(group: "dev.example", did: Self.did)) {
        try await resolver.lexicons(selectedBy: .group("dev.example"))
      }
    }

    @Test func fetchesOneNSID() async throws {
      let http = FakeHTTP([
        "https://plc.directory/\(Self.did)": (Self.didDocument, 200),
        Self.getURL("dev.example.a"): (Self.record("dev.example.a"), 200),
      ])
      let resolver = DNSLexiconResolver(lookup: FakeLookup(), http: http)

      let lexicons = try await resolver.lexicons(selectedBy: .nsid("dev.example.a"))

      #expect(lexicons.map(\.nsid) == ["dev.example.a"])
    }

    @Test func missingNSIDIsAnError() async {
      let http = FakeHTTP([
        "https://plc.directory/\(Self.did)": (Self.didDocument, 200),
        Self.getURL("dev.example.a"): (#"{"error": "RecordNotFound"}"#, 400),
      ])
      let resolver = DNSLexiconResolver(lookup: FakeLookup(), http: http)

      await #expect(throws: PublishedLexiconFetchError.recordNotFound(nsid: "dev.example.a", did: Self.did)) {
        try await resolver.lexicons(selectedBy: .nsid("dev.example.a"))
      }
    }
  }

#endif
