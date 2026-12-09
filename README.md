# swift-atproto

[![Swift versions](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fnnabeyang%2Fswift-atproto%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/nnabeyang/swift-atproto)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fnnabeyang%2Fswift-atproto%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/nnabeyang/swift-atproto)

swift-atproto is a atproto library.

## Installation

### SwiftPM

Add the `SwiftAtproto` as a dependency:

```swift
let package = Package(
    // name, platforms, products, etc.
    dependencies: [
        // other dependencies
        .package(url: "https://github.com/nnabeyang/swift-atproto", from: "0.48.0"),
    ],
    targets: [
        .executableTarget(name: "<executable-target-name>", dependencies: [
            // other dependencies
                .product(name: "SwiftAtproto", package: "swift-atproto"),
        ]),
        // other targets
    ]
)
```

### Usage

Code generation is done using the Swift Package Manager plugin.

#### For Xcode 26.4 / Swift 6.3 and later

The `--disable-experimental-prebuilts` flag is required:

```bash
swift package --disable-experimental-prebuilts plugin \
  --allow-writing-to-package-directory \
  --allow-network-connections all:443 \
  swift-atproto

```

#### For earlier versions (Xcode 26.3 / Swift 6.2.4 and below)

You can run the command without the prebuilts flag:

```bash
swift package plugin \
  --allow-writing-to-package-directory \
  --allow-network-connections all:443 \
  swift-atproto

```


The plugins read `.atproto.json`. This one generates client code for one
method from the Bluesky repository into `Sources/Lexicon`:

```json
{
  "generate": ["client"],
  "module": "Sources/Lexicon",
  "dependencies": [
    {
      "location": "https://github.com/bluesky-social/atproto.git",
      "lexicons": [
        {
          "path": "lexicons/com/atproto",
          "nsIds": ["com.atproto.identity.resolveHandle"]
        }
      ],
      "state": { "tag": "@atproto/api@0.19.3" }
    }
  ]
}
```

[The configuration file](https://swiftpackageindex.com/nnabeyang/swift-atproto/main/documentation/swift-atproto/configurationfile)
describes every key, Git and local dependencies, and the `generate` options.
[Fetching Lexicon files](https://swiftpackageindex.com/nnabeyang/swift-atproto/main/documentation/swift-atproto/fetchinglexicons)
describes the `.lexicons` cache, the `swift-atproto-fetch` plugin, and the
`ATProtoGenerator` build tool plugin.

## Documentation

API documentation for the `main` branch is built and hosted by the Swift
Package Index:

- [SwiftAtproto](https://swiftpackageindex.com/nnabeyang/swift-atproto/main/documentation/swiftatproto)
  — the XRPC runtime: the protocols generated code conforms to, the wire
  representations, and the Lexicon string formats.
- [ATProtoCrypto](https://swiftpackageindex.com/nnabeyang/swift-atproto/main/documentation/atprotocrypto)
  — signing keys, their `did:key` encodings, and DID documents.
- [ATProtoSync](https://swiftpackageindex.com/nnabeyang/swift-atproto/main/documentation/atprotosync)
  — signed Permissioned Data repository commit and LtHash verification.
- [swift-atproto](https://swiftpackageindex.com/nnabeyang/swift-atproto/main/documentation/swift_atproto)
  — the code generation executable the package plugins invoke, and the
  `.atproto.json` configuration it reads.

Each target's articles and landing page live in its `Documentation.docc`
catalog (for example `Sources/SwiftAtproto/Documentation.docc`), and the target
list the index publishes is declared in `.spi.yml`.

To build the same documentation locally, reading its target list and parameters
from `.spi.yml`:

```bash
# Build every published target; --strict treats DocC warnings as errors.
./scripts/build-documentation.sh --strict

# Browse one target while editing it.
./scripts/build-documentation.sh --preview SwiftAtproto
```

The generated documentation is not committed; the Swift Package Index rebuilds
it from source.

Third-party source notices, including the Apache License 2.0 terms for the
BLAKE3 C implementation used by `ATProtoSync`, are listed in
[`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md).

## Apps Using

- [Soyokaze](https://apps.apple.com/app/soyokaze/id6738971639) — Bluesky client for iOS
- [tng](https://tangled.org/nnabeyang.tngl.sh/swift-tangled) — CLI for Tangled
- [spindle-agent](https://tangled.org/nnabeyang.tngl.sh/spindle-agent) — External macOS worker for Tangled Spindle
- [atproto-oauth-tmb](https://tangled.org/nnabeyang.tngl.sh/atproto-oauth-tmb) — A single-tenant AT Protocol OAuth Token-Mediating Backend in Swift

## License

swift-atproto is published under the MIT License, see LICENSE.

## Author
[Noriaki Watanabe@nnabeyang](https://bsky.app/profile/did:plc:bnh3bvyqr3vzxyvjdnrrusbr)
