# Maintaining harmony-ng-linux

## Releases

Core updates and releases happen by themselves; the next section has the details.

- **A new core release:** every 6 hours a workflow checks harmony-ng's releases. For a newer one it
  opens a PR moving `core/` to it. A patch or minor release (4.0.x, 4.x) merges itself once CI
  passes; a major release (5.0.0) waits for a maintainer. Once it is merged, CI publishes the
  release `v<core>-1`.
- **A change made here:** Actions → Release → Run workflow tags the next revision on the same core
  (`v4.0.1-2` after `v4.0.1-1`).

A release is core's version and this project's revision of it: `v4.0.1-1` is the first release on
harmony-ng v4.0.1, `v4.0.1-2` the next one on the same core, and a newer core starts again at `-1`.
For each such tag, CI builds and tests the three packages. If they pass, it publishes them as a GitHub
release with `get.sh`, the Raspberry Pi image, its `rpi-imager.json` and `sha256sums.txt`. That
release becomes the latest one: the one `get.sh` and Imager install. A tag that does not match
`core/` (`v4.0.2-1` while core is v4.0.1) fails before anything is published.

Each package records its release in `RELEASE` and the repository it was built in in `REPOSITORY`;
install.sh copies `RELEASE` to `/data/harmony/RELEASE`.

## Automatic releases

| What | When | Script |
| --- | --- | --- |
| Check for a newer core release | every 6 hours (`core-update.yml`; also Actions → core update → Run) | `tools/core-update.sh` |
| Update PR `core: vX.Y.Z` | patch or minor: merges itself once the 3 required checks pass. Major: label `needs-review`, a maintainer merges | same |
| Release `v<core>-1` | CI on `main`, when `core/` is on a core release with no release here yet | `tools/auto-release.sh new-core` |
| Release `v<core>-N+1` | Actions → Release → Run workflow (`release.yml`), for changes made here | `tools/auto-release.sh next` |
| Build and publish | the tag's CI run: packages, Pi image, `rpi-imager.json`, `sha256sums.txt` | `ci.yml`, `image/release-image.sh` |
| Prune | after each release: Pi images stay on the newest 3 releases only | `tools/prune-images.sh` |

- **Failures:**
  - If an update PR fails CI, it stays open and GitHub emails the failure.
  - A newer core release closes it as superseded and opens a new one.
  - A failing release tag publishes nothing; fix it on `main`, then use the Release button.
- **Each script has a dry run.** `--dry-run` shows what it would do and changes nothing (it needs
  `gh` signed in): `tools/core-update.sh --dry-run`, `tools/auto-release.sh new-core --dry-run`,
  `tools/prune-images.sh 3 --dry-run`.
- **Storage:** release files don't count against any GitHub storage quota; only each file's 2 GB limit
  applies, and the image is about 600 MB. Workflow artifacts are only used to pass builds between
  jobs, so they are kept for 3 days (the image for 1).
- **GitHub pauses scheduled workflows** in a public repository after 60 days with no activity, and
  emails a warning first. A core update counts as activity. If it is paused, use Actions → core
  update → Enable workflow.

### The release token (one time)

GitHub doesn't let a workflow's own token start other workflows. So a PR it opens would never get its
CI, and a tag it pushes would never be released. Three jobs need another token: `core update`,
`auto-release` in CI, and `Release`. They take it from, in this order:

1. **The Harmony-NG GitHub App**, when the repository variable `RELEASE_APP_CLIENT_ID` is set.
   `actions/create-github-app-token` (v3.5.0 or later) gets the App's token with the job's OIDC
   token (`id-token: write`), with no private key: the App trusts `core-update.yml`, `ci.yml` and
   `release.yml` on `main` ([workload federation](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/workload-federation-in-github-apps)).
   An organization owner sets it up:
   - a private App of the organization, installed on `harmony-ng-linux` only;
   - repository permissions: Contents read and write, Pull requests read and write; no webhook;
   - its client ID in Settings → Secrets and variables → Actions → Variables, as
     `RELEASE_APP_CLIENT_ID`.

   If workload federation (in public preview) gives trouble, add a private key of the App as a
   secret and pass it to the three `create-github-app-token` steps as `private-key`.
2. **The secret `RELEASE_BOT_TOKEN`**, a fine-grained personal token (repository access: only
   `harmony-ng-linux`, resource owner Harmony-NG; Contents and Pull requests read and write). It
   stays until a core update and a release have worked with the App, and is then deleted.

With neither, `core update` and `auto-release` only warn and do nothing, and `Release` fails.

Also: Settings → General → Pull Requests → **Allow auto-merge** must be on.

## Where the project's address is written

The repository moved from `dwglazer/harmony-ng-linux` into the Harmony-NG organization on 2026-12-22.
Most of the project does not write down its own address:

- **Release workflow:** CI takes the address from `$GITHUB_REPOSITORY`.
  - `tools/release-assets.sh` writes it into the released `get.sh`, both its default and its usage
    line.
  - Each package records it in `REPOSITORY`.
  - The release notes link to it.
- **The address is written by hand in only two places:**
  - `install/get.sh`: the `REPO=${HARMONY_LINUX_REPO:-...}` default, which only a `get.sh` taken from
    the source tree uses;
  - `README.md` and `docs/`: the install line, the Imager URL and the links.
- **Core** is the organization's too: the submodule URL and the web UI downloads use
  `Harmony-NG/harmony-ng`.

## The move into the organization

- GitHub redirects the old address to the new one: web pages, `git clone` and release downloads,
  including `releases/latest/download/get.sh`. One-line installs and Imager content repository URLs
  written down before the move keep working.
- The redirect only lasts while nothing new takes the old name. Never create or fork a repository
  called `harmony-ng-linux` under `dwglazer` again.
- The settings moved with the repository and were checked after the move: the `main` ruleset (no
  deletion or force push; required checks `build-test (arm64)`, `build-test (armhf)` and
  `build-test (x86_64)`; no bypass), auto-merge, auto-delete of head branches, the workflows and
  `RELEASE_BOT_TOKEN`.
- **Still to do:** the Harmony-NG GitHub App for the release token, then delete `RELEASE_BOT_TOKEN`
  ([above](#the-release-token-one-time), [#26](https://github.com/Harmony-NG/harmony-ng-linux/issues/26)).
- A local checkout from before the move:
  `git remote set-url origin https://github.com/Harmony-NG/harmony-ng-linux.git`

## Online updates

The web UI's update page installs releases with `install/update.sh` (`/data/harmony/update.sh`, which
hub_daemon runs), as a Hub does with its own.

- **What a release publishes.** The release job runs `tools/ota-publish.sh`: for each package built
  with online updates, a folder `linux-<arch>/` on the `ota` branch with `VERSION` (`4.0.1-2`), the
  package, the web UI of its core release, `manifest.json` (`version` 4.0.1, `release` 4.0.1-2,
  `platform` linux-<arch> and the SHA-256 of both files) and `manifest.json.sig`. The branch holds the
  newest release only: one commit, replaced by each release.
- **Signing.** The organization secret `OTA_LINUX_SIGNING_KEY` (this repository only) signs the
  manifests. Its public key is `src/ota_pubkey.txt`, built into `hub_ota_verify`; core's
  `ota_keys.h` never has it, so a Hub never trusts a Linux release, and a Linux build only takes a
  manifest for its own `linux-<arch>`. `ota-publish.sh` refuses a secret whose public key is not
  `src/ota_pubkey.txt`. Without the secret a release is published without online update folders,
  with a warning. The organization keeps a private copy of the secret.
- **Where a box looks.** `build.sh` builds the repository it runs in (`$GITHUB_REPOSITORY`) into the
  programs: the `ota` branch of that repository (`hub_ota_verify --source`) and its release pages.
  Nothing names the address by hand.
- **Versions.** A release tag's build gets its release number (`HARMONY_RELEASE` → core's
  `PLATFORM_OTA_REVISION`), so hub_daemon offers 4.0.1-2 over 4.0.1-1, and 4.0.2-1 over both
  (harmony-ng#960). `/data/harmony/VERSION` holds the installed release.
- **The core it needs.** `build.sh` turns online updates on only when core takes a host build's
  release number (`ota_source.h`, harmony-ng#960; the update platform and source came with #934).
  With an older core the update routes answer 501, `hub_ota_verify` accepts nothing, the package
  has no `OTA_PLATFORM`, and a release publishes no update folders.
- **An update.** `update.sh` verifies the manifest and both files, waits for an activity switch to
  end, keeps the installed files in `/data/harmony/.rollback`, installs the new ones (programs,
  scripts, systemd units, hub_rf with its unit and udev rule, the web UI) and restarts the services.
  When hub_daemon does not answer with the new version within 90 s, the old files go back.
- **Tests.** `tests/test_update.sh` publishes test releases with `ota-publish.sh` and a test key and
  installs them with `update.sh`. It is skipped with a core without #960; `HARMONY_CORE=<core
  checkout> tests/test_update.sh` runs it against another core.
