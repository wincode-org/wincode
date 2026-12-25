# winCode

Build, sign and ship Flutter iOS apps from Windows. Early stage: real apps still go through a macOS hybrid lane, and most asset catalogs still need a Mac.

**Status: pre-alpha.** The `wincode` commands that work so far are `wincode doctor`, `wincode preflight` (read-only checks before an upload), `wincode init` (writes `wincode.yaml`), `wincode sign` (signs with the pinned zsign, in WSL2 on Windows, and checks every signature; one IPA it signed was uploaded to the test app record, installed from TestFlight and verified on a device; on Linux it runs zsign directly: built, exercised on Linux CI with a throwaway certificate and on Linux (WSL2) with a real key, not yet run on a real server) and `wincode upload` (uploads through the Build Uploads API after strict checks; tested against a fake App Store Connect, and exercised against App Store Connect from wincode (build 15, VALID)) and `wincode build` (starts the app's workflow on a GitHub macOS runner, follows the run, and downloads and checks its unsigned IPA; tested against a fake GitHub, and exercised on a real macOS runner) (`packages/wincode_cli`); `wincode status` is designed in [ADR-0013](docs/adr/0013-wincode-cli-build-sign-upload.md) and says "not implemented yet". The chain `build`, `sign`, `upload` was exercised end to end on a real macOS runner: build, sign, upload, VALID (test app, build 16); [ADR-0015](docs/adr/0015-wincode-build.md) lists what that run did not show. `wincode ship` runs the whole chain in one command: the checks that need no IPA first, then build, sign, check and upload, and it asks for the name of the app before it uploads ([ADR-0019](docs/adr/0019-wincode-ship.md)). It is tested against fakes only: no real build has gone through `ship` yet. Real apps still go to App Store Connect through a hybrid lane in which a Mac builds the IPA, and a build made without a Mac has been processed by App Store Connect but has not been through App Review. The plan of record is in [docs/PLAN.md](docs/PLAN.md).

What exists today:

- **A tested Dart library,** `packages/wincode_core`: it reads an app's Xcode flavors and builds its `Info.plist` and entitlements, drives `gen_snapshot` for iOS (built on Linux) the way `flutter_tools` does, builds the Swift runner and the plugin packages, writes plugin resource bundles the way Xcode does, and makes the small Mach-O edits a release bundle needs.
- **Spikes with recorded results,** in [docs/spikes](docs/spikes): a Flutter counter app built on Windows ran on an iPhone (spike B), and a build signed and uploaded from Windows was processed as valid by App Store Connect (spike C, with an `Assets.car` made by Xcode on a Mac).
- **What is missing:** winCode compiles only an app's own simple asset catalog (PNG images, sRGB colours and an app icon, no dark variants). Three uploaded builds have proven it for a single-size icon, Flutter's default icon set and a launch colour; the icon set of flutter_launcher_icons matches the output of Apple's tool, but no uploaded build has carried it yet ([ADR-0018](docs/adr/0018-clean-room-catalog-compiler.md)). Every other catalog, those of packages included, still needs a short job on a Mac ([ADR-0016](docs/adr/0016-asset-catalog-cloud-job.md)). There is no hot reload, debugging or GUI.

The history in this repository was imported from an earlier private repository: pull request numbers in older merge-commit messages (for example "Merge pull request #37") refer to that private archive, not to this repository.

## What it will do

winCode is a Dart CLI and a Flutter GUI (winCode Studio) that take a Flutter project on Windows to a signed IPA, onto a real iPhone, and up to App Store Connect. The compile step runs in a Linux toolchain inside WSL2. The iPhone and Apple's servers are reached from the Windows side.

It will not ship an iOS Simulator. Instead there is a planned iOS-mode preview on Windows, plus running on your real iPhone.

## Relationship to xtool

winCode builds on [xtool](https://github.com/xtool-org/xtool) (MIT) instead of reimplementing it. xtool provides the Darwin Swift SDK setup, Apple Developer Services access (XKit) and signing/install for SwiftPM apps. winCode adds everything else: the Flutter project translator, Dart AOT `gen_snapshot` for iOS, the Windows setup and device link, asset catalog compilation, and App Store Connect upload. All of winCode's code lives in this repository. winCode uses xtool's official releases as an external tool and does not send changes upstream to xtool. An exact copy of xtool 1.22.2's source is also kept in [`third_party/xtool`](third_party/README.md) for reading and review ([ADR-0007](docs/adr/0007-vendor-xtool-source.md)); it is xtool's code under xtool's own MIT licence (`third_party/xtool/LICENSE.md`, Copyright (c) 2024 Kabir Oberai).

## Repository layout

| Path | Contents |
| --- | --- |
| `packages/wincode_cli` | Dart CLI |
| `packages/wincode_core` | Project translator, plist, IPA packaging |
| `packages/wincode_asc` | App Store Connect API client |
| `apps/wincode_studio` | Flutter Windows GUI |
| `toolchain` | WSL2 toolchain (Swift, xtool, LLVM, zsign) |
| `engine` | `gen_snapshot`-for-iOS build scripts |
| `docs` | ADRs and format specs |
| `samples` | Sample Flutter apps |
| `third_party` | Upstream source kept as an exact copy, with its own licence (xtool, ADR-0007) |
| `spikes` | Time-boxed experiments and their scripts (results are in `docs/spikes`) |
| `tools` | Repository scripts: the hygiene scan, WSL toolchain setup, `ipa-diff` |

## Contributing

Bug reports and ideas are welcome in the [issues](https://github.com/wincode-org/wincode/issues). Outside pull requests are not accepted ([CONTRIBUTING.md](CONTRIBUTING.md)). Governance is described in [GOVERNANCE.md](GOVERNANCE.md).

## Legal

- You download `Xcode.xip` from Apple yourself and accept Apple's licence yourself. winCode never ships, hosts or redistributes Apple SDK files, Xcode binaries, fonts or simulator runtimes.
- winCode is not affiliated with, endorsed by, or sponsored by Apple Inc. Apple, Xcode, iOS, iPhone, App Store and TestFlight are trademarks of Apple Inc.
- Flutter is a trademark of Google LLC. winCode is not affiliated with or endorsed by Google.
- Apple's terms restrict where its SDKs may be used. Whether your use of winCode complies with them is your responsibility.
- Apple can suspend or terminate developer accounts. Any Apple account you use with winCode is at your own risk.
- This is not legal advice.

## Licence

winCode is source available, not open source. You may read the source, and download and run unmodified copies of winCode to build, sign, test and publish your own apps, commercial ones included. Anything else, such as modifying, redistributing or selling winCode, needs written permission. The full terms are in [LICENSE](LICENSE).

Third-party code in this repository keeps its own licence: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Versions published earlier under the MIT License stay available under it ([ADR-0020](docs/adr/0020-source-available-licence.md)).
