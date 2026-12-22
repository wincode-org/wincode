# winCode

winCode builds, signs and uploads Flutter iOS apps from Windows or Linux. This glossary holds the terms that more than one record uses; each ADR still defines its own.

## Asset catalogs

**App catalog**:
The asset catalog of the app's own runner: its app icon, launch image and launch colour.
_Avoid_: runner catalog

**Package catalog**:
An asset catalog that a package ships inside its resource bundle.
_Avoid_: third-party catalog, bundle catalog

**Single-size icon set**:
An app icon set whose only image is one 1,024-pixel image for every device.
_Avoid_: modern icon set, universal icon

**Per-size icon set**:
An app icon set with one image per size, scale and device family, such as the 19 entries of Flutter's template.
_Avoid_: legacy icon set, multi-size icon set (`assetutil`'s "MultiSized Image" is something else)

**Rendition**:
One stored variant of an asset in a compiled `Assets.car`: one name at one scale, idiom and appearance. `assetutil --info` prints one entry per rendition.
_Avoid_: variant

**Cloud job**:
The job of ADR-0016 that runs Apple's `actool` on a macOS runner in the user's own private repository.
_Avoid_: asset job, Mac job

**Catalog compiler**:
winCode's clean-room program that turns an in-scope asset catalog into the files `actool` makes from it: `Assets.car`, the loose icon PNGs and the partial `Info.plist`.
_Avoid_: car writer, winCode's own writer, actool replacement

**In scope**:
Said of a catalog whose every set, key and value the catalog compiler's current milestone supports. A catalog that is not in scope is never compiled in part.
_Avoid_: supported catalog

**Compare mode**:
A run of the cloud job that compiles the same inputs with `actool` and with the catalog compiler, and compares how Apple's readers see both files.
_Avoid_: oracle mode, dual run

**Observation run**:
A macOS run of the A side in which `actool` compiles generated catalogs that each differ from another in one thing, so that each fact of the format spec traces to one difference.
_Avoid_: capture, sample run

**Hint source**:
A third-party document that the A side may read only to decide what to observe. A fact enters the format spec only once an observation run confirms it, and the spec cites that run.
_Avoid_: reference, source of truth

**Format-watch run**:
A macOS run, started when a new Xcode build reaches the runner image, that checks the catalog compiler's files against that Xcode's readers and checks `actool`'s output against the format spec.
_Avoid_: canary, scheduled oracle

## Proof

**Proven**:
A build with that file group was processed as valid by App Store Connect and ran on an iPhone (the producer matrix's word).
_Avoid_: validated, accepted

**A side**:
Whoever observes the outputs of Apple's tools and writes the format spec in `docs/formats/`. The A side never writes the implementation.
_Avoid_: dirty side, research side

**B side**:
Whoever writes the implementation of an Apple format from the spec only.
_Avoid_: clean side
