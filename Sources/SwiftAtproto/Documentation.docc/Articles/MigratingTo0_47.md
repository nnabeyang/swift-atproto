# Migrating to 0.47

Update code written against 0.46 for the changes that came with permissioned
data.

## Overview

0.47 adds support for permissioned data spaces. Most of it is new API, but a
few existing behaviors and generated shapes changed with it. A package that
depends on `swift-atproto` with `from: "0.46.0"` or earlier picks these
changes up on `swift package update`, so check each section below before
updating.

Every section says what changed, which code it affects, and how to update it.
Code that the section does not describe keeps working unchanged.

## Return the raw token from getAuthorization

``ATPClientProtocol`` now conforms to ``XRPCRequestAuthorizer``. Its default
``XRPCRequestAuthorizer/authorize(_:serviceEndpoint:)`` runs before every call,
procedure, and subscription, and sets `Authorization: Bearer <token>` from
``ATPClientProtocol/getAuthorization(endpoint:)``. In 0.46 that method returned
the whole header value, and subscriptions sent it unchanged.

An implementation that returns `"Bearer <token>"` therefore sends
`Bearer Bearer <token>`. Return the token alone:

```swift
// 0.46
func getAuthorization(endpoint _: String) -> String? {
  "Bearer \(auth.accessJwt)"
}

// 0.47
func getAuthorization(endpoint _: String) -> String? {
  auth.accessJwt
}
```

A `response(_:)` implementation that set the `Authorization` header itself no
longer needs to; the header is already on the request components it receives.
An implementation that sends something other than a bearer token, such as a
DPoP-bound access token, overrides
``XRPCRequestAuthorizer/authorize(_:serviceEndpoint:)`` instead. See
<doc:MakingXRPCCalls>.

## Return non-JSON server responses as a stream

Server code generated with `"server"` in `generate` changed for every method
whose output encoding is not `application/json`, such as
`com.atproto.sync.getBlob` and `com.atproto.sync.getRepo`. The response body
case is `binary(HTTPBody)` instead of `json(ResponseBody)`, so the body can be
streamed. When the encoding is `*/*`, the case also carries the content type
to send.

```swift
// 0.46
.json(data)

// 0.47
.binary(HTTPBody(data))
.binary(HTTPBody(data), contentType: "image/jpeg")  // `*/*` outputs
```

Methods with a JSON output keep the `json` case. Client code is not affected.

## Handle the new verification errors

``DIDDocument/VerifyError`` has new cases for space keys and service
endpoints: `missingSpaceSigningKey`, `unsupportedSpaceKeyId(_:)`,
`missingSpaceKEMKey`, `missingServiceEndpoint`, `invalidServiceEndpoint`, and
`invalidServiceIdentifier`. A `switch` over it without a `default` no longer
compiles. Add the cases, or a `default`.

## Include the type when decoding permissions

``LexPermission`` encodes and decodes itself instead of using the synthesized
`Codable` conformance. Decoding now requires `"type": "permission"`, as a
Lexicon permission set writes it, and encoding writes it. JSON that 0.46
encoded has no `type` key and no longer decodes. If you stored encoded
permissions, add the key before decoding them, or encode them again from the
Lexicon.

Fields this version does not know are kept in
``LexPermission/additionalFields`` instead of being dropped, and they take part
in equality and hashing. Two permissions that compared equal in 0.46 compare
unequal when only their unknown fields differ.

## Compare P-256 keys by value

`PublicKey.multibaseString` and `PublicKey.did` in `ATProtoCrypto` write a
P-256 key as a compressed point, as the
[multikey encoding](https://atproto.com/specs/cryptography) requires. 0.46
wrote the 64-byte coordinates, so the strings differ for the same key.
secp256k1 and Ed25519 keys are unchanged.

`PublicKey.publicKeyFromMultibaseString(string:)` reads both forms. Code that
compares a P-256 key string with one stored by 0.46 decodes both and compares
the keys instead. A DID document that published the 0.46 form should publish
the key again.

## Expect space scopes in ScopesSet

``ScopesSet`` parses `space:` scopes into ``ScopesSet/spaceScopes``. In 0.46
they were kept as strings in ``ScopesSet/rawOther``. Code that looked for them
there reads ``ScopesSet/spaceScopes`` instead. Because they are now parsed,
``ScopesSet/init(_:permissionSets:)`` throws on a malformed `space:` scope, and
``ScopesSet/init(rawScopes:permissionSets:)`` drops it.

## Read space-ref fields as SpaceRef

Generated fields whose Lexicon format is `space-ref` have the type
`FormatString<SpaceRef>` instead of `String`. Read the wire string through
``FormatString/rawValue`` or the parsed value through ``FormatString/typed``,
and create one with ``FormatString/init(_:)`` from a ``SpaceRef``.

Fields with the `at-uri` format can now hold a space URI, written
`at:space/{spaceDid}/{spaceType}/{skey}` with an optional record part. On such
a URI ``ATURI/isSpace`` is `true` and ``ATURI/authority`` is the DID of the
space, not of the record's author. Code that reads the author of a record from
``ATURI/authority`` reads ``ATURI/authorDid`` instead, which names the author on
both kinds of URI. See <doc:LexiconStringFormats>.

## Migrate stored space URIs in the pre-alpha form

``SpaceRef`` and ``ATURI`` reject space URIs in the form used before the
November 24, 2026 Spaces alpha, `at://{spaceDid}/space/{spaceType}/{skey}`,
including when parsed leniently. Hosts neither send nor accept that form since
the beta. If you stored values in it, rewrite them to the `at:space/` form
before updating, or rewrite them yourself before parsing.

## Check the new dependency

The new `ATProtoSync` product depends on `nnabeyang/BLAKE3` with
`exact: "1.8.7-swift.1"`. A package graph that requires another version of
it fails to resolve.
