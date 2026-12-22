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
CI, and a tag it pushes would never be released. The automation uses a token in the repository
secret `RELEASE_BOT_TOKEN`. Without the secret, the workflows only warn and do nothing.

1. Make a fine-grained personal access token (Settings → Developer settings → Personal access tokens
   → Fine-grained tokens → Generate new token):
   - repository access: only `harmony-ng-linux`;
   - permissions: Contents read and write, Pull requests read and write;
   - expiration: up to a year.
2. Save it in the repository: Settings → Secrets and variables → Actions → New repository secret,
   named `RELEASE_BOT_TOKEN`.
3. Turn on Settings → General → Pull Requests → **Allow auto-merge**.
4. Before the token expires, make a new one and replace the secret. GitHub emails a reminder.

After the move into the organization, replace the personal token with a Harmony-NG GitHub App, so
that nothing depends on one person's account. In the workflows, an `actions/create-github-app-token`
step then produces the token.

## Where the project's address is written

The repository is planned to move from `dwglazer/harmony-ng-linux` into the Harmony-NG organization.
Most of the project does not write down its own address:

- **Release workflow:** CI takes the address from `$GITHUB_REPOSITORY`.
  - `tools/release-assets.sh` writes it into the released `get.sh`, both its default and its usage
    line.
  - Each package records it in `REPOSITORY`.
  - The release notes link to it.

  A release made after the move points at the new address with nothing to change.
- **The address is written by hand in only two places**, both to be changed after the move:
  - `install/get.sh`: the `REPO=${HARMONY_LINUX_REPO:-...}` default, which only a `get.sh` taken from
    the source tree uses;
  - `README.md` and `docs/`: the install line, the Imager URL and the links.
- **Core** is already the organization's: the submodule URL and the web UI downloads use
  `Harmony-NG/harmony-ng`.

`git grep dwglazer` lists every place that names the old address.

## Moving the repository into the organization

1. **Transfer.** The owner opens Settings → General → Transfer and picks Harmony-NG. An organization
   owner accepts.
   - GitHub then redirects the old address to the new one: web pages, `git clone` and release
     downloads, including `releases/latest/download/get.sh`. One-line installs already written down
     keep working.
   - The redirect only lasts while nothing new takes the old name. Never create or fork a repository
     called `harmony-ng-linux` under `dwglazer` again.
2. **Update the hand-written addresses in one PR:**
   - `git grep -l dwglazer/harmony-ng-linux | xargs sed -i 's|dwglazer/harmony-ng-linux|Harmony-NG/harmony-ng-linux|g'`
   - then `tests/run.sh`.
3. **Check the settings that should move with the repository.** If one didn't, set it again:
   - the `main` ruleset (no deletion or force push; required checks `build-test (arm64)`,
     `build-test (armhf)` and `build-test (x86_64)`; no bypass);
   - auto-delete of head branches;
   - Actions enabled, and Actions approval for pull requests from forks.
4. **Replace `RELEASE_BOT_TOKEN`** with an organization GitHub App (see above), and check that the
   secret is still there.
5. **Make a release** (the next `-N` on the same core). Its `get.sh` and packages name the new
   address.
6. **Update local checkouts:**
   `git remote set-url origin https://github.com/Harmony-NG/harmony-ng-linux.git`

## Online updates (PR #10, not merged yet)

The web UI's updates need three things:
- the organization's Linux-only signing key, as an organization secret that this repository can use;
- core with Harmony-NG/harmony-ng#934;
- update folders published from the release workflow.

When that PR is finished, its default update URL must come from `$GITHUB_REPOSITORY` at build time, as
`get.sh` does, not from an address written in `src/platform_linux.h` or `install/update.sh`.

Core compares a candidate version against its own built-in version (`4.0.1`) and ignores anything
after a `-`. So with core as it is, a new revision of the same core (`v4.0.1-2` over `v4.0.1-1`)
installs with `get.sh` but is not offered as an online update. Offering it needs a small core change
that tells core about the revision.
