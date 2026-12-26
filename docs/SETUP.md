# Set up the PC lane

The README has the three blocks to copy ([Set up](../README.md#set-up)). This page has the details: what setup does, how to get the keys from Apple, and what a new Flutter app needs. The decisions behind it are in [ADR-0021](adr/0021-one-setup-script.md).

Do this only with a test app until the legal review is done: [Legal](../README.md#legal).

## Before you start

| What | Where it comes from |
| --- | --- |
| A paid Apple Developer Program membership | [developer.apple.com/programs](https://developer.apple.com/programs/). A free Apple account cannot upload a build |
| `Xcode.xip`, Xcode 26.6 | [developer.apple.com/download/all](https://developer.apple.com/download/all/), in your browser, with your own Apple account. winCode never downloads it and never asks for your account. 26.6 is the version winCode is tested with |
| Git for Windows | [git-scm.com](https://git-scm.com/downloads/win) |
| WSL2 | If it is missing, setup prints the one command that adds it, for a PowerShell started as an administrator, and stops |
| Free disk space | 31 GB on the drive of your user folder, 5 GB of it to spare, and 3 GB for `Xcode.xip`. Setup looks before it starts |

It is tested on Windows 11 only, on an x64 PC.

## What setup does

`tools\setup.ps1` shows its plan, asks once, and then runs these steps. It calls the scripts of this repository, which can also be run one by one.

| Step | What it runs | Disk | Time |
| --- | --- | --- | --- |
| 1. Flutter 3.47.5 with LF line ends | `git clone` of Flutter's release, and its first start | 1 GB | 6 min |
| 2. A WSL2 distribution with Ubuntu 24.04 | `wsl --install` | 1.4 GB | 1 min |
| 3. Swift 6.4, xtool and the iOS SDK | [`tools/setup-wsl-toolchain.sh`](../tools/setup-wsl-toolchain.sh), which ends with a test build of a small iOS app | 16 GB | 23 min |
| 4. `gen_snapshot`, which turns Dart code into iOS machine code | [`engine/sync.sh` and `engine/build.sh`](../engine/README.md) | 7 GB | 10 min |
| 5. The pinned zsign | [`build-zsign.sh`](../spikes/c-store-acceptance/build-zsign.sh), which builds it where `wincode doctor --sign` looks | 0.1 GB | 4 min |
| 6. `wincode.exe` | `packages/wincode_cli/tool/build_exe.dart` | 0.01 GB | 2 min |
| All | | 26 GB | 46 min |

Measured on 2026-12-25 on a 12-core PC with 16 GB of memory. Step 3 was measured in two parts. Swift, a download of 1 GB, and the test build took 12 minutes. Unpacking `Xcode.xip` 26.6 (3 GB) into the iOS SDK took 11 minutes and 11.5 GB, of which the SDK keeps 8 GB. The rest is free again inside the distribution, but its disk file does not shrink.

- **Everything goes into `%USERPROFILE%\.wincode`,** the disk of the WSL2 distribution too. `-Root <folder>` names another folder, and then the first and the third line of the block "Connect your app" change with it. Setup prints them as you need them.
- **The WSL2 distribution is winCode's own** and is called `wincode`. Your other distributions, and which one is the default, stay as they are. `-Distro <name>` gives it another name. Don't name one that you use: setup writes its `/etc/wsl.conf`.
- **Run it again** after a failure, or after `git pull`: finished steps are skipped, and `wincode.exe` is built again when the commit has changed. `-Xip` is needed only until the iOS SDK is there.
- **It changes no environment variable.** The three `$env:` lines are for one PowerShell window. `wincode doctor --sign` records the distribution, and after that `WINCODE_WSL_DISTRO` is no longer needed. To keep the others, add `FLUTTER_ROOT` and the `Path` entry in Windows under "Edit environment variables for your account".
- **If a step fails,** setup names it, says what to do next, and stops.

## Keys

Three files go into one folder, `%USERPROFILE%\.wincode\keys\<my-team>`. You choose its name: lower-case letters, digits and hyphens. Keep it out of every git repository and out of OneDrive, which winCode refuses.

| File | What it is |
| --- | --- |
| `AuthKey_<KEY ID>.p8` | The App Store Connect API key, with the name Apple gave it |
| `issuer-id` | A text file with one line, the Issuer ID. It has no ending such as `.txt` |
| `dist.key` | The private key of your Apple Distribution certificate, as an unencrypted PEM file |

**The API key.** In App Store Connect, open "Users and Access", then "Integrations", and make a team key. Apple lets you download the `.p8` once. The Issuer ID is on the same page.

**The certificate.** An Apple Distribution certificate belongs to your whole team, so use the one you have if you have its private key. For a new one, these commands make the key and the request for Apple:

```powershell
$keys = "$env:USERPROFILE\.wincode\keys\<my-team>"
mkdir $keys
wsl -d wincode --cd $keys --exec openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out dist.key
wsl -d wincode --cd $keys --exec openssl req -new -key dist.key -subj "/CN=winCode" -out dist.csr
```

Then upload `dist.csr` under [Certificates](https://developer.apple.com/account/resources/certificates/list), as an "Apple Distribution" certificate. winCode reads the certificate from the profile, so you don't have to keep the `.cer` file. Keep a safe copy of `dist.key`: without it the certificate is of no use.

**The profile.** Under [Profiles](https://developer.apple.com/account/resources/profiles/list), make an "App Store Connect" distribution profile for your app's bundle ID with that certificate, and put the `.mobileprovision` file into `%USERPROFILE%\.wincode\profiles`. The bundle ID must be registered first, and the app needs a record in App Store Connect.

## Connect your app

- **Your app must be in a git repository, with every change committed.** The PC lane builds a commit, not the folder.
- **`wincode init --yes`** writes `wincode.yaml` from the Xcode project and the profile. Without `--yes` it asks about each value.
- **`flutter_version`** is the Flutter release your app is made with. `init` takes it from the Flutter SDK that it finds. Setup prepares 3.47.5 only; for another release, see [engine](../engine/README.md).
- **`wincode doctor --sign`** checks the keys and zsign, and records zsign's checksum. `wincode ship` signs only after that.

[packages/wincode_cli](../packages/wincode_cli/README.md) describes every command and setting.

## A new Flutter app

An app straight from `flutter create` builds in the PC lane. It needs two things first:

- **Your own bundle ID.** No one can register the template's `com.example.…` with Apple, so no profile can be made for it.
- **A git repository with a commit.** `flutter create` makes none. The dry run says so, with the commands to run.

**The launch screen** of Flutter's template is a storyboard, which the PC lane cannot ship. It makes an equal white one, in the IPA only, and your files stay as they are. If you change the storyboard or its pictures, the dry run stops and shows the lines to add to `ios/Runner/Info.plist` ([Launch screen](../packages/wincode_cli/README.md#build)). It also stops if you change `Main.storyboard`, which the PC lane replaces with code.

Tested on 2026-12-26 with Flutter 3.47.5: `wincode ship` built, signed and uploaded such an app, unchanged except for its bundle ID and version, and App Store Connect processed it as valid (build 25). On an iPhone 15 with iOS 27.3.1 it opens, its + button counts, and its launch screen is plain white in light and in dark mode.

## After the upload

When `wincode ship` ends, the build is in App Store Connect. These steps bring it to your iPhone.

1. **Open the TestFlight tab** of your app in [App Store Connect](https://appstoreconnect.apple.com). The build is listed there.
2. **Answer the export compliance question.** If the build says "Missing Compliance", it is not in TestFlight yet: click Manage beside it and answer ([Apple's steps](https://developer.apple.com/help/app-store-connect/test-a-beta-version/provide-export-compliance-information-for-beta-builds)). A new Flutter app waits here, because its `Info.plist` does not answer. `wincode ship` says so before the build and after the upload.
3. **Add yourself to an internal testing group.** In the TestFlight tab, make a group under "Internal Testing" and add yourself and the build to it ([Apple's steps](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers)). A tester must be a user of your App Store Connect team who has access to the app.
4. **Install the app.** Get Apple's TestFlight app from the App Store on your iPhone, sign in with that tester's Apple account, and install the build from there.

**The answer is yours.** It is a legal declaration about the encryption that your app uses. winCode never gives it, never writes it into your project, and does not say which answer is right. Read Apple's page [Complying with Encryption Export Regulations](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations), which also covers the libraries that an app links. One fact for it: Flutter's engine contains its own TLS library, BoringSSL.

You can answer in two ways: for each build, as in step 2, or once, with the key `ITSAppUsesNonExemptEncryption` and your answer in `ios/Runner/Info.plist`, which you then commit.
