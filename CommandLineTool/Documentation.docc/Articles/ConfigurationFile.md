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

A dependency names where its files come from (`location`), which files to take
(`lexicons`), and which version of the source to use (`state`). All three keys
are required.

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

### Removed keys

`prefix` in a `lexicons` entry is no longer read. Where a file is installed is
derived from its `id`. Remove the key from older configurations.

## See Also

- <doc:FetchingLexicons>
