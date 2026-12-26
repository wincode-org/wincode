# 0022. The pc lane makes the launch screen of Flutter's template

- Status: Accepted (2026-12-26, after the device test of build 25)
- Date: 2026-12-25

## Context

An app straight from `flutter create` could not be built in the pc lane. Its launch screen is a storyboard, `LaunchScreen.storyboard`, and that lane ships none ([ADR-0011](0011-store-bundle-rules.md), rule 3). The build ran to its end and then failed the store rule for `UILaunchScreen`. The dry run said nothing.

ADR-0011 already designed the answer: check the storyboard, and turn a simple one into `UILaunchScreen`, with a literal background colour as "a colour set that the builder adds to the compiled catalog". It was never built. [ADR-0018](0018-clean-room-catalog-compiler.md) now has what it needs: a compiler for the app's catalog with sRGB colour sets in scope.

Two facts about the template, both looked up:

- **Its text is always the same.** Flutter last changed it in August 2017 (flutter/flutter #11505), and `flutter create` puts nothing of the app in it.
- **It shows plain white.** It has one centred `LaunchImage` on a literal white, and the template's three pictures are one clear pixel each. A literal white stays white in dark mode.

## Decision

**Only the untouched template is translated,** which is less than ADR-0011 allows. The pc lane makes the launch screen when all of this holds:

- the app's `Info.plist` has no `UILaunchScreen`. If it has one, that one ships as it is, and the storyboard is not read;
- the storyboard that `UILaunchStoryboardName` names is in the app's Resources phase, and its SHA-256, with LF line ends, is the template's;
- every pixel of the `LaunchImage` pictures is clear;
- the catalog compiler makes the app's catalog.

**What it makes, in the IPA only:** `UILaunchScreen` with one key, `UIColorName`, and in `Assets.car` the colour set that it names, white with no dark variant. The colour set is written into the build's own copy of the commit. The app's files are never changed. The build's report says that it did this.

- **Not an empty `UILaunchScreen`:** its background is the system's, which is black in dark mode.
- **Not `UIImageName`:** a clear picture shows nothing.

**Everything else stops,** in step 1 of `wincode ship`, in its dry run, and before `wincode build --lane pc` makes anything. The message has the lines to add to `Info.plist`. So does a catalog that is out of scope and comes from the asset job, which works from the commit and so has no such white.

## Consequences

- A new app builds in the pc lane without a change to its iOS files.
- **Tested on a device** (2026-12-26). Build 25, an app from `flutter create` that was changed only in its bundle ID and version, was processed as valid. On an iPhone 15 with iOS 27.3.1 its launch screen is plain white in light and in dark mode ([producer matrix](../producer-matrix.md), "Build 25"). An iPad and other iOS versions were not tested.
- An app with its own launch picture, such as one from `flutter_native_splash`, has to describe it in `Info.plist` once. When Flutter changes its template, new apps stop with the same message until the new hash is added.
- If the app adds `UILaunchScreen` and keeps `UILaunchStoryboardName`, an Xcode build has both. Which one iOS then uses is not looked into.
- `Main.storyboard` has the same rule since 2026-12-26: only Flutter's untouched one passes (ADR-0011, "The storyboard check").

## Alternatives considered

- **ADR-0011's whole translation:** any launch storyboard with at most one centred image. How iOS places and scales the picture of `UIImageName` is not documented well enough to promise the same look, and nothing has measured it. It can come later, with a device test.
- **Parse the storyboard instead of hashing it.** Xcode rewrites the file when somebody opens and saves it, and a parser would accept that. It would need a rule for every attribute. The hash is one line, and its only failure is a stop with instructions.
- **Write `UILaunchScreen` into the user's project,** from `wincode init` for example. It changes files that belong to the user, and their Xcode build too.
