# adr

Architecture Decision Records. Copy `0000-template.md` for each new decision.

| ADR | Decision | Status |
| --- | --- | --- |
| [0001](0001-wsl2-toolchain.md) | Run the build toolchain in WSL2 | Accepted |
| [0002](0002-dart-cli.md) | Write the CLI in Dart | Proposed |
| [0003](0003-swiftpm-only-plugins-v1.md) | Support only Swift Package Manager plugins in v1 | Proposed |
| [0004](0004-gen-snapshot-on-linux.md) | Build the iOS gen_snapshot on Linux from the Dart SDK | Accepted |
| [0005](0005-device-link-apple-device-service.md) | Reach the iPhone through Apple's Windows device service | Accepted |
| [0006](0006-keep-code-in-wincode.md) | Keep all of winCode's code in the winCode repository | Accepted |
| [0007](0007-vendor-xtool-source.md) | Keep a copy of xtool's source in third_party/xtool | Accepted |
| [0008](0008-two-release-lanes.md) | Two release lanes: pure Windows and cloud Mac | Proposed |
| [0009](0009-store-signing-in-wincode.md) | winCode owns store signing and never revokes certificates on its own | Proposed |
| [0010](0010-native-build-hooks.md) | Run Dart build hooks ourselves, with an xcrun shim for the Darwin SDK | Accepted |
| [0011](0011-store-bundle-rules.md) | Store bundle rules: what a Windows-built store bundle matches in Xcode's, and what it never fakes | Proposed |
| [0012](0012-linux-toolchain-gaps-and-hybrid-lane.md) | Linux toolchain gaps, and the hybrid lane for apps that need a Mac build | Proposed |
| [0013](0013-wincode-cli-build-sign-upload.md) | wincode CLI: build, sign, upload | Proposed |
| [0014](0014-one-project-many-apps.md) | One project, many apps: several apps in one wincode.yaml, a credentials reference per app | Accepted |
| [0015](0015-wincode-build.md) | wincode build: the unsigned IPA from a GitHub macOS runner, started and followed through GitHub's REST API | Accepted |
| [0016](0016-asset-catalog-cloud-job.md) | A cloud job compiles asset catalogs with `actool`, cached by a hash of its inputs (built, and proven by build 18) | Proposed |
| [0017](0017-ipa-from-scratch.md) | An IPA from scratch: `wincode build --lane pc` assembles the bundle from the app's sources, checked by rules instead of an Xcode-built copy (an opt-in lane; `mac` stays the default) | Accepted |
| [0018](0018-clean-room-catalog-compiler.md) | A clean-room catalog compiler makes the app catalog on the PC; the cloud job keeps package catalogs and stays the oracle (built, proven by builds 21 to 23, and the default for in-scope catalogs) | Accepted |
| [0019](0019-wincode-ship.md) | wincode ship: build, sign, check and upload one app in one command, with the confirmation just before the upload (run for real in the pc lane: builds 24 to 26, all valid, build 25 tested on an iPhone; in the mac lane tested with fakes only) | Accepted for the pc lane, Proposed for the mac lane |
| [0020](0020-source-available-licence.md) | winCode is source available, under its own licence; outside pull requests are not accepted | Accepted |
| [0021](0021-one-setup-script.md) | One script, `tools/setup.ps1`, sets up the PC lane in folders and a WSL2 distribution of its own (tested on a clean PC, which then made build 26) | Accepted |
| [0022](0022-launch-screen-of-the-template.md) | The pc lane makes the launch screen of Flutter's template as `UILaunchScreen`, in the IPA only, and stops on any other storyboard (proven by build 25) | Accepted |
| [0023](0023-line-ends-of-the-commit.md) | The pc lane takes the app's files from the commit, not from the disk, and stops on a package from git with CRLF line ends | Proposed |
