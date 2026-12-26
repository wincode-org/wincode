<img src="docs/assets/banner.png" width="100%" alt="winCode: build, sign and ship Flutter iOS apps from Windows">

[![CI](https://github.com/wincode-org/wincode/actions/workflows/dart.yml/badge.svg?branch=main)](https://github.com/wincode-org/wincode/actions/workflows/dart.yml)
[![Status: pre-alpha](https://img.shields.io/badge/status-pre--alpha-orange)](docs/STATUS.md)
[![Licence: source available](https://img.shields.io/badge/licence-source%20available-blue)](LICENSE)

<img src="docs/assets/ship-terminal.gif" width="100%" alt="Terminal recording of wincode ship in the PC lane. Its five steps run in order: checks, build, sign, store and upload. The name of the app is typed to confirm the upload, and App Store Connect processes version 1.0.0 (build 24) as valid.">

*A real run, build 24 of the public sample. Redrawn, shortened and sped up; the real one took about 8 minutes.*

> [!NOTE]
> winCode is pre-alpha. Its first release, [0.1.0](docs/releases/0.1.0.md), is source code and documentation only: there is no installer and no ready-made `wincode.exe`, and setup builds it on your PC. Bug reports and ideas are welcome in the [issues](https://github.com/wincode-org/wincode/issues).

> [!WARNING]
> The PC lane runs Apple's iOS SDK on Windows. Apple's agreement allows that SDK only on Apple computers, so your developer account may be at risk. Until the legal review is done, use the PC lane only with a test app. See [Legal](#legal).

winCode is a command-line tool, `wincode`, that takes a Flutter project on Windows to a signed IPA and up to App Store Connect. It has two ways to build:

- **The Mac lane, the default:** a macOS runner in your own GitHub repository builds the app with Xcode, and winCode signs and uploads it from Windows.
- **The PC lane, `--lane pc`:** winCode builds the app on your PC, in WSL2. You have to ask for it.

## Set up

This is for the PC lane, on Windows 11. You need first:

- **A paid Apple Developer Program membership,** with a test app in App Store Connect.
- **35 GB of free disk space** on the drive of your user folder, with room for `Xcode.xip`, and 30 to 45 minutes.
- **`Xcode.xip`,** Xcode 26.6, which you download from [Apple](https://developer.apple.com/download/all/) yourself. Apple's file is called for example `Xcode_26.6_Universal.xip`.
- **[Git for Windows](https://git-scm.com/downloads/win).** WSL2 too, but if it is missing, setup tells you how to add it.
- **Three keys and a profile** from your Apple account: [how to get them](docs/SETUP.md#keys).
- **Your app** in a git repository, with everything committed, made with Flutter 3.47.5. [A new app](docs/SETUP.md#a-new-flutter-app) from `flutter create` works too.

**Open PowerShell first.** Open a terminal, type `powershell` and press Enter. Go on only when the line starts with `PS`: the blocks don't work in Command Prompt. Don't start it as administrator.

Replace everything in `< >`, the signs included.

**1. Install.** Setup shows its plan and asks once before it starts.

```powershell
git clone https://github.com/wincode-org/wincode.git
cd wincode
powershell -ExecutionPolicy Bypass -File tools\setup.ps1 -Xip "<C:\path\to\Xcode_26.6_Universal.xip>"
```

**2. Connect your app.** First put `AuthKey_<KEY ID>.p8`, `issuer-id` and `dist.key` into `%USERPROFILE%\.wincode\keys\<my-team>`, and the profile into `%USERPROFILE%\.wincode\profiles`.

```powershell
$env:FLUTTER_ROOT = "$env:USERPROFILE\.wincode\flutter\3.47.5"
$env:WINCODE_WSL_DISTRO = "wincode"
$env:Path = "$env:USERPROFILE\.wincode\bin;$env:Path"
cd "<C:\path\to\your_app>"
wincode init --yes --credentials "<my-team>" --profile-dir "$env:USERPROFILE\.wincode\profiles"
wincode doctor --sign
```

**3. Ship.** This checks everything it can and sends nothing. When it passes, run it again without `--dry-run`: that builds, signs, asks for the name of the app, and uploads.

```powershell
wincode ship --lane pc --dry-run
```

**After the upload,** a new Flutter app waits in App Store Connect until you answer its export compliance question. Only then can you install it from TestFlight: [After the upload](docs/SETUP.md#after-the-upload).

A new window needs `powershell` and the three `$env:` lines again. [docs/SETUP.md](docs/SETUP.md) has the details.

## What works today

| What | Where it stands |
| --- | --- |
| Build on the PC<br>`build --lane pc` | Seven builds, of the public sample, a real app with eleven native plugins and new apps from `flutter create`, were processed as valid by App Store Connect and ran on an iPhone (builds 19 to 23, 25 and 26, on a test app record) |
| Build on a Mac runner<br>`build` | Build, sign and upload ran end to end with a test app, processed as valid (build 16) |
| Sign<br>`sign` | Signs with your own Apple Distribution key and checks every signature |
| Check and upload<br>`preflight`, `upload` | Read-only checks first. The upload starts after you type the name of the app |
| All of it in one command<br>`ship` | The first real run was build 24, in the PC lane, processed as valid on 2026-12-25. Build 25, a new app from `flutter create`, was processed as valid too and tested on an iPhone 15 with iOS 27.3.1 on 2026-12-26. Build 26, another new app, came the same day from a laptop that had never been used for winCode: valid, and it opens on that iPhone model and iOS version. In the Mac lane, `ship` is tested with fakes only |
| App icon, images and colours | winCode compiles an app's own simple asset catalog on the PC: PNG images, sRGB colours and an app icon ([ADR-0018](docs/adr/0018-clean-room-catalog-compiler.md)). Uploaded builds have carried icons and a launch colour so far, no other images |

[docs/STATUS.md](docs/STATUS.md) goes through every command, and [docs/producer-matrix.md](docs/producer-matrix.md) says who makes each file of a finished IPA.

## What does not work yet

- **App Review is untested.** No build made on the PC has been through App Review or external TestFlight.
- **Some asset catalogs still need a Mac.** Catalogs that packages ship, dark variants and vector images are compiled by a short job on a GitHub macOS runner ([ADR-0016](docs/adr/0016-asset-catalog-cloud-job.md)). The result is kept, so the job runs again only when an input changes. One plugin image in build 24 came from such a result.
- **CocoaPods-only plugins** do not build in the PC lane. It needs plugins that support Swift Package Manager.
- **Apps with an extension or a watch app** cannot be signed.
- **No command puts an app on your iPhone directly,** and there is no hot reload or debugging. Builds reach the phone through TestFlight.
- **`wincode status` and winCode Studio,** the planned Windows app, are not built yet.

winCode will not ship an iOS Simulator. A preview in iOS style on Windows is planned instead.

## What you need

**For the PC lane,** see [Set up](#set-up).

**For the Mac lane,** you need the same Apple account, keys and profile, and WSL2 with the signing tool, but no `Xcode.xip`. Your app is in a GitHub repository, with the workflow that `wincode init --workflow` writes and an access token. GitHub charges macOS minutes for private repositories.

[packages/wincode_cli](packages/wincode_cli/README.md) says how to build `wincode.exe` alone, and documents every command and setting.

## How it works

`wincode ship` runs five steps and stops at the first one that fails ([ADR-0019](docs/adr/0019-wincode-ship.md)):

1. **Checks:** everything that can fail without an IPA, such as the keys, the certificate, the profile, the build number and, in the PC lane, the Flutter SDK and the project.
2. **Build:** in the Mac lane, Xcode builds the app on the runner. In the PC lane, Flutter's own tools and winCode's `gen_snapshot` compile the Dart code, Swift compiles the app's runner and plugins in WSL2, and winCode puts the IPA together and records who made each file.
3. **Sign:** [zsign](https://github.com/xtool-org/zsign) signs the IPA, and winCode checks every signature.
4. **Store rules:** in the PC lane, winCode checks the signed IPA against its rules for a store build.
5. **Upload:** you type the name of the app, winCode uploads the IPA, and waits for Apple's result.

winCode builds on [xtool](https://github.com/xtool-org/xtool) instead of reimplementing it. It runs xtool's official release as a separate tool, which sets up the iOS SDK in WSL2, and sends no changes upstream ([ADR-0006](docs/adr/0006-keep-code-in-wincode.md)). An exact copy of xtool 1.22.2's source is kept in [`third_party/xtool`](third_party/README.md) for reading and review ([ADR-0007](docs/adr/0007-vendor-xtool-source.md)). It is xtool's code, under xtool's own MIT licence (`third_party/xtool/LICENSE.md`, Copyright (c) 2024 Kabir Oberai).

## Repository layout

| Path | Contents |
| --- | --- |
| `packages/wincode_cli` | The `wincode` command |
| `packages/wincode_core` | The library behind it: reading the project, building, checking and packaging the IPA |
| `packages/wincode_asc` | App Store Connect API client |
| `apps/wincode_studio` | Placeholder for winCode Studio, the Windows app |
| `toolchain` | Placeholder for a ready-made WSL2 toolchain. Today `tools/setup-wsl-toolchain.sh` sets it up |
| `engine` | Scripts that build `gen_snapshot` for iOS on Linux |
| `docs` | The plan, the status, the design decisions (`adr`), the format specs, the spike results and the release notes (`releases`) |
| `samples` | The public sample app |
| `spikes` | Time-boxed experiments and their scripts (results are in `docs/spikes`) |
| `third_party` | Upstream source kept as an exact copy, with its own licence (xtool, ADR-0007) |
| `tools` | Repository scripts: toolchain setup, the asset catalog job, IPA comparison, the hygiene scan |

## Contributing

Bug reports and ideas are welcome in the [issues](https://github.com/wincode-org/wincode/issues). Outside pull requests are not accepted ([CONTRIBUTING.md](CONTRIBUTING.md)). Governance is described in [GOVERNANCE.md](GOVERNANCE.md).

## Legal

- **The PC lane and Apple's SDK agreement.** The PC lane runs the iOS SDK from your own Xcode download in WSL2, on a computer that is not Apple's. The published Xcode and Apple SDKs Agreement allows that software only on Apple-branded computers ([the plan, "Licence and account risk"](docs/PLAN.md#licence-and-account-risk)). A legal review is not done yet. Until it is, builds from the PC lane should go to a test app record only ([ADR-0017](docs/adr/0017-ipa-from-scratch.md)). In the Mac lane, the SDK runs only on a Mac.
- Whether your use of winCode complies with Apple's terms is your responsibility.
- Apple can suspend or terminate developer accounts. Any Apple account you use with winCode is at your own risk.
- You download `Xcode.xip` from Apple yourself and accept Apple's licence yourself. winCode never ships, hosts or redistributes Apple SDK files, Xcode binaries, fonts or simulator runtimes.
- winCode is not affiliated with, endorsed by, or sponsored by Apple Inc. Apple, Xcode, iOS, iPhone, App Store and TestFlight are trademarks of Apple Inc.
- Flutter is a trademark of Google LLC. winCode is not affiliated with or endorsed by Google.
- This is not legal advice.

## Licence

winCode is source available, not open source. You may read the source, and download and run unmodified copies of winCode to build, sign, test and publish your own apps, commercial ones included. Anything else, such as modifying, redistributing or selling winCode, needs written permission. The full terms are in [LICENSE](LICENSE).

Third-party code in this repository keeps its own licence: see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). Versions published earlier under the MIT License stay available under it ([ADR-0020](docs/adr/0020-source-available-licence.md)).
