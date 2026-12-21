# Maintaining harmony-ng-linux

How releases are made is in the [README](README.md#releases). This page covers what is not in there.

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
  - `README.md`: the install line and the links.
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
4. **Make a release** (the next `-N` on the same core). Its `get.sh` and packages name the new
   address.
5. **Update local checkouts:**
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
