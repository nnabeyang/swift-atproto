#if os(macOS) || os(Linux)

  import Foundation
  import Testing

  @testable import SourceControl

  @Suite("Lexicon configuration")
  struct LexiconConfigTests {
    @Test("accessModifier defaults to public")
    func accessModifierDefaultsToPublic() throws {
      let config = try decodeConfig(
        """
        {"dependencies": []}
        """)

      #expect(config.accessModifier == .public)
    }

    @Test(
      "accessModifier accepts Swift access levels",
      arguments: [AccessModifier.internal, .package, .public])
    func accessModifierAcceptsSwiftAccessLevels(accessModifier: AccessModifier) throws {
      let config = try decodeConfig(
        """
        {"dependencies": [], "accessModifier": "\(accessModifier.rawValue)"}
        """)

      #expect(config.accessModifier == accessModifier)
    }

    @Test("an entry with resolve is a published dependency")
    func publishedDependency() throws {
      let config = try decodeConfig(
        """
        {"dependencies": [{"resolve": "dns", "nsIds": ["dev.example.*", "dev.example.feed.post"]}]}
        """)

      guard case .published(let dependency) = config.dependencies.first else {
        Issue.record("expected a published dependency")
        return
      }
      #expect(dependency.resolve == .dns)
      #expect(dependency.nsIds == [.group("dev.example"), .nsid("dev.example.feed.post")])
    }

    @Test("an entry without resolve is a source dependency")
    func sourceDependency() throws {
      let config = try decodeConfig(
        """
        {"dependencies": [{
          "location": "https://example.com/owner/repo.git",
          "lexicons": [{"path": "lexicons"}],
          "state": {"tag": "v1"}
        }]}
        """)

      guard case .source(let dependency) = config.dependencies.first else {
        Issue.record("expected a source dependency")
        return
      }
      #expect(dependency.location.absoluteString == "https://example.com/owner/repo.git")
    }

    @Test("a source entry missing a key stays a source error")
    func sourceDependencyMissingKey() {
      #expect(throws: DecodingError.self) {
        try decodeConfig(
          """
          {"dependencies": [{"lexicons": [{"path": "lexicons"}], "state": {"tag": "v1"}}]}
          """)
      }
    }

    @Test(
      "published dependency rejects invalid entries",
      arguments: [
        #"{"resolve": "dns", "nsIds": []}"#,
        #"{"resolve": "git", "nsIds": ["dev.example.*"]}"#,
        #"{"resolve": "dns"}"#,
        #"{"resolve": "dns", "nsIds": ["dev.example"]}"#,
      ])
    func publishedDependencyRejectsInvalidEntries(_ entry: String) {
      #expect(throws: DecodingError.self) {
        try decodeConfig(#"{"dependencies": [\#(entry)]}"#)
      }
    }

    @Test(
      "selector accepts NSIDs and groups",
      arguments: [
        ("dev.example.feed.post", PublishedLexiconSelector.nsid("dev.example.feed.post")),
        ("dev.example.*", .group("dev.example")),
        ("dev.example.repository.*", .group("dev.example.repository")),
        ("com.ex-ample.fooBar2", .nsid("com.ex-ample.fooBar2")),
      ])
    func selectorAcceptsNSIDsAndGroups(_ raw: String, _ expected: PublishedLexiconSelector) {
      #expect(PublishedLexiconSelector(rawValue: raw) == expected)
      #expect(PublishedLexiconSelector(rawValue: raw)?.rawValue == raw)
    }

    @Test(
      "selector rejects malformed values",
      arguments: [
        "", "*", "dev.*", "dev.example", "dev.example.*.post", "dev.*.feed", "dev.example.feed.*.*",
        "dev..example.post", "1dev.example.post", "dev.-example.post", "dev.example.2post",
        "dev.example.po-st", "dev.example.feed.post.",
      ])
    func selectorRejectsMalformedValues(_ raw: String) {
      #expect(PublishedLexiconSelector(rawValue: raw) == nil)
    }

    @Test("selector authority is the NSID without its name")
    func selectorAuthority() {
      #expect(PublishedLexiconSelector.nsid("dev.example.feed.post").authority == "dev.example.feed")
      #expect(PublishedLexiconSelector.group("dev.example").authority == "dev.example")
    }

    private func decodeConfig(_ source: String) throws -> LexiconConfig {
      try JSONDecoder().decode(
        LexiconConfig.self,
        from: Data(source.utf8),
        configuration: nil)
    }
  }

#endif
