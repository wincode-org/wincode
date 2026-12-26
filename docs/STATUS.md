# Status

As of 2026-12-26. winCode is pre-alpha. The first release, [0.1.0](releases/0.1.0.md), is source code and documentation only: there is no installer and no ready-made `wincode.exe`. The plan of record is [PLAN.md](PLAN.md). Every build named here went to a test app record in App Store Connect. "Valid" means that App Store Connect processed the build and accepted it, which is not App Review.

## The commands

All of them are in `packages/wincode_cli` ([its README](../packages/wincode_cli/README.md)), and are started with `wincode.exe`, which `packages/wincode_cli/tool/build_exe.dart` builds on Windows.

| Command | What it does | How far it is tested |
| --- | --- | --- |
| `wincode doctor` | Checks the setup. With `--store`, checks a finished IPA against the store rules | Works |
| `wincode init` | Writes `wincode.yaml` and, with `--workflow`, the workflow of the Mac lane | Works |
| `wincode preflight` | Read-only checks before an upload | Works |
| `wincode build` | Starts the app's workflow on a GitHub macOS runner, follows the run, and downloads and checks its unsigned IPA ([ADR-0015](adr/0015-wincode-build.md)) | Against a fake GitHub, and on a real macOS runner |
| `wincode build --lane pc` | Builds the unsigned IPA on the PC, in WSL2 ([ADR-0017](adr/0017-ipa-from-scratch.md)) | Builds 19 to 23, 25 and 26: valid, and run on an iPhone |
| `wincode sign` | Signs with the pinned zsign, in WSL2 on Windows, and checks every signature | On Windows, by the builds on this page. On Linux it runs zsign directly: exercised on Linux CI with a throwaway certificate and on Linux (WSL2) with a real key, not yet run on a real server |
| `wincode upload` | Uploads through the Build Uploads API after strict checks, and says when TestFlight waits for the export compliance answer | Against a fake App Store Connect, and for real since build 15 (valid). The export compliance message was right for a real build too, build 26 |
| `wincode ship` | Runs the whole chain: the checks that need no IPA, build, sign, check and upload. It asks for the name of the app before it uploads ([ADR-0019](adr/0019-wincode-ship.md)) | Against fakes, and for real in the PC lane: builds 24 to 26, all valid. Build 25, a new app from `flutter create`, was tested on an iPhone 15 with iOS 27.3.1. Build 26, another one, was made on a clean PC and opens on an iPhone 15 with iOS 27.3.1. No real build has gone through `ship` in the Mac lane |
| `wincode status` | Designed in [ADR-0013](adr/0013-wincode-cli-build-sign-upload.md) | Not built: it says "not implemented yet" |

## Setup

`tools/setup.ps1` sets up the PC lane ([ADR-0021](adr/0021-one-setup-script.md)). On 2026-12-26 it ran on a Windows 11 laptop that had never been used for winCode: all six steps at the first try, in 27 minutes. Build 26 was then made and uploaded there.

## The two lanes

- **The Mac lane is the default for store builds** ([ADR-0008](adr/0008-two-release-lanes.md)). A Mac builds the IPA with Xcode, and winCode signs and uploads it from Windows. The chain `build`, `sign`, `upload` ran end to end on a real macOS runner with build 16 of a test app (valid). [ADR-0015](adr/0015-wincode-build.md) lists what that run did not show.
- **The PC lane is opt-in, and it can build a real app.** Builds 20 and 22 are a real app with eleven native plugins, built from its sources on the PC, valid, and run on an iPhone. Four catalogs of its packages came from the stored result of an earlier job on a Mac.
- **What keeps the PC lane from being the default** is not the build: no build of it has been through App Review, and the legal review of Apple's SDK agreement is not done. Until that review, its builds go to a test app record only ([ADR-0017](adr/0017-ipa-from-scratch.md), "Acceptance").

## Asset catalogs

winCode compiles only an app's own simple asset catalog: PNG images, sRGB colours and an app icon, no dark variants ([ADR-0018](adr/0018-clean-room-catalog-compiler.md)). Builds 21 to 23 have proven it for a single-size icon, Flutter's default icon set and a launch colour. The icon set of flutter_launcher_icons matches the output of Apple's tool, but no uploaded build has carried it yet.

Every other catalog, those of packages included, needs a short job on a Mac ([ADR-0016](adr/0016-asset-catalog-cloud-job.md)). Its result is kept, and the job runs again only when an input changes.

## Behind the commands

- **A tested Dart library,** `packages/wincode_core`. It reads an app's Xcode flavors and builds its `Info.plist` and entitlements, drives `gen_snapshot` for iOS (built on Linux) the way `flutter_tools` does, builds the Swift runner and the plugin packages, writes plugin resource bundles the way Xcode does, and makes the small Mach-O edits a release bundle needs.
- **Spikes with recorded results,** in [spikes](spikes). A Flutter counter app built on Windows ran on an iPhone (spike B), and a build signed and uploaded from Windows was processed as valid by App Store Connect (spike C, with an `Assets.car` made by Xcode on a Mac).

There is no hot reload, debugging or GUI, and no command installs an app on an iPhone.

## The history of this repository

It was imported from an earlier private repository. Pull request numbers in older merge-commit messages (for example "Merge pull request #37") refer to that private archive, not to this repository.
