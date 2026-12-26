# 0023. The pc lane takes the app's files from the commit, not from the disk

- Status: Proposed
- Date: 2026-12-26
- Amends: [ADR-0017](0017-ipa-from-scratch.md), section 4 (the copy of the commit)

## Context

The pc lane builds a commit ([ADR-0017](0017-ipa-from-scratch.md), section 4), but it copied the files of that commit from the disk. Git for Windows has `core.autocrlf=true` by default: it writes CRLF where the commit has LF, and `git status` reports no change. So the same commit could give different files.

**Measured on 2026-12-26.** One app, a `flutter create` project of Flutter 3.47.5 with two text assets and a text of several lines in its Dart code, was committed with LF and checked out three times: twice with LF, and once with `core.autocrlf=true`, which gave 97 files CRLF. `wincode build --lane pc` built each.

| Compared | Result |
| --- | --- |
| LF and LF, the control | The unsigned IPAs are equal, byte for byte |
| LF and CRLF | 57 of 59 files are equal. The two text assets in `flutter_assets` differ, in their line ends only |

`App`, `Runner` and `Info.plist` are among the equal files. The app had no privacy manifest of its own, which is a text file too.

**Packages from git have the same problem.** Pub checks them out with the user's setting. A small app with one such package was bundled both ways with `flutter build bundle`: the package's text asset differs, and so does `NOTICES.Z`, which holds its licence. Packages from pub.dev are archives, and git does not touch them.

## Decision

- **The app's files:** git writes the build's copy (`git checkout-index`), with `core.autocrlf=false` and `core.eol=lf` for that one command. The copy has the bytes of the commit, whatever the disk has. The repository's own `.gitattributes` still applies, so a file with `eol=crlf` keeps CRLF. No setting and no file of the user is changed. Measured the same day with the CRLF checkout above: its unsigned IPA is now equal to that of the LF one, byte for byte.
- **Packages from git:** the lane stops when a file that has LF in the package's commit has CRLF on the disk. The first step of `wincode ship` finds it when `flutter pub get` has run in the project, and the build looks again after its own `flutter pub get`. The message has the four git commands that check the package out again with LF. winCode does not run them itself: the folder is pub's cache, and other projects use it.

## Consequences

- One commit gives one IPA on every PC, as far as line ends go.
- A file that git was told to ignore changes in (`--skip-worktree`, `--assume-unchanged`) now goes into the build as the commit has it. Before, the edited file went in without a word.
- On a PC with git's default setting, an app with a package from git has to run the four commands once for each such package version.
- The Flutter SDK has the same rule already: the lane stops on a CRLF checkout (ADR-0017).

## Alternatives considered

- **Stop on CRLF in the app's own files too.** Most Windows checkouts have it, so most users would have to change their setting for something that winCode can read from git.
- **Turn CRLF into LF in the copy.** A file that the commit has with CRLF would change, and winCode would have to guess which files are text.
- **Check the packages out again in a folder of winCode's own.** It would need its own `package_config.json`. That is more to go wrong than a stop with four commands.
