# 0019. wincode ship: build, sign, check and upload one app in one command

- Status: Accepted for the pc lane (2026-12-26); Proposed for the mac lane ("Status")
- Date: 2026-12-25
- Amends: ADR-0013 (sections 9 and "Consequences"), ADR-0015 (sections 1 and 14) and ADR-0017 (section 3), which said that there is no `ship` for now
- Amended: 2026-12-25, after the first real run, build 24 ("The first real run"), and again when the first step took over the pc lane's quick checks ("What the first step checks in the pc lane"); 2026-12-26: more of them moved there, build 24 opens on an iPhone, build 25 passed its device test ("The second real build"), and `ship` says when the export compliance answer is missing ("Export compliance"), which build 26 showed for real

## Context

A build reaches App Store Connect through `wincode build`, `wincode sign` and `wincode upload`, and each works: the chain gave builds that Apple processed as valid, in both lanes. ADR-0013 waited for that before a `ship`. Typed by hand, the chain has two faults. A build number that is already used, or a certificate that Apple no longer lists, is found only after a build that takes many minutes, or paid macOS minutes. And `upload` takes the `signed.ipa` that is in the output folder, which is an older one when a step before it failed and its exit code was missed.

ADR-0015 (section 1) named what a `ship` would need: a plan before anything starts, one confirmation up front, a record so that a second run resumes after the failed step, events across the steps, and one mapping of exit codes.

## Decision

`wincode ship [--app <name>] [--lane mac|pc]` runs five steps and stops at the first that fails. Each step is the code of its own command; `ship` has no check of its own.

| Step | What runs |
| --- | --- |
| 1. checks | Everything that can fail without an IPA: the settings, what the pc lane refuses before it builds (below), the version and build number, `preflight`'s key, app record, build number and profile checks, `sign`'s distribution key, certificate (App Store Connect lists it) and entitlements, and the pinned zsign |
| 2. build | `wincode build` in the lane that `--lane`, then `lane:` in `wincode.yaml`, then `mac` names |
| 3. sign | `wincode sign`, which verifies every signature |
| 4. store | `wincode doctor --store` on the signed IPA, in the pc lane only |
| 5. upload | `wincode upload`: `preflight` again, strict, the signature checks, the plan, the confirmation, the upload and Apple's processing |

1. **Only the IPA of this run is uploaded.** `sign` reads what `build` just wrote and `upload` what `sign` just wrote, and no step runs after a failure. There is no `--ipa` and no `--run`.
2. **The confirmation stays where it is in `upload`:** after its plan, just before the first write, by typing the name of the app. The size and the hashes that it shows exist only then. In the `mac` lane `build` also keeps its own question before it starts a paid run. `--yes` answers both. Where `ship` cannot ask (no terminal, CI, `--json`, `--events`) and `--yes` was not given, it refuses with exit 64 (`confirmation-required`) before any request or build, not after one.
3. **No record to resume from.** A failure says which step failed and which command to run next, with the options that were given. The output folder already holds what a later step needs: after a failed signing that is `sign` and then `upload`; after a wait that ended, `build --run <id>`. A build is not made, or paid for, twice. `ship` never suggests uploading again when Apple may already have the file.
4. **The exit code is that of the step that failed,** with the meanings of ADR-0013. `--json` prints one object: `steps` holds the object of each step as its own command prints it, and a failure adds `stoppedAt`, `next` and `error`. With `--events`, each step's events come as they happen, and `ship` writes the one `result` line.
5. **`--dry-run` follows ADR-0013:** no request, no file, no zsign run, no build. It checks what this PC can check, prints the requests of the first checks, and says what every other step would do. It cannot say that the build number is free, or that the build works.
6. **The store rules run in the pc lane only.** They describe the bundle that winCode assembles (ADR-0011 rule 3, ADR-0017 section 4). An app that Xcode built is laid out differently, and Apple takes it: `doctor --store` fails build 16 of the test app, which came from the `mac` lane and which App Store Connect processed as valid, for its launch storyboard, its rpaths and the paths in its binaries. Run there, the rules would stop every such app. `build` has already checked the IPA of that lane when it downloaded it, and `upload` checks it again. PLAN's zero-rejection gate names `doctor --store` for every upload, so until the rules know Xcode's layout, the gate is not complete in the `mac` lane.
7. **`--all` is refused,** as by every command that writes. `--timeout` is not offered: the defaults of `build` (60 minutes) and `upload` (20 minutes) apply.

## What the first step checks in the pc lane

The first try of the first real run stopped in step 2, after step 1 and `--dry-run` had passed. It was started with `dart run`, which on Windows is Flutter's `dart.bat`, and that replaced `FLUTTER_ROOT` with its own SDK, a checkout with CRLF line ends. Step 1 compared only the release of the SDK. The build refused the line ends, as designed (ADR-0017), but later than it could have.

**Every refusal of the pc lane that is quick and only reads is now in one function,** `checkPcBuild` in `wincode_core`. The build starts with it, and step 1 of `ship` calls it, also with `--dry-run`. It takes about a second, plus the start of WSL2 when it is not running. Measured again on 2026-12-26 with the catalog check in it: the whole dry run of a new Flutter app took 1 to 2 seconds, 0.2 of them for compiling its catalog.

| Moved to the first step | Where it stopped a run before |
| --- | --- |
| The Flutter SDK has CRLF line ends | Start of the build |
| A Resources or Sources entry with no rule, no deployment target, no `wincode-assets.json` when it is needed | Start of the build |
| No `gen_snapshot` for the engine of the app's Flutter; WSL2 does not answer | Start of the build |
| A build folder that winCode does not own, in Windows or in WSL2 | Start of the build |
| A tracked file that differs from the commit, or is a link or a submodule | After the build folders were emptied |
| `wincode-assets.json` cannot be read | After the copy of the commit |
| No iOS SDK in WSL2, or one whose version files cannot be read; an `Info.plist`, privacy manifest or `AppFrameworkInfo.plist` that the app's files cannot be made from | After `swift build`, about two minutes into build 23 |
| `Main.storyboard` or another storyboard is not Flutter's untouched one, or `Info.plist` names a nib file (ADR-0011 rule 3) | Nowhere: the lane dropped it without a word |
| The app's own catalog is out of the compiler's scope and the store has no result of the asset job for it, or it has a mistake that `actool` stops at too | After the copy of the commit |
| The store has no result of the asset job for the packages' catalogs | After the copy of the commit |
| A package from git is checked out with CRLF line ends (ADR-0023) | Nowhere: the IPA had other bytes |

**How the catalogs are checked without writing or fetching.** The compiler runs on the app's catalog in memory. The key of a stored result needs the git tree of every catalog. Those of the app come from its own repository. For a package's, the first step looks in the stored results: each records the address, the commit, the path and the tree of every catalog that it was made from, and a commit and a path always name the same tree. When no stored result has a catalog, none can be for these inputs. The build still fetches and hashes everything itself. Probable mistakes in the catalog are printed with the stop, since the next step may be a paid run.

**What stays in the build, and why:**

| Check | Why it stays |
| --- | --- |
| Another build holds the build folders | It is true only at the moment when the lock is taken |
| A stored result of the asset job has the content that its manifest says, for the trees that are in the packages' repositories | It reads every file, and fetches the repositories |
| A package from git that the build's own `flutter pub get` fetches | It is not on this PC before |
| The published engine files have the recorded SHA-256 | They are fetched first, and are large |
| `pubspec.lock` resolves, and every plugin has a Swift package | `flutter pub get` and its packages are needed, which writes and uses the network |
| The Swift package pins, the recorded patches, the build hooks, and the catalogs that `swift build` asks for | Each is the result of a step of the build |
| No private text in the app's files, and `doctor --store` | They read the finished files |

## Consequences

- One command takes an app from its sources to App Store Connect, and what can be known early fails early.
- `checks` and `upload` ask App Store Connect some of the same questions twice. A build number can be taken while a build runs, so the second look is needed.
- `build`, `sign` and `upload` stay as they are, and are what `ship` sends people to after a failure.
- Tested with fakes, and run for real in the `pc` lane, for builds 24 to 26 (below). No real build has gone through `ship` in the `mac` lane.

## The first real run (build 24, 2026-12-25)

`wincode ship --lane pc --build-number 24`, run by the maintainer on the public sample `samples/plugins_demo` at commit `632be87`, with the test app record's identity, which is set only in a configuration outside the repository. A first try had stopped in step 2, before anything was built ("What the first step checks in the pc lane"). In this run all five steps passed. The whole run took about 8 minutes. Before it, only `ship --lane pc --dry-run` had run (the same day: exit 0, nothing sent or written).

| Step | Result |
| --- | --- |
| 1. checks | Passed. The highest build in App Store Connect was 23, so 24 was free |
| 2. build | 52 files, each with its producer; the unsigned IPA has 6,645,753 bytes |
| 3. sign | Every signature checked: 4 Mach-O files and 4 bundles |
| 4. store | Passed |
| 5. upload | The maintainer typed the name of the app. Sent: version 1.0.0 (24), 6,488,292 bytes, SHA-256 `4c39ac2261e69ec8f819ba0be8eedc2d130837efabc71d568cb1583bb72d4237` |
| Apple's answer | Valid, with one warning, code 90725, the iOS 26.5 SDK notice of the builds since 17 |

The app's own catalog and its two loose icon PNGs came from the catalog compiler, version 5 (ADR-0018). The catalog of the sample's local plugin came from the stored result of an earlier run of the cloud job (ADR-0016), so nothing ran on macOS for this build.

**What it does not show:**
- more of the app than that it opens. The maintainer confirmed on 2026-12-26 that it opens on an iPhone; the model and the iOS version were not given;
- the `mac` lane;
- a failure in the middle of a real run, and the command that `ship` then names;
- App Review.

## The second real build (build 25, 2026-12-26)

An app from `flutter create`, Flutter 3.47.5, unchanged except for its bundle ID and version, with winCode at `c4bc690`. Version 1.0.0 (25), 42 files, a signed IPA of 6,168,526 bytes, nothing from a Mac. App Store Connect processed it as valid, with one warning, code 90725.

- **The first run stopped in step 3.** `wslpath` in that version of WSL cannot take a relative path with dots, and `wincode.yaml` named the profile with one. The run that passed named the configuration with a full path in `--config`. Pull request #120 fixed it, and `wincode sign` then passed on the same PC with the default `wincode.yaml`.
- **The build did not appear in TestFlight at first.** `ship` had ended with "passed, all 5 steps", and the build waited for the export compliance answer. That led to the next section.
- **Device test,** by the maintainer, on an iPhone 15 with iOS 27.3.1: the app opens, shows Flutter's icon, its + button counts, and its launch screen is plain white in light and in dark mode.

## Export compliance

App Store Connect asks for each build which encryption it uses, unless its `Info.plist` has `ITSAppUsesNonExemptEncryption`. A new Flutter app does not have it. Its build is processed as valid and then waits, as "Missing Compliance", and nobody can install it.

- **After the upload,** `upload`, and so `ship`, reads the build's `internalBuildState`. Apple documents its value `MISSING_EXPORT_COMPLIANCE`. The build's own field `usesNonExemptEncryption` can be absent too, but Apple's documentation does not say what that means, so it is not used.
- **The exit code stays 0.** The upload is done, and only a person can do the rest. For the same reason a read that fails is a warning and not a failure.
- **Before the build,** step 1 warns in both lanes when the project's `Info.plist` has no answer. It is not a refusal: answering for each build is one of Apple's two ways.
- **winCode never answers,** never writes the key and never suggests an answer. It is a legal declaration of the person who ships the app ([Apple's page](https://developer.apple.com/documentation/security/complying-with-encryption-export-regulations)).

Tested with fakes, and seen for real with build 26 (2026-12-26): a new Flutter app on a clean PC, with the default `wincode.yaml` and a relative path to the profile, processed as valid. `ship` reported the missing answer before the build and after the upload.

## Status

**Accepted for the `pc` lane** (2026-12-26): `ship` took builds 24 to 26 from their sources to App Store Connect, all valid, and build 25 passed its device test.

**Proposed for the `mac` lane,** the default one: `ship` has never run there for real.

## Alternatives considered

- **One confirmation up front (ADR-0015).** It would be given before the version, the size and the hashes are known, for the one step that cannot be taken back.
- **A record to resume from (ADR-0015).** The files in the output folder and the next command do the same with nothing to keep in step.
- **The store rules in both lanes.** See point 6.
- **`--dry-run` that builds and signs, and only leaves out the upload.** It would find more, but `--dry-run` starts nothing in every other command. `build`, `sign` and `upload --dry-run` do that today.
