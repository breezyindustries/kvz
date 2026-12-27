# Releasing and CI

## Version numbers

A kvz release is named after the Kubernetes version it embeds, plus a release
number:

```
v1.37.2-12
└──┬───┘ └┬┘
   │      └─ release number: one higher than the last release, never resets
   └──────── the upstream Kubernetes version inside (K8S_VERSION in the Makefile)
```

- **Upgrading Kubernetes** changes the first part: `v1.37.2-12` is followed by
  `v1.37.3-13`.
- **A kvz-only fix** changes only the number: `v1.37.2-12` is followed by
  `v1.37.2-13`.
- **Sorting:** the release number alone orders every release, across Kubernetes
  versions.
- **The binary:** `kvz version` prints both parts:
  `kvz v1.37.2-12 (Kubernetes v1.37.2)`. Builds that aren't from a release tag
  report `v1.37.2-dev+<commit>`.

In strict semver, a hyphen marks a pre-release, so semver tools would sort
`v1.37.2-12` before `v1.37.2`. Homebrew, Go and GitHub don't apply that rule,
and kvz never publishes a bare `v1.37.2`, so this doesn't come up in practice.

## Cutting a release

1. Make sure the `main` build is green in Buildkite.
2. On that build, press **Release**. The next step runs
   `hack/release/tag.sh`, which works out the next version
   (`hack/release/next-version.sh`) and pushes the tag.
3. The tag starts a release build that:
   1. builds the pod kernel (`kernel/build.sh`),
   2. builds `kvz` with the version stamped in,
   3. signs it with the Developer ID certificate (hardened runtime plus the
      virtualization entitlement) and notarizes it with Apple,
   4. packages `kvz-<version>-darwin-arm64.tar.gz` (the binary and the kernel),
   5. creates the GitHub release, with notes generated from Conventional Commit
      subjects (`hack/release/notes.sh`) and the Homebrew formula (`kvz.rb`)
      beside the tarball.

The [Homebrew tap](#homebrew-tap) picks the formula up within an hour. Users
then get the release with `brew upgrade kvz`.

### Without Buildkite

Until release agents and the Apple secrets are set up, a maintainer can cut a
release from a Mac with the same scripts. The binary is then ad-hoc signed (as
`make build` does) instead of notarized:

```sh
git checkout main && git pull
tag=$(hack/release/next-version.sh)
git tag -a "$tag" -m "kvz $tag" && git push origin "$tag"
make build KVZ_VERSION="$tag"
hack/release/package.sh "$tag"           # uses ~/.kvz/kernel/Image and its config
hack/release/publish.sh "$tag"           # needs gh logged in
gh workflow run update-kvz.yml --repo breezyindustries/homebrew-quark   # or wait an hour
```

To preview the next version and its notes locally:

```sh
hack/release/next-version.sh
hack/release/notes.sh "$(hack/release/next-version.sh)"
```

## Website

[`site/`](../site) is https://kvz.systems: static HTML, CSS and JS. Preview it
with:

```sh
python3 -m http.server 8787 --directory site
```

Cloudflare Pages builds it from this repo. Every push to `main` goes live, and
every other branch gets a preview address. The Pages project's settings are:

| Setting | Value |
|---|---|
| Repository | `breezyindustries/kvz` |
| Production branch | `main` |
| Framework preset | None |
| Build command | `hack/llms-full.sh site/llms-full.txt` |
| Build output directory | `site` |
| Custom domain | `kvz.systems` |

`kvz.pages.dev` is somebody else's site, so never link to it.

### Docs for AI agents

[kvz.systems/llms.txt](https://kvz.systems/llms.txt)
([`site/llms.txt`](../site/llms.txt)) is the entry point for AI agents. It links
to the raw Markdown docs on `main`. `llms-full.txt`, a single-file copy of the
docs, isn't in the repo: the website's build writes it. If you add, rename or
remove a doc, update the links in `llms.txt` and the file list in
`hack/llms-full.sh`.

## Buildkite setup

### Pipeline

Create one pipeline for `breezyindustries/kvz` with this single step:

```yaml
steps:
  - command: buildkite-agent pipeline upload
```

Then turn on **Build tags** and **Build pull requests** in the pipeline's
GitHub settings. Everything else lives in
[`.buildkite/pipeline.yml`](../.buildkite/pipeline.yml).

### Agents

All steps run on the `macos` queue. kvz only runs on macOS, and its tests boot
real VMs, which hosted CI can't do because Virtualization.framework doesn't
nest. Use dedicated Apple Silicon Macs on macOS 26 or later, with:

- the Buildkite agent, started with `tags="queue=macos"` and running in the
  logged-in user's session (a LaunchAgent, not a LaunchDaemon), because
  Virtualization.framework needs a GUI session;
- Go (the version in `go.mod`), the Xcode command line tools, `git` and `gh`;
- Apple's `container` tool, for building the pod kernel;
- the pod kernel at `~/.kvz/kernel/Image`, for end-to-end tests;
- optionally `tart`, plus `KVZ_E2E_MACOS_IMAGE` in the agent environment, to
  run the macOS VM test.

The end-to-end step runs one cluster per Mac at a time
(`concurrency_group: kvz/e2e/<agent>`). Don't run a personal kvz on CI Macs,
because the pod network uses fixed subnets.

### Secrets

Store these as [Buildkite secrets](https://buildkite.com/docs/pipelines/security/secrets/buildkite-secrets).
The steps read them with `buildkite-agent secret get`.

| Secret | Used for | What it is |
|---|---|---|
| `GITHUB_TOKEN` | pushing the release tag, creating the GitHub release | fine-grained token for `breezyindustries/kvz` with contents: read and write |
| `APPLE_SIGNING_IDENTITY` | code signing | the certificate name, such as `Developer ID Application: Example Inc (TEAMID1234)` |
| `APPLE_API_KEY` | notarization | contents of an App Store Connect API key (`.p8`) with the Developer role |
| `APPLE_API_KEY_ID` | notarization | that key's ID |
| `APPLE_API_ISSUER` | notarization | your App Store Connect issuer ID |

The **Developer ID Application certificate and its private key** must also be
in a keychain the agent user can read, because `codesign` uses the keychain,
not a file. Import it once on each release agent:

```sh
security import developer-id.p12 -k ~/Library/Keychains/login.keychain-db -T /usr/bin/codesign
```

Only the release steps (tag builds and the **Tag release** step on `main`) read
secrets. Pull request builds never do.

## Homebrew tap

`brew install breezyindustries/quark/kvz` reads `Formula/kvz.rb` in
[breezyindustries/homebrew-quark](https://github.com/breezyindustries/homebrew-quark),
the tap kvz shares with [quark](https://github.com/breezyindustries/quark).
Every release publishes its formula, written by `hack/release/formula.sh` from
[`packaging/homebrew/kvz.rb.tmpl`](../packaging/homebrew/kvz.rb.tmpl), so change
the template in this repo, not the formula in the tap.

The tap fetches the formula itself, so this repo needs no token for it. Its
workflow runs every hour and takes the formula of the latest release when its
version is higher than the one it has. The workflow is a copy of
[`packaging/homebrew/tap/update-kvz.yml`](../packaging/homebrew/tap/update-kvz.yml);
after a change to it here, copy it to the tap's `.github/workflows/`.

The formula installs a prebuilt, signed and notarized binary, plus the pod
kernel at `share/kvz/kernel/Image` with its `config`. kvz finds the kernel there
on its own and prefers it over `~/.kvz/kernel`.
Release assets must be publicly downloadable for `brew install` to work, which
means the `kvz` repository has to be public.
