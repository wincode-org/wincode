# 0021. One script sets up the PC lane, in folders and a distribution of its own

- Status: Accepted (2026-12-26, after the test on a clean PC)
- Date: 2026-12-25

## Context

The PC lane needs Flutter with LF line ends, a WSL2 toolchain with the iOS SDK, a `gen_snapshot` for the Flutter release, the pinned zsign and `wincode.exe`. Each had its script or its printed commands, in five places, in an order that nothing wrote down. Two mistakes were easy to make and showed late: a Flutter checkout with CRLF line ends (ADR-0019), and a distribution where a tool was missing.

## Decision

- **`tools/setup.ps1` runs what is there** and holds no copy of it: `tools/setup-wsl-toolchain.sh`, `engine/sync.sh`, `engine/build.sh`, `spikes/c-store-acceptance/build-zsign.sh` and `packages/wincode_cli/tool/build_exe.dart`.
- **It is a script for Windows PowerShell 5.1,** which every Windows PC has. A `wincode setup` command would need the program that setup builds.
- **WSL2 gets a distribution of winCode's own,** `wincode`. The toolchain script writes `/etc/wsl.conf` and makes a user without a password, which it should not do in a distribution that someone works in. The distribution's disk is in winCode's folder.
- **It changes no environment variable** and prints the lines that a window needs. `FLUTTER_ROOT` and `PATH` belong to the user, who may have another Flutter.
- **One question, after a plan** with the disk space and time of each step. What would stop a late step is looked at before the question: `Xcode.xip`, the disk space, a checkout with changes.
- **A step is finished when its result is there,** not when a log says so. The toolchain also leaves a mark, because its last part is a test build that leaves nothing else.
- **No Apple account.** Setup asks for no password, key or token, and says where `Xcode.xip` comes from instead of fetching it.

## Consequences

- Each window needs `FLUTTER_ROOT` and the `Path` entry. `WINCODE_WSL_DISTRO` is needed until `wincode doctor --sign` has recorded the distribution.
- A second distribution costs disk space for someone who already has the toolchain in another one.
- Setup knows one Flutter release. The next one means a new version in the script and a new `gen_snapshot`.
- `build-zsign.sh` is used from the folder of a finished spike.

## The test on a clean PC (2026-12-26)

A Windows 11 Pro laptop, x64, with 16 GB of memory and WSL 2.6.1, never used for winCode. With winCode at `936356f`, setup ran all six steps at the first try in 27 minutes; the PC it was written on had needed 46. `flutter create`, `init`, `doctor --sign` and `ship` then gave build 26, processed as valid ([producer matrix](../producer-matrix.md), "Build 26").

What stopped the user was not a step but the words around it, and they were changed:

- **A wrong path to `Xcode.xip`** was called "not an Xcode.xip". Setup now says that the file was not found, and lists the `.xip` files of that folder.
- **The blocks were pasted into Command Prompt.** The README says how to open PowerShell before the first block, and setup says it at its end.

## Alternatives considered

- **Use the default distribution:** no variable is needed, but setup would change a system that is not winCode's.
- **An installer or a ready-made WSL2 image:** later, with a binary release. It could not hold the iOS SDK either.
- **Set the variables for the user:** convenient, but it changes the user's other Flutter work without a word in the window where it shows.
