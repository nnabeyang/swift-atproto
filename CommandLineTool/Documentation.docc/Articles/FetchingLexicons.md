# Fetching Lexicon files

Understand where Lexicon files are cached, when they are fetched again, and how
each plugin finds the configuration.

## Overview

Generation runs in two steps. The command first fetches the files the
<doc:ConfigurationFile> names into a cache next to the configuration, then
generates code from the cache. The build tool plugin can only do the second
step, so it relies on a cache that an earlier fetch left behind.

## The cache and the lock file

The command writes these next to `.atproto.json`:

- term `.lexicons/checkouts/`: Clones of the Git dependencies, kept between runs
  so that a later fetch only downloads what changed.

- term `.lexicons/lexicons/`: The Lexicon files generation reads, installed at
  the path given by each file's `id`.

- term `.atproto-lock.json`: A record of the last fetch: a hash of the
  configuration, the generator version, and the commit each dependency resolved
  to.

`.lexicons` is a cache that the command can rebuild from the configuration, so
leave it out of version control. Do not put files into `.lexicons/lexicons`
yourself: the command deletes the directory whenever it fetches.

### When the command fetches

The command skips fetching, without touching the network, when all of these
hold:

- No dependency is a local directory.
- `.lexicons/lexicons` exists.
- `.atproto-lock.json` holds the SHA-256 hash of the configuration file's
  current bytes.

Otherwise it fetches every dependency again and rebuilds `.lexicons/lexicons`.
Any change to the configuration file, even to whitespace, causes a fetch.

The lock file is not read back to pin versions. A tag or revision is resolved
again on every fetch, so the configuration's `state` is what selects a version.
To fetch again with an unchanged configuration, for example after a tag was
moved, delete `.lexicons`.

## Plugins

swift-atproto provides two command plugins and one build tool plugin. All of
them run the `swift-atproto` command.

### Generate Source Code

Fetches when needed, then writes the generated sources into the `module`
directory of your source tree.

```bash
swift package --disable-experimental-prebuilts plugin \
  --allow-writing-to-package-directory \
  --allow-network-connections all:443 \
  swift-atproto
```

Drop `--disable-experimental-prebuilts` on Swift 6.2.4 and earlier. The plugin
uses `.atproto.json` in the current directory if there is one, and the one at
the package root otherwise. `--outdir <path>` writes somewhere other than
`module`.

Commit the generated sources. They are the output of a known configuration, and
a change in them after regenerating with the same swift-atproto version shows
that a Lexicon changed.

### Fetching only

`swift-atproto-fetch` fetches into the cache and generates nothing. Run it
before building with the build tool plugin. It needs the same permissions and
finds the configuration the same way as `swift-atproto`.

```bash
swift package --disable-experimental-prebuilts plugin \
  --allow-writing-to-package-directory \
  --allow-network-connections all:443 \
  swift-atproto-fetch
```

### Generating at build time

`ATProtoGenerator` generates the sources while the target builds, so they are
never written into your source tree. Apply it to a target:

```swift
.target(
  name: "Lexicon",
  dependencies: [.product(name: "SwiftAtproto", package: "swift-atproto")],
  plugins: [.plugin(name: "ATProtoGenerator", package: "swift-atproto")]
)
```

It reads `.atproto.json` from the target's directory if there is one, and from
the package root otherwise. Keep in mind:

- It cannot use the network, so fetch with `swift-atproto-fetch` first, with a
  cache next to the same `.atproto.json` the plugin reads.
- It cannot write into the package directory, so it cannot rebuild the cache.
  It works only while the cache is current, and so not with local dependencies,
  whose cache is rebuilt on every run. Use the command plugin for those.
- It reruns when the configuration file changes, not when a Lexicon file does.
  Fetch again after changing a dependency's files.

## See Also

- <doc:ConfigurationFile>
