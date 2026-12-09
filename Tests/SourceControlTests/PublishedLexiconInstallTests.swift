#if os(macOS) || os(Linux)

  import Foundation
  import Testing

  @testable import SourceControl

  struct PublishedLexiconInstallTests {
    // Stands in for DNS and the PDS, and counts the lookups so a test can tell
    // whether a run fetched at all.
    private actor FakeResolver: PublishedLexiconResolver {
      let lexicons: [PublishedLexiconSelector: [PublishedLexicon]]
      private(set) var lookupCount = 0

      init(_ lexicons: [PublishedLexiconSelector: [PublishedLexicon]]) {
        self.lexicons = lexicons
      }

      func lexicons(selectedBy selector: PublishedLexiconSelector) async throws -> [PublishedLexicon] {
        lookupCount += 1
        return lexicons[selector] ?? []
      }
    }

    private static func lexicon(_ id: String) -> PublishedLexicon {
      PublishedLexicon(nsid: id, json: Data(#"{"lexicon":1,"id":"\#(id)","defs":{}}"#.utf8))
    }

    private static func makeProject(config: String) throws -> (root: URL, configURL: URL) {
      let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("swift-atproto-published-\(UUID().uuidString)", isDirectory: true)
      try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
      let configURL = root.appendingPathComponent(".atproto.json")
      try config.write(to: configURL, atomically: true, encoding: .utf8)
      return (root, configURL)
    }

    private static func writeSourceLexicon(under root: URL, id: String) throws -> URL {
      let source = root.appendingPathComponent("lex-src", isDirectory: true)
      let file = source.appendingPathComponent("lexicons/" + id.replacingOccurrences(of: ".", with: "/") + ".json")
      try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(#"{"lexicon":1,"id":"\#(id)","defs":{}}"#.utf8).write(to: file)
      return source
    }

    @Test func writesEveryFetchedLexiconAndRecordsTheDependency() async throws {
      let (root, configURL) = try Self.makeProject(
        config: #"{"dependencies": [{"resolve": "dns", "nsIds": ["dev.example.*", "dev.example.repository.issue"]}]}"#)
      defer { try? FileManager.default.removeItem(at: root) }
      let resolver = FakeResolver([
        .group("dev.example"): [Self.lexicon("dev.example.actor"), Self.lexicon("dev.example.repo")],
        .nsid("dev.example.repository.issue"): [Self.lexicon("dev.example.repository.issue")],
      ])

      _ = try await main(configurationURL: configURL, outdir: nil, publishedResolver: resolver)

      for path in ["dev/example/actor.json", "dev/example/repo.json", "dev/example/repository/issue.json"] {
        let installed = root.appendingPathComponent(".lexicons/lexicons/" + path)
        #expect(FileManager.default.fileExists(atPath: installed.path), "\(path)")
      }
      let store = try LexiconsStore.load(from: lockFileURL(packageRootURL: root))
      guard case .published(let recorded) = store.dependencies.first else {
        Issue.record("expected the published dependency in the lock")
        return
      }
      #expect(recorded.nsIds == [.group("dev.example"), .nsid("dev.example.repository.issue")])
    }

    @Test func unchangedConfigurationDoesNotFetchAgain() async throws {
      let (root, configURL) = try Self.makeProject(
        config: #"{"dependencies": [{"resolve": "dns", "nsIds": ["dev.example.*"]}]}"#)
      defer { try? FileManager.default.removeItem(at: root) }
      let resolver = FakeResolver([.group("dev.example"): [Self.lexicon("dev.example.actor")]])

      _ = try await main(configurationURL: configURL, outdir: nil, publishedResolver: resolver)
      _ = try await main(configurationURL: configURL, outdir: nil, publishedResolver: resolver)
      #expect(await resolver.lookupCount == 1)

      // Deleting the cache is how a newer version is fetched.
      try FileManager.default.removeItem(at: root.appendingPathComponent(".lexicons"))
      _ = try await main(configurationURL: configURL, outdir: nil, publishedResolver: resolver)
      #expect(await resolver.lookupCount == 2)
    }

    @Test(arguments: [true, false])
    func nsidFromBothKindsOfDependencyIsAnError(publishedFirst: Bool) async throws {
      let root = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        .appendingPathComponent("swift-atproto-published-\(UUID().uuidString)", isDirectory: true)
      defer { try? FileManager.default.removeItem(at: root) }
      let source = try Self.writeSourceLexicon(under: root, id: "dev.example.actor")
      let published = #"{"resolve": "dns", "nsIds": ["dev.example.*"]}"#
      let local = #"{"location": "file://\#(source.path)", "lexicons": [{"path": "lexicons"}], "state": {"revision": "local"}}"#
      let entries = publishedFirst ? [published, local] : [local, published]
      let configURL = root.appendingPathComponent(".atproto.json")
      try #"{"dependencies": [\#(entries.joined(separator: ","))]}"#.write(
        to: configURL, atomically: true, encoding: .utf8)
      let resolver = FakeResolver([.group("dev.example"): [Self.lexicon("dev.example.actor")]])

      await #expect(throws: LexiconConfigError.duplicatePublishedNSID(nsId: "dev.example.actor")) {
        _ = try await main(configurationURL: configURL, outdir: nil, publishedResolver: resolver)
      }
    }
  }

#endif
