# Contributing to winCode

winCode is source available, not open source ([LICENSE](LICENSE), [ADR-0020](docs/adr/0020-source-available-licence.md)).

- **Outside pull requests are not accepted.** That includes patches posted in an issue.
- **Bug reports and ideas are welcome:** open an [issue](https://github.com/wincode-org/wincode/issues/new/choose). A device report (does winCode work on your iPhone?) helps too.
- **Security problems** go through [SECURITY.md](SECURITY.md), never through a public issue.

winCode is pre-alpha, so expect things to move. The rest of this file is how the maintainer works on winCode.

## Workflow

- Every change goes through a branch and a pull request. Nobody pushes to `main`.
- Keep PRs small and focused. One concern per PR.
- Fill in the PR template, including test evidence and, for device-related changes, the device and iOS version.
- CI must be green and `main` keeps a linear history: pull requests are squash-merged, one commit per PR.

## Commits and PR titles

We use [Conventional Commits](https://www.conventionalcommits.org/): `type(scope): summary`, for example `feat(cli): add build ipa command`. Common types: `feat`, `fix`, `docs`, `chore`, `refactor`, `test`, `ci`. The PR title is checked in CI and is used as the squash commit message, so it must follow the same format. Releases are generated from these messages by release-please.

## DCO sign-off

Every commit must be signed off to certify the [Developer Certificate of Origin](https://developercertificate.org/):

```
git commit -s -m "feat(cli): ..."
```

This adds a `Signed-off-by: Your Name <you@example.com>` line. Use your real name.

The **DCO** check (`.github/workflows/dco.yml`) fails a PR if any commit in it lacks that line. To fix it:

```
git commit --amend -s --no-edit      # only the last commit is unsigned
git rebase --signoff origin/main     # several commits are unsigned
git push --force-with-lease          # then force-push your branch
```

## Hygiene check

The **names, paths and keys** check (`.github/workflows/hygiene.yml`, `tools/scan-hygiene.sh`) fails a PR that adds a personal path, a key, a team-ID-shaped bundle ID, a certificate, a provisioning profile, an IPA, an Xcode archive, a `.dSYM` bundle or a `Payload/` folder. It also checks names that must not be public. That list is a repository secret, because the list itself would name them, and the check prints where a problem is, never what it found.

- **On a PC without the list,** the other rules still run: `HYGIENE_FORK_PR=true tools/scan-hygiene.sh --base origin/main`.
- **In CI,** a run for `main` or for a branch in this repository **fails if the list is empty**, so a deleted or renamed secret cannot turn the check green. The same applies to Dependabot PRs, which read Dependabot secrets, not Actions secrets: the secret must be set in both places.

## Releases

[release-please](https://github.com/googleapis/release-please) opens the release PR from Conventional Commits and keeps it up to date. The maintainer decides when to release. Merging that PR makes the tag, such as `v0.1.0`, and the GitHub release with the changelog. A release is source code and documentation, with no program attached. Its notes in plain words are in [docs/releases](docs/releases).

That PR is opened with the default `GITHUB_TOKEN`, and GitHub does not start the usual checks for it: its workflow runs stay in `action_required` with no jobs, so the required checks never report and the PR stays blocked. Until a token for release-please that is not the default one is chosen, the maintainer approves its workflow runs manually. This section will say which token when it is chosen.

## Clean-room rule for Apple file formats

Some parts of winCode (for example the `Assets.car` compiler) must produce Apple file formats that Apple does not document. To keep the project legally clean:

1. **Spec first.** Observe outputs (files produced by real Xcode on Apple hardware, public documentation, open-source tools) and write the format spec in `docs/formats/` before any implementation.
2. **Implement from the spec only.** The person writing the implementation works from the spec, not from Apple software. Whoever works on the catalog compiler does not read the asset catalog code or docs of xtool 2.0 or xcross either ([ADR-0018](docs/adr/0018-clean-room-catalog-compiler.md), section 6).
3. **Never decompile or disassemble Apple tools or frameworks** (`actool`, `ibtool`, CoreUI, Xcode itself). Inspecting file formats and outputs is fine; reverse engineering Apple's software is not.
4. **Record provenance.** The PR template has a checkbox for "touches Apple formats"; if ticked, say where each fact in the spec came from.

## Never commit

Xcode or Apple SDK files, `.xip` archives, certificates, `.p8`, `.p12`, `.mobileprovision` files, built apps (`.ipa`, `.xcarchive`, `.dSYM`, `Payload/`), or any credentials. See `.gitignore`; the hygiene check fails on them.

## Decisions

Significant design decisions are written up as ADRs in `docs/adr/` (copy `0000-template.md`).

## Conduct

By participating you agree to the [Code of Conduct](CODE_OF_CONDUCT.md).
