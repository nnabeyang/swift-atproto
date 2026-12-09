# The configuration file

Declare which Lexicon files to generate code from, and what to generate, in
`.atproto.json`.

## Overview

Every entry point reads one `.atproto.json`. The directory that holds it is the
root for everything the command writes: the `.lexicons` cache, the
`.atproto-lock.json` file, and the `module` directory are all resolved against
it. <doc:FetchingLexicons> describes where each plugin looks for the file.

```json
{
  "generate": ["client"],
  "accessModifier": "public",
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

Keys the command does not know are ignored rather than rejected, so a misspelled
key has no effect. Check the generated output when a setting seems not to apply.

## Top-level keys

- term `dependencies` (required): The sources to take Lexicon files from, as an
  array of dependencies. An empty array is allowed.

- term `module`: Where the command plugin and the command write the generated
  sources, relative to the configuration's directory. Defaults to `"."`. Name a
  directory that already exists. The build tool plugin ignores it and writes into
  its plugin work directory, and `--outdir` takes precedence over it.

- term `generate`: What to generate, as `"client"`, `"server"`, or an array of
  them. Defaults to `"client"`. Any other value is an error.

- term `accessModifier`: The access level of the generated declarations:
  `"internal"`, `"package"`, or `"public"`. Defaults to `"public"`.

### What generate controls

Types for every Lexicon definition are generated whatever `generate` holds.
`"client"` adds the call methods in `XRPCAPIClient.swift`, and `"server"` adds
the server-side protocol in `XRPCAPIProtocol.swift`. Code generated with
`"server"` imports `OpenAPIRuntime`, so the target that compiles it needs that
dependency.

When `generate` does not include `"server"`, what happens to
`XRPCAPIProtocol.swift` depends on the entry point. The build tool plugin writes
a file with only the header, because SwiftPM requires it to declare its outputs
before it runs. The command plugin and the command remove any
`XRPCAPIProtocol.swift` in the output directory, since that name belongs to the
generator, so do not keep your own code in a file of that name there.

## Dependencies

There are two kinds of dependency. A source dependency names where its files
come from (`location`), which files to take (`lexicons`), and which version of
the source to use (`state`); all three keys are required. A published
dependency names Lexicons that are resolved through DNS, as described in
<doc:ConfigurationFile#Published-Lexicons>.

### Git repositories

A `location` with any scheme other than `file` is a Git repository, cloned with
the `git` found on `PATH`.

```json
{
  "location": "https://github.com/bluesky-social/atproto.git",
  "lexicons": [{ "path": "lexicons/app/bsky" }],
  "state": { "tag": "@atproto/api@0.19.3" }
}
```

The location must be a URL with a host and a repository path, such as
`https://host/owner/repo.git` or `ssh://git@host/owner/repo.git`. The scp-like
form `git@host:owner/repo` is not accepted. The plugins may only connect to port
443, so use an `https` URL when running them.

Git runs without prompting. For a private repository, configure a Git
credential helper rather than writing credentials into `location`.

`state` selects the version with exactly one key:

- term `tag`: A tag to check out.

- term `revision`: A commit to check out, by its hash. Prefer a full hash. A
  branch name is not updated by later fetches, so it does not track the branch.

### Local directories

A `location` whose scheme is `file` is a directory on disk. Use it for Lexicon
files kept in the same repository as the code generated from them.

```json
{
  "location": "file:.",
  "lexicons": [{ "path": "lexicons/com/example" }],
  "state": { "revision": "local" }
}
```

A relative path such as `file:.` is resolved against the directory the command
runs in, which for the plugins is usually the package root. `state` must be
present but is ignored.

Files from a local directory are linked into the cache rather than copied, so an
edit to a Lexicon file is picked up by the next generation. The cache is
rebuilt on every run while any dependency is local.

### Choosing Lexicon files

Each entry of `lexicons` selects files from the source:

- term `path` (required): The directory to read, relative to the root of the
  source. It must not start with `/` or contain a `.` or `..` component. An empty
  string means the root of the source.

- term `nsIds`: The NSIDs to take. Without it, every `.json` file under `path`
  is taken, searching subdirectories, skipping hidden files, and not following
  symbolic links.

Files are identified by the `id` inside them, not by where they sit, so a file
can live anywhere under `path`. A JSON file with no `id` is skipped with a
warning. An NSID listed in `nsIds` that no file under `path` declares is an
error.

### Published Lexicons

A Lexicon can be published as a `com.atproto.lexicon.schema` record in its
author's repository rather than in a source repository. A dependency with
`"resolve": "dns"` takes Lexicons from those records, following [Lexicon
Publication and Resolution](https://atproto.com/specs/lexicon#lexicon-publication-and-resolution).

```json
{
  "resolve": "dns",
  "nsIds": ["dev.gitosphere.*", "dev.gitosphere.repository.*"]
}
```

- term `resolve` (required): `"dns"`. It marks the dependency as published, so
  `location`, `lexicons`, and `state` are not used.

- term `nsIds` (required): What to take, as a non-empty array. Each entry is
  either a full NSID or a group: an NSID authority followed by `.*`.

For each entry, the command looks up the TXT record at `_lexicon.` followed by
the entry's authority with its segments reversed, and reads the DID from its
`did=` value. `dev.gitosphere.repository.*` and
`dev.gitosphere.repository.issue` both look up
`_lexicon.repository.gitosphere.dev`. The command then finds the DID's PDS from
its DID document, for `did:plc` and `did:web` DIDs, and reads the records from
that PDS:

- A full NSID takes the one record whose record key is that NSID. A missing
  record is an error.

- A group takes every record whose NSID has exactly that authority, so
  `dev.gitosphere.*` takes `dev.gitosphere.<name>` records but not
  `dev.gitosphere.repository.<name>` ones. Each level of a namespace can resolve to a
  different DID, so list every group you need. A group with no records is an
  error.

Lexicons that a fetched one refers to through `ref` are not fetched along with
it. Add their NSIDs or groups as well.

An NSID that a published dependency takes must not also come from another
dependency. That is an error, because the command could not tell which file is
meant. To take the published part of a namespace from its records and the rest
from a source, list the source's NSIDs in its `nsIds`, so that the
configuration shows where each Lexicon comes from.

#### Versions of published Lexicons

A record has no history the command can ask for: the PDS serves only the
current version, so a published dependency always takes the newest one. To keep
a version, generate with the `Generate Source Code` command plugin and commit
the generated sources. A later difference in them, with the same swift-atproto
version, shows that a published Lexicon changed. With the `ATProtoGenerator`
build tool plugin nothing keeps the version, so a fetch from a clean checkout,
such as in CI, generates from whatever is published at that moment.

The command does not keep a copy of the records outside its cache. Published
Lexicons carry no license, so leave `.lexicons` out of version control for them
as well.

### Removed keys

`prefix` in a `lexicons` entry is no longer read. Where a file is installed is
derived from its `id`. Remove the key from older configurations.

## See Also

- <doc:FetchingLexicons>
