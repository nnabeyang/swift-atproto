#if os(macOS) || os(Linux)

  import Foundation
  import Testing

  @testable import SourceControl

  struct LexiconAuthorityTests {
    private struct FakeLookup: TXTRecordLookup {
      let records: [String: [String]]

      func txtRecords(named name: String) async throws -> [String] {
        records[name] ?? []
      }
    }

    @Test(arguments: [
      ("dev.example", "_lexicon.example.dev"),
      ("dev.example.repository", "_lexicon.repository.example.dev"),
      ("Dev.Example.Feed", "_lexicon.feed.example.dev"),
    ])
    func txtRecordNameReversesTheAuthority(authority: String, name: String) {
      #expect(lexiconTXTRecordName(authority: authority) == name)
    }

    @Test func resolvesTheDIDOfAnAuthority() async throws {
      let lookup = FakeLookup(records: [
        "_lexicon.repository.example.dev": ["v=spf1 -all", "did=did:plc:abcdefghijklmnopqrstuvwx"]
      ])

      let did = try await resolveLexiconAuthority("dev.example.repository", lookup: lookup)

      #expect(did == "did:plc:abcdefghijklmnopqrstuvwx")
    }

    @Test func noDIDIsAnError() async {
      let lookup = FakeLookup(records: ["_lexicon.example.dev": ["v=spf1 -all"]])

      await #expect(throws: LexiconAuthorityError.noDID(name: "_lexicon.example.dev")) {
        try await resolveLexiconAuthority("dev.example", lookup: lookup)
      }
    }

    @Test func moreThanOneDIDIsAnError() {
      #expect(
        throws: LexiconAuthorityError.multipleDIDs(
          name: "_lexicon.example.dev", dids: ["did:plc:aaaa", "did:web:example.dev"])
      ) {
        try lexiconDID(
          fromTXTRecords: ["did=did:web:example.dev", "did=did:plc:aaaa"], name: "_lexicon.example.dev")
      }
    }

    @Test func theSameDIDTwiceIsOneDID() throws {
      let did = try lexiconDID(
        fromTXTRecords: ["did=did:plc:aaaa", "did=did:plc:aaaa"], name: "_lexicon.example.dev")
      #expect(did == "did:plc:aaaa")
    }

    @Test(arguments: ["", "plc:aaaa", "did:PLC:aaaa", "did:plc:", "did:plc:aaaa:", "did:plc:a a", "did::aaaa"])
    func invalidDIDIsAnError(value: String) {
      #expect(throws: LexiconAuthorityError.invalidDID(name: "_lexicon.example.dev", value: value)) {
        try lexiconDID(fromTXTRecords: ["did=" + value], name: "_lexicon.example.dev")
      }
    }

    @Test(arguments: ["did:plc:abcdefghijklmnopqrstuvwx", "did:web:example.com", "did:web:localhost%3A8080"])
    func validDIDs(value: String) {
      #expect(isValidDID(value))
    }

    @Test func txtRecordJoinsItsCharacterStrings() throws {
      let rdata: [UInt8] = [4] + Array("did=".utf8) + [8] + Array("did:plc:".utf8) + [2] + Array("ab".utf8)
      #expect(try txtRecordValue(rdata: rdata) == "did=did:plc:ab")
      #expect(throws: DNSMessageError.truncated) {
        try txtRecordValue(rdata: [5] + Array("did".utf8))
      }
    }

    @Test func readsTXTRecordsFromADNSResponse() throws {
      // One question for `_lexicon.example.dev`, then a CNAME and a TXT answer
      // whose names are pointers back to the question.
      let question = Self.encodeName("_lexicon.example.dev") + [0, 16, 0, 1]
      let cname = [0xC0, 12, 0, 5, 0, 1, 0, 0, 0, 60, 0, 2, 0xC0, 12] as [UInt8]
      let value = Array("did=did:plc:aaaa".utf8)
      let txt = [0xC0, 12, 0, 16, 0, 1, 0, 0, 0, 60, 0, UInt8(value.count + 1), UInt8(value.count)] + value
      let header: [UInt8] = [0x12, 0x34, 0x81, 0x80, 0, 1, 0, 2, 0, 0, 0, 0]
      let message = header + question + cname + txt

      #expect(try parseTXTRecords(inDNSResponse: message) == ["did=did:plc:aaaa"])
      #expect(throws: DNSMessageError.truncated) {
        try parseTXTRecords(inDNSResponse: Array(message.dropLast()))
      }
    }

    private static func encodeName(_ name: String) -> [UInt8] {
      name.split(separator: ".").flatMap { [UInt8($0.utf8.count)] + Array($0.utf8) } + [0]
    }
  }

#endif
