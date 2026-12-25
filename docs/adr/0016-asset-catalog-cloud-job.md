# 0016. A cloud job compiles asset catalogs with `actool` (D1)

- Status: Proposed
- Date: 2026-11-21

Design, built and used once. Three runs have been made for it: step 0, the capture of Xcode's own `actool` invocations (2026-11-21, 3 min 4 s; section 5), the proof run, which replayed the recipe next to Xcode's own build (2026-12-04, 3 min 56 s; section 12), and the first compile on real inputs, which ran the job itself (2026-12-04; section 13). The observations are in `docs/formats/assets-car-recipe.md`. The job and the assembler side are built and merged (pull requests 48 and 49). Build 18, assembled from the job's files, passed rung 3 (section 14). Every macOS run of this design needs the maintainer's word RUN.

## Context

In the measured app (`docs/producer-matrix.md`) seven files are still made by a tool that runs only on a Mac: five compiled asset catalogs (`Assets.car`: the app's own, and one in each of four package resource bundles) and the two loose icon PNGs next to the app's catalog (rows 7 to 9). The matrix said that `actool --compress-pngs` writes those PNGs as CgBI. The capture and the proof run, on the template app's flat placeholder icon, gave plain PNGs (sections 5 and 12); the first compile on real inputs then showed that `actool` does write CgBI ones for a full-colour icon, equal to Xcode's (section 13, decision 4). Every build so far copied all seven files from an Xcode-built copy of the same app.

That works for an app that has such a copy and whose catalogs did not change. A new app has no copy, and an app whose icon or whose package version changes has an out-of-date one. Nothing else in the IPA needs the Mac any more: build 17 has no storyboard, so `ibtool` is not needed either (row 10).

winCode's own compiler for asset catalogs is the clean-room track. It was separate and later when this was written, and has its own record since: ADR-0018, which also lists the open format descriptions and writers that exist. The maintainer decided on 2026-11-19 that a cloud job on a macOS runner is the first producer of these files. This record is its design.

## Decision

- One generic workflow, started by hand (`workflow_dispatch`), in the user's own private repository. It runs `actool` and Apple's `assetutil`, and nothing else of Xcode: no Flutter, no build of the app, no `ibtool`.
- The inputs are named in a file and hashed. The hash is the cache key. A hash that has been made before costs no macOS minute.
- The flags are Xcode's own, from a capture of Xcode's invocations (done: section 5). They are not written from memory.
- The recipe was proven before the job is built: a run replayed it next to Xcode's own build of the same catalogs and compared the bytes (section 12: equal for the app catalog and the probe; for a richer catalog the entries are equal and the bytes are not).
- The output is the files and a `manifest.json`. The assembler takes the manifest as the producer of rows 7 to 9 (the catalogs and the loose PNGs) and checks every file against it. The loose PNGs are the ones `actool` writes, in whatever form it writes them, tested at rung 3 with build 18 (section 14).
- The output is checked in three rungs: `assetutil` against the reference, the Simulator, TestFlight with a device (section 8).
- Nothing in the job needs a secret, a signature or an Apple account.

## 1. What it makes

| Kind | Count in the measured app | Output |
| --- | ---: | --- |
| App catalog (app icon, launch colour and image) | 1 | `Assets.car`; `partial-Info.plist`, which holds the `CFBundleIcons` keys. The loose icon PNGs (`AppIcon60x60@2x.png` and `AppIcon76x76@2x~ipad.png` in the capture), as `actool` writes them: CgBI for the measured app's full-colour icon, plain palette PNGs for the template's flat placeholder, equal to Xcode's in both cases. Delivered as `actool` writes them (decision 4, section 10), and tested at rung 3 with build 18 (section 14) |
| Package catalog (vector, PDF and PNG image sets) | 4 | one `Assets.car` each, for the package's resource bundle |

The files are Apple tools' output, so the job never publishes them: it runs only in a private repository (section 2).

## 2. Where it runs

- **The file:** `wincode-assets.yml`, beside the build workflow of the same repository, with its own contract line (`# wincode-assets-contract: 1`). Its actions are pinned to full commit SHAs, as the build workflow's are, and each SHA is checked against its release tag when the file is written.
- **When:** `workflow_dispatch` only, so no pull request and no push starts it. `permissions: contents: read`.
- **Private only:** the first job stops with a message when `github.event.repository.private` is not true, before any macOS job exists. The existing oracle workflows run in a public repository and upload nothing; this one has nothing to do there. There is no override in the first version.
- **Three jobs:**

| Job | Runner | Does |
| --- | --- | --- |
| `plan` | `ubuntu-24.04` | Reads the input file, fetches the inputs, checks them, computes the hash, looks in the cache. Uploads the checked inputs as a one-day artifact. |
| `compile` | `macos-26`, `timeout-minutes` set | Runs only when the cache missed. Makes the files, checks them, writes the manifest, saves the cache. |
| `deliver` | `ubuntu-24.04` | Restores the cache entry and uploads it as the artifact `wincode-assets-<first 12 hex of the hash>` (one day), with a `.sha256` file, as the build workflow does. |

The inputs go through `plan` so that the Mac does no `git` work and so that the hash is fixed before a macOS minute is spent.

## 3. Inputs: `wincode-assets.json`

Written by hand in the first version. A generic example:

```json
{
  "format": 1,
  "xcode": { "version": "26.6", "build": "17F113" },
  "platform": "iphoneos",
  "minimum_deployment_target": "15.0",
  "target_devices": ["iphone", "ipad"],
  "development_region": "en",
  "catalogs": [
    { "name": "app", "kind": "app", "app_icon": "AppIcon",
      "source": { "repo": "ios/Runner/Assets.xcassets" },
      "install": "Assets.car" },
    { "name": "package-one", "kind": "bundle",
      "source": { "git": "https://example.com/owner/package.git",
                  "commit": "<40 hex characters>",
                  "path": "Sources/Target/Media.xcassets" },
      "install": "<bundle folder>.bundle/Assets.car" }
  ]
}
```

- **Sources:** `repo` is a folder of the checked-out ref. `git` is a URL, a full commit and a folder. A branch name or a tag is refused: only a full commit names its inputs. `plan` fetches that commit, checks that it got it, and takes the folder. A source that cannot be fetched stops the run on the Linux runner, before any macOS minute.
- **Settings:** the values Xcode gets from the app's build settings: the minimum deployment target, the device families, the development region and the app icon name. Most are in the Xcode-built copy's `Info.plist` (`MinimumOSVersion`, `UIDeviceFamily`, `CFBundleDevelopmentRegion`, `CFBundleIconName`) and are read from there. The bundle identifier is not a setting of the job: the invocation that makes the files does not pass it (section 5).
- **A catalog may override `minimum_deployment_target`.** In the capture the value was 15.0 for the app and for both probes; whether a package that declares another value gets its own or the app's is not shown. The reference's header (`PlatformVersion`) of that package's catalog tells, and rung 1 checks it.
- **A build setting that the `Info.plist` does not hold** (an accent colour name, say) is not in the capture: its apps are Flutter's template. It is read from the reference's `assetutil` entries and checked by rung 1, not guessed.
- **`install`:** the path inside `Runner.app` that the file goes to.
- **Not supported in the first version:** catalogs that sit inside a pub package, and a catalog that is the output of another tool.

## 4. The hash and the cache

**The hash** `inputs_sha256` is the SHA-256 of a canonical text, one line each: the contract version; the Xcode version and build; the SHA-256 of the recipe (section 5); the settings in a fixed order; and, for each catalog in file order, its name, kind, app icon, `install` and the git tree ID of its folder.

Git tree IDs are used instead of file hashes on purpose. A checkout on Windows may change line endings, and then a hash of the files would differ from the runner's. A tree ID is the content as git stores it, so the PC and the runner get the same value from the same commit. The function is written once, with golden values in a test, and runs on the PC and in `plan`.

**On Windows the PC runs it in WSL2** (decided on 2026-12-11). Git for Windows refuses to unpack a tree that holds a name NTFS cannot store (`core.protectNTFS`, on by default there), even when only one folder of the tree is archived. The pinned Stripe commit has a test file whose name holds `:`, so `git archive` of any of its catalog folders fails on Windows (git 2.55) and works on Linux. Turning the guard off makes it work, but it is git's protection against crafted file names, and the sources are other people's repositories. So the command that makes the hash on the PC runs the plan in WSL2, as `sign` runs zsign there (ADR-0013); on Linux it runs it directly.

**Two places hold a result:**

- **The PC's store** `%USERPROFILE%\.wincode\resources\<inputs_sha256>\` is the durable copy. It is filled by downloading the artifact and checking every file against the manifest. A hash found there means no run at all.
- **The Actions cache**, key `wincode-assets-<hash>`, is the guard for a run started by hand: `plan` looks the key up without downloading it (`lookup-only`); on a hit `compile` is skipped. GitHub removes an entry that has not been used for 7 days and keeps a limited size per repository (re-check both when this is built), and an entry made on one branch is visible only to that branch and the default branch. So a hit can be missed, which costs a run and nothing else. That is why the PC's store, not the cache, is the record.

**No cache per catalog.** The job takes about as long for one catalog as for five; its time is the start of the Mac. A per-catalog key would save seconds and add a second kind of hit.

## 5. The flags

The recipe, `recipe.json`, holds for each kind (`app`, `bundle`) the argument list of the `actool` invocation that makes the files, with the input folder, the output folder and the settings as placeholders. It lives with the workflow. Its SHA-256 is in the hash.

**Where the flags come from: step 0, done.** On 2026-11-21 the oracle workflow, extended by pull request 43, saved the `actool` command lines that Xcode itself passed while building Flutter's template app and two small probes: a Flutter plugin's Swift package built into an app, and a plain Swift package. The observation is `docs/formats/assets-car-recipe.md` (run 44903169894; macOS 26.7.2, Xcode 26.6 build 17F113, `actool` 26.6). The recipe is written from that note and from nothing else.

**What the capture showed, against this ADR's first guess** (which merged every `actool` flag the earlier record named into one invocation):

| The guess | What Xcode does |
| --- | --- |
| One invocation with `--compress-pngs`, `--development-region`, `--enable-on-demand-resources`, `--bundle-identifier`, `--export-dependency-info`, the three `--generate-*` flags, and a first pass with `--print-asset-tag-combinations` | Four tasks. `--print-asset-tag-combinations` is its own pass, once per build, for the app's catalog only. `GenerateAssetSymbols` carries `--bundle-identifier` and the `--generate-*` flags and writes only symbol files. `CompileAssetCatalogVariant thinned` makes the files and carries neither. `builtin-linkAssetCatalog` copies its results into the `.app` and is not `actool` |
| `--enable-on-demand-resources` is a flag | It takes a value: `YES` for the app's catalog, `NO` for a package's |
| Two kinds of recipe if the bundle's differs | Two kinds, and they differ in two places: `--app-icon AppIcon` (app only) and that value |
| Xcode passes no `--errors` | Right, in every invocation of the capture |
| `--compress-pngs` makes the loose icon PNGs CgBI | Not for the template's flat placeholder icon, in the `build` action and in the `archive`: the flag was passed and the two PNGs are plain PNG files in both. For a full-colour icon it does: the first compile on real inputs gave CgBI PNGs equal to Xcode's (section 13) |

**The recipe of each kind is the `CompileAssetCatalogVariant thinned` line,** flag for flag, in Xcode's order, as the note gives it. The app's line, with `<…>` for the placeholders:

```
actool <catalog> --compile <out> --output-format human-readable-text --notices --warnings
  --export-dependency-info <dependencies> --output-partial-info-plist <partial-info-plist>
  --app-icon <app icon> --compress-pngs --enable-on-demand-resources YES --development-region <region>
  --target-device iphone --target-device ipad --minimum-deployment-target <minimum> --platform iphoneos
```

The package's line has no `--app-icon` and has `NO`.

**Rules for the recipe:**

- The recipe is the file-making invocation only. The symbol pass is not run, because its results are not delivered, and neither is the tag-combination pass. Section 12 tested it: the tag-combination pass changes no byte, and the symbol pass writes none of the delivered files, so the recipe stays this one line.
- `--export-dependency-info` and `--output-partial-info-plist` are passed, with their files in a scratch folder, because they are part of Xcode's line. The partial plist is delivered for the app (section 7).
- `--compress-pngs` is passed, as Xcode passes it. It is needed: without it the loose PNGs differ from Xcode's (862 and 1,226 bytes against 987 and 1,362); `Assets.car` does not change. With it the template's placeholder icon gives plain PNGs, and a full-colour icon CgBI ones (section 13).
- The recipe is valid for one Xcode build. The job stops at its first step, after one billed minute, when `xcodebuild -version` or `actool --version` differs from the input file.
- If a difference from Xcode's own output is found, the recipe is wrong, and the first rung finds it.

## 6. The `compile` job

1. Select the pinned Xcode, assert its version and build, save `versions.txt` (as the oracle workflow does).
2. Download the checked inputs.
3. For each catalog, run `actool` with the recipe. The command line, the output and the exit status are saved. A non-zero exit fails the job; warnings are listed in the manifest.
4. On the first run only (`determinism: true`), compile each catalog twice and compare the bytes and the `assetutil` dumps without `Timestamp`. This is reported, not enforced. It answers whether the same inputs give the same bytes, which decides whether "equal bytes" can ever be used as a test.
5. Run `assetutil --info` on every `Assets.car`. When a `reference/` folder exists in the repository (the Xcode-built copy's five catalogs, taken from its IPA), run it on those too and compare (section 8, rung 1). The reference holds the owner's art, so it belongs only in the owner's private repository, never in a shared or test one.
6. Write the manifest, save the cache, upload.

## 7. The output and the manifest

```
resources/<inputs_sha256>/
  manifest.json
  app/Assets.car
  app/AppIcon60x60@2x.png            (as actool writes it)
  app/AppIcon76x76@2x~ipad.png       (as actool writes it)
  app/partial-Info.plist
  package-one/Assets.car
  ...
  checks/   versions.txt, actool-<name>.txt, assetutil-<name>.json, rung1.txt
```

The app's two loose icon PNGs are in the output as `actool` writes them (decision 4, section 10): for the measured app's full-colour icon, CgBI PNGs with the reference's SHA-256; for the template's flat placeholder, plain PNGs equal to Xcode's `build` and `archive` output. Rung 3 tested the assembled IPA with build 18 (section 14).

`manifest.json` holds: the format; `inputs_sha256`; the Xcode, `actool`, `assetutil` and SDK versions; for each catalog its name, kind, source (the commit and folder, or the repo path) and tree ID; for each delivered file its path, size, SHA-256, `install` path and producer-matrix row; the `actool` command line with placeholders; the warnings; and the result of the checks. It holds no bundle ID and no path of the user's.

**The assembler** (the code that fills an IPA's folder):

- reads `manifest.json`; refuses it when `inputs_sha256` differs from its own computation over the current inputs, or when a file's SHA-256 differs from the manifest. Output made for other inputs is never used;
- puts each file at `Runner.app/<install>`, without changing a byte;
- compares `partial-Info.plist`'s icon keys with the `Info.plist` that it merges, and reports a difference. Taking those keys from it is a later step;
- with no manifest, keeps today's behaviour: copy from the Xcode-built copy.

Rows 7 to 9 of the matrix then read "made by the cloud job", with "Proven" only after rung 3. Rung 3 passed with build 18 (section 14), and they read so.

## 8. How the output is checked

| Rung | What | Where | Passes when |
| --- | --- | --- | --- |
| 1. `assetutil` | `assetutil --info` of each catalog against the reference's | In the job, so both dumps come from the same `assetutil` | Every entry equal (all fields except `Timestamp`, which the recipe note shows is not in the file's bytes); the header's version fields are listed, not hidden. Whether the `Assets.car` bytes are equal is reported, and is not the criterion |
| 2. Simulator | The catalogs loaded in the Simulator | See below | See below |
| 3. TestFlight and a device | Build 18, assembled with the job's files (section 14) | The maintainer's iPhone | `tools/ipa-diff` against build 17 shows only the catalog differences, `tools/ipa-declarations` still 4 of 4, sign, preflight and the upload dry run pass, STOP for UPLOAD, then valid in App Store Connect, and on the device the app icon, the launch colour, and the screens that show a package's images (the payment sheet opens) look as before |

If the reference was made with another Xcode build than the pinned one, rung 1's header differs and the entries may too. The Xcode build of the reference is in its `Info.plist` (`DTXcodeBuild`). When the runner image has that Xcode, pin it. When it does not, a difference in the entries is a finding to report, not to hide.

**Rung 2 is not recommended for this job.** The files are made by Apple's own tool, and the Simulator reads them with the same framework as `assetutil`. All it can find is a wrong flag, such as a deployment target, and rung 1's header fields and entries show that too. The rung is worth its cost for winCode's own writer (the separate track), where nothing guarantees that the file loads. If the maintainer wants it here anyway, it is one more step in `compile`: boot a Simulator, load every rendition by name in a generic test app, compare the decoded pixels with the reference. Not measured: a few minutes more, and a test app to write.

## 9. What a run costs

Minutes only, as in ADR-0015: winCode shows no prices. The macOS multiplier that some plans apply to the included minutes is not in these numbers. The measured facts: the oracle workflows' runs took 1.5 to 2.6 minutes of wall time, and the first real `wincode build` job (a made-up app) took about 2 minutes and was billed 3 macOS minutes, because each job is rounded up. A real app's unsigned IPA took about 7. Step 0, the capture run, took 3 min 4 s (the job 3 min 0 s) and was billed 4 macOS minutes: the organisation's usage report for the month went from 3 to 7.

| Run | macOS minutes billed | Linux minutes billed | Status |
| --- | ---: | ---: | --- |
| Step 0, the capture (the oracle workflow, extended) | 4 (the run took 3 min 4 s) | 0 | Measured, run 44903169894. The estimate was 3 to 4 |
| The proof run (section 12) | 4 (the run took 3 min 56 s) | 0 | Measured, run 47323376814. The estimate was 5 to 7: the archive and the replays took less than that |
| `compile`, the first time on real inputs (with the determinism check and the reference compare) | about 2 to 3 | 2 | Estimate: no Flutter, no pods, no build of the app |
| `compile`, later, hash changed | about 2 | 2 | Estimate |
| Hash already in the PC's store | 0 | 0 | No run |
| Hash in the Actions cache, run started by hand | 0 | 2 | `plan` and `deliver` only |
| Wrong Xcode build (the job stops at its first step) | 1 | 1 | Measured pattern: "after a billed minute" (ADR-0015) |

The estimates are replaced by the first runs' measured times. After that, a run happens only when an input changes: the app icon or launch art, a package version whose catalogs changed, the Xcode build. A release with code changes only costs none.

## 10. What the maintainer types

- **`RUN`**, exactly, for each macOS run. Step 0 (the capture) and the proof run (section 12) are done. One more comes before the job is useful: the first `compile` on real inputs. After that, one `RUN` each time the hash changes. A run that stops at its first step because the Xcode build differs also needs it.
- The maintainer starts the run, from their own terminal or the Actions page, with their own token. A coding agent never holds the token and never dispatches.
- **`UPLOAD`**, exactly, for the build made with the job's files, as for every upload.

Decisions of the maintainer, 2026-12-04. 1 to 3 as recommended:

1. **Which repository runs what.** The proof run in the private test repository, with generated, generic catalogs only (section 12); the first `compile` on real inputs in the owner's private repository, because the reference and the real art are the owner's and never go into a shared or test repository. The four packages' catalogs (public sources, pinned by commit) can go to either.
2. **The archive in the proof run.** Included. It answered, in the same run, that the `archive` action makes the same files as `build` and that its PNGs are plain too.
3. **Rung 2.** Skipped for this job (section 8).

4. **The loose icon PNGs.** Decided on 2026-12-04 and changed on 2026-12-11: the job delivers `actool`'s own PNGs, whatever form `actool` writes. The first compile on real inputs (section 13) showed that `actool` writes CgBI PNGs for the measured app's full-colour icon, with the reference's SHA-256; the plain PNGs of the capture and the proof run came from the template's flat placeholder icon. The decision of 2026-12-04 (deliver plain PNGs, and copy the reference's CgBI ones if rung 3 rejects them) rested on that placeholder. Rung 3 (TestFlight and the maintainer's iPhone) tested the assembled IPA with build 18, and it passed (section 14).
5. **The rich catalog's bytes.** Decided on 2026-12-04: no extra run. The first `compile` on real inputs has the determinism option (section 6, step 4), which settles whether the replay is deterministic.

## 11. Risks and what is not known

- The runs covered Xcode's `build` and `archive` actions for a template app; they give the same files. The export was not run. `actool` writes the loose icon PNGs as CgBI for a full-colour icon and as plain PNGs for the template's flat placeholder (sections 12 and 13). Pull request 46 drew its correction of the matrix from the placeholder; the matrix now says both. Which property of an icon decides the form is not known: two icons were seen.
- The catalogs of the runs were Flutter's template, a one-image probe and a generated rich one (an SVG and a PDF image set, three scales, a dark colour). The rich one's bytes differ from Xcode's while its entries are equal (section 12). An accent colour, a real package's catalog and a package that declares another deployment target than the app are not covered; rung 1 on real inputs covers them.
- The reference may have been made with another Xcode build. Rung 1 then reports differences that are not the recipe's.
- On one runner image, the same app catalog gave byte-identical files in three apps, in the archive, and in two replays; the same probe catalog gave byte-identical files in two Xcode builds and two replays. Other runner images and Xcode builds are not tried. For the rich catalog (vector, PDF, SVG and colour renditions) the replay's bytes differ from Xcode's, and nothing says yet whether `actool` is deterministic for it. If it is not, a stored result is still a valid result of one run, but "equal bytes" cannot be a test for such catalogs; rung 1's entries are.
- The runner image changes Xcode from time to time. The job stops by design, and the recipe is captured again for the new build.
- `assetutil`'s output format is Apple's and may change between versions; rung 1 compares two dumps made by the same version.
- A catalog in a pub package is not covered, and not every app will have one in a git package.
- Whether `partial-Info.plist` should feed the merged `Info.plist` is left open.

## 12. The first run: proving the recipe

The first run is not the job. It is the oracle workflow (`oracle-reference-builds.yml`), extended once more, in the private test repository, with catalogs that the run generates itself. It replays the recipe next to Xcode's own build of the same catalogs and compares the bytes. The job (sections 2 to 7) is built after it, from a recipe that has passed.

**Result.** Run 47323376814 (2026-12-04, run 7 of the workflow in the private test repository, 3 min 56 s, billed 4 macOS minutes; macOS 26.7.2, Xcode 26.6 (17F113), `actool` 26.6). The hashes and the details are in `docs/formats/assets-car-recipe.md`, "The proof run". The sections below say what was designed; this table says what came out.

| Question | Answer |
| --- | --- |
| Does `actool` alone, with the recipe's line, give Xcode's bytes? | **Yes for the app catalog:** `Assets.car`, both loose PNGs and the partial `Info.plist` equal Xcode's, in the `build` action and in the archive. **Yes for the probe catalog:** equal to probe A and probe B. **No for the rich catalog:** the bytes differ (both 28,824), while the header and all 16 `assetutil` entries are equal apart from `Timestamp` |
| Is the replay deterministic? | Yes for the app and the probe catalogs, each run twice. Not tested for the rich one |
| Does the `archive` differ from `build`? | No: the same invocation, the same files |
| Does `LinkAssetCatalog` change the files? | No: Xcode's `thinned` folder equals the `.app`'s files |
| Does the tag-combination pass matter? | No: the same bytes with it run first |
| Do the symbol pass and its flags matter? | No: with the flags added `actool` wrote no file into the output folder |
| Does `--compress-pngs` matter? | For the loose PNGs, yes: without it they are 862 and 1,226 bytes, not Xcode's 987 and 1,362. Not for `Assets.car` |
| Does `--enable-on-demand-resources` matter? | Not for this catalog |
| Are the loose PNGs CgBI? | No, in the replay, in the `build` action or in the archive: plain PNG files. The reference's are CgBI, so a later step makes them. **Corrected by section 13:** that holds for the template's flat placeholder icon; for a full-colour icon `actool` itself writes CgBI PNGs |

By the pass rule below, the recipe passes: the app and the probe are byte-equal, and the rich catalog's entries are equal.

**What follows.**

- The recipe of section 5 stands as written. Nothing in it changes.
- For catalogs with vector, PDF, SVG or colour renditions, "equal bytes" is not yet a test; rung 1's criterion (entries equal) is. Whether the byte difference is `actool` not being deterministic for those renditions, or something in Xcode's invocation that the command line does not show, is not known: the run kept the replay's file but not Xcode's, and made each once. The first `compile` on real inputs has the determinism option (section 6, step 4), which compiles each catalog twice: two equal replays would say that the replay is deterministic and that the difference with Xcode's lies in the environment; two different ones would say that `actool` is not deterministic. Recommended: no extra run for this.
- The loose PNGs: the job can write them. Whether a store IPA with plain PNGs where Xcode's export puts CgBI ones is accepted was rung 3's question. Section 13 removed it: for a full-colour icon `actool` writes CgBI PNGs equal to Xcode's, so the job delivers `actool`'s own PNGs (decision 4).

**Why not the job first.** The job has no Xcode build to compare with. The capture left three questions that only a comparison answers: does `actool`, started alone with Xcode's line, give Xcode's bytes; does the `archive` action differ from `build`; and where do the loose icon PNGs become CgBI.

**New files** (one pull request, no macOS minute): `tools/asset-recipe/recipe.json`, the recipe of section 5 for the two kinds, `tools/asset-recipe/compile.py`, which fills the placeholders, runs `actool` and saves the command line, the output and the exit status; `rich_catalog.py`, which writes the generated rich catalog; and `proof.py`, which replays, compares and reports. Each has a self-test that uses stand-ins for Apple's tools. The job's step 3 will run `compile.py`, so the proof run tests the code that the job uses.

**Inputs** (none comes from an owner):

- the app kind: the catalog that `flutter create` writes, which is also Xcode's input for it in the same run, so nothing is fetched;
- the bundle kind: the capture's probe catalog (the same generator, so its SHA-256, `e25626d6…`, can be reproduced), and a second one, "rich", that has what real packages have and the probe lacks: an SVG and a PDF image set that preserve vectors, an image set at 1x, 2x and 3x, and a colour set with a dark variant. The rich catalog is a second target of the plain probe package, so a failure in it leaves the first one's result.

**Steps**, in the existing macOS job, after step 0's:

1. **Archive:** `flutter build ipa --no-codesign` of the template app. It runs `xcodebuild archive` and stops before the export (Flutter 3.47.7 skips the IPA with that flag). Save its `actool` lines; hash `Assets.car` and the two PNGs inside `Runner.xcarchive`; test the PNGs for the `CgBI` chunk.
2. **Xcode's own files, saved for comparison:** the `Runner.app` files of the earlier `build` action, and the files in Xcode's `assetcatalog_output/thinned` folder, so that "`LinkAssetCatalog` copies them unchanged" is checked and not assumed.
3. **Replay:** run `compile.py` on each catalog into a scratch folder.
4. **Compare**, by SHA-256:

   | Replay of | Compared with, from the same run |
   | --- | --- |
   | The app catalog | `Assets.car`, both PNGs and `partial-Info.plist` of the `build` action (the thinned folder and `Runner.app`); `Assets.car` and both PNGs of the archive |
   | The probe catalog | `Assets.car` of probe A and of probe B |
   | The rich catalog | `Assets.car` of its bundle, built by `xcodebuild` |

5. **Four ablations** on the app catalog, each compared with Xcode's files and with the plain replay: with the tag-combination pass run first; without `--compress-pngs`; with the symbol pass's flags added; and with the package kind's value of `--enable-on-demand-resources` (`NO`). **A determinism check:** the app recipe and the bundle recipe, each run twice.
6. **`assetutil --info`** of every replayed `Assets.car`; where the bytes differ, the replay's and Xcode's dumps without `Timestamp`, diffed.
7. **`replay-report.txt`:** one line per comparison (equal or not, sizes, SHA-256), the ablations, and the `CgBI` test. Uploaded with the rest of `xcode-dumps`.

**It reports, it does not fail on a difference.** A run that finds one is a result, not a loss. It fails only when a step cannot run at all, as the capture's last step does.

**What it settles.** Whether the recipe reproduces Xcode's files, and if not, how it differs. Whether replay is deterministic. Whether the tag-combination pass, `--compress-pngs`, the symbol pass's flags or the on-demand-resources value change any byte. Whether the archive's files equal the build's. Whether the loose PNGs are CgBI in the archive. If they are not, the conversion happens in the export or later, and the job never makes them: they stay copied from the Xcode-built copy. A converter from a plain PNG to the CgBI variant would be a separate clean-room task, and not necessary for the store to accept the app. (They were plain for the template's icon. Section 13 then showed that `actool` makes CgBI ones for a full-colour icon, so nothing is copied and no converter is needed: decision 4.)

**What it does not settle.** Real packages' catalogs, a catalog with an accent colour, an app or a package that declares another deployment target, another Xcode build, the export step itself, and the job's own plumbing (plan, cache, deliver, manifest, assembler).

**Pass.** Every `Assets.car` comparison equal in bytes; or, where the bytes differ, every `assetutil` entry equal (all fields except `Timestamp`) and the differences listed, which makes rung 1's criterion the standard for the job. Any other result is reported and the recipe is corrected before the job is built.

**Cost:** measured, 4 macOS minutes billed for a run of 3 min 56 s (section 9). The job's `timeout-minutes` stayed 30, and each new step had its own limit.

**How it was started:** prepared as step 0 was: a pull request for the workflow and the four scripts (pull request 47), and a branch of the private test repository with a copy of them under the file name that repository registers. The maintainer started it, after `RUN`, from the Actions page. Next: the job and the assembler are built in their own pull requests (no minutes), and the first `compile` on real inputs follows, with the owner's reference and its own `RUN`.

## 13. The first compile on real inputs

Run on 2026-12-04; the results are in items 7 and 8. It runs the job (sections 2 to 7), as `packages/wincode_cli/templates/wincode-assets.yml` (pull request 48), in the owner's private repository, on a throwaway branch made at the commit that the reference was built from. The owner's names are in the maintainer's private notes; the outline is generic.

1. **The branch.** From the reference commit: the workflow file with `WINCODE_COMMIT` set to the winCode commit that holds the plan tool and the recipe, `wincode-assets.json` (the app's catalog as a `repo` source, each package's catalog as a `git` source at a full commit), and `reference/<catalog name>/Assets.car` (the Xcode-built copy's catalogs; they are the owner's art and stay in the owner's repository). The maintainer pushes the branch. A repository dispatches only a workflow whose file is on its default branch, so the workflow file takes the name of a dispatchable workflow that the repository already has; on the branch, the branch's copy runs, and the default branch is not changed.
2. **`RUN`**, from the maintainer, as for every macOS run.
3. **The start**, by the maintainer: on the Actions page, that workflow, that branch, `determinism` ticked; or `gh workflow run <file> --ref <branch> -f determinism=true`, which checks the inputs against the branch's file. A coding agent does not start it.
4. **The reading**, by the agent, the same day (the artifact is kept for 1 day): the manifest, the `assetutil` dump of each catalog, rung 1 against the reference, the determinism result, and what differs.
5. **The cost**: about 2 to 3 macOS minutes and 3 to 5 Linux minutes, in the owner's account. 0 macOS minutes when the Actions cache holds the hash. About 1 when the runner's Xcode is not the one named.
6. **What it settles**: whether the recipe reproduces the reference's entries for the real catalogs (vector, PDF, packed, an app icon of real size), and whether `actool` is deterministic for them (decision 5). **What it does not**: that an IPA assembled from these files is accepted and shows the icon, which was rung 3, with build 18 (section 14).
7. **The result for the loose icon PNGs** (run on 2026-12-04): the measured app's icon set has one full-colour image (1,024 x 1,024 pixels, RGB, idiom `universal`). `actool` wrote both loose PNGs with the `CgBI` chunk first, with the same SHA-256 as the reference's. So `actool` makes the CgBI form, and the plain PNGs of sections 5 and 12 came from the template's flat placeholder icon (decision 4). The recipe note records it.
8. **The result for the catalogs** (same run): all three jobs passed; the compile took 28 seconds and one macOS minute was billed. Xcode 26.6 (17F113) and `actool` 24765, as the recipe names them. Rung 1 passed for all five catalogs: `assetutil` shows the same header and every entry (5, 28, 579, 198 and 23 entries) as the reference's. By bytes: the app's catalog, the 3-D Secure catalog and both icon PNGs equal the reference's; the other three catalogs have the reference's size and differ in 16 bytes each (section 14). The determinism option compiled each catalog twice: the app, 3-D Secure and payments UI catalogs gave equal bytes, and the payment sheet and UI core catalogs did not (the second compile was not kept). That is decision 5's answer, and no extra run was made.

## 14. Build 18: rung 3

Build 18 is build 17 with the seven files of this job (the four package catalogs, the app's catalog and its two loose icon PNGs) in place of the copies of the Xcode-built app. It was assembled and uploaded on 2026-12-11, and the maintainer reported the device test on 2026-12-13.

- **The files** are run 47348021237 (section 13). `inputs_sha256` was recomputed over the current inputs with the plan step's code, in WSL2 (Git for Windows cannot unpack the Stripe commit: section 4), and equals the manifest's (`39dd07e0…`). `assembleAssetResources` accepted the output, placed the seven files (each replaced the file of build 17), and found no difference between the icon keys of the job's partial `Info.plist` and the app's.
- **The IPA** is build 17's unsigned IPA with `CFBundleVersion` 18 and those files. `tools/ipa-diff` against build 17: only the build number and the three catalogs below differ; framework layout, load commands and entitlements have no differences; 870 resources are identical. Against the Xcode-built copy: the differences of build 17, plus the same three catalogs. `tools/ipa-declarations` on the signed build: 4 of 4. `wincode sign`, `sign --verify-only`, `preflight` and `upload --dry-run` passed.
- **App Store Connect:** uploaded on the maintainer's `UPLOAD` to the test app record, internal group only; processed as valid after about 4 minutes; no error; one warning, code 90725, the iOS 27 SDK notice that build 17 also got.
- **The device:** the maintainer, on one iPhone, from TestFlight: the home-screen icon, two cold launches, the payment sheet in light mode and in dark mode, Google sign-in and Apple sign-in all passed. Nothing was paid. The iOS version was not recorded.

**Three catalogs differ from Xcode's.** The catalogs of the Stripe payment sheet (968,120 bytes), payments UI (340,968 bytes) and UI core (44,792 bytes) have the size of Xcode's file and differ in 16 bytes each. They are the three catalogs with dark-appearance variants (31, 4 and 1 `Contents.json` files with appearances); the app's catalog and the 3-D Secure catalog have none, and are byte-equal to Xcode's. In all three, the 16 bytes are the same values in another order, at the same places: the names `Any` and `Dark` of the two appearances (two runs of 5 bytes) are swapped, and so are six single bytes around them. `assetutil` shows no difference, and rung 1 passes. The maintainer accepted the difference, and the device test passed with it.

**Why equal bytes is not the test for these.** Section 8 makes rung 1's entries the criterion and reports the bytes. The determinism option (section 13, item 8) compiled each catalog twice: the payment sheet's and the UI core's catalogs gave different bytes the second time, so `actool` is not byte-stable for them. The payments UI catalog gave equal bytes twice and still differs from Xcode's, so run-to-run variation is not the whole of the difference; why Xcode's order differs from the job's is not known. A new compile of the same inputs may give another order for some of them, and each result is checked by rung 1.

**What build 18 settles.** The job's files make an IPA that App Store Connect processes and that runs on an iPhone: the app icon (CgBI PNGs made by `actool`), the launch, and the payment sheet with the package catalogs, in light and dark mode. Rows 7 to 9 of the matrix read "made by the cloud job" (`docs/producer-matrix.md`, "Build 18"). **What it does not:** other iOS versions and devices (one iPhone, version not recorded); the images that only other screens of the payment SDK show; another app's catalogs, an accent colour, a package that declares another deployment target, another Xcode build or runner image; App Review.

## Consequences

- An app whose catalogs change no longer needs a full build on a Mac, and an app with no Xcode-built copy can get its catalogs at all. The Mac does one thing, in a job of a few minutes, and only when an input changes.
- Rows 7 to 9 of the matrix read "made by the cloud job" since rung 3 passed (build 18, section 14); row 9 (the loose PNGs) has `actool`'s own PNGs as the delivered form (section 10, decision 4). The storyboard needs nothing (row 10).
- A new file contract (`wincode-assets.json`, `recipe.json`, `manifest.json`) and a private repository per user have to be kept. Each new Xcode build needs a new capture.
- Not decided here: the `wincode` commands that compute the hash (on Windows, in WSL2: section 4), check the store, dispatch and download. They are a later part, as `build` was.
- **Since ADR-0018,** an app gets its own catalog and the loose icon PNGs from winCode's catalog compiler when the catalog is in scope. Builds 21 and 22 carried such files (2026-12-24 and 2026-12-25). An app icon set with an image for each size needs `catalog_compiler: true` for that. The job still makes every package catalog and every app catalog out of scope, and it is the oracle of compare mode.
- Revisit when winCode's own `Assets.car` writer covers vector and packed renditions: the job then stays only as the oracle that the writer is checked against.

## Alternatives considered

- **Copy from an Xcode-built copy (today).** Needs a copy per app and per change of the catalogs, and a Mac build to make it.
- **A full `flutter build ipa` on the runner for every build (the cloud Mac lane).** About 7 minutes of macOS for a real app on every build, to get five files that rarely change.
- **`xcodebuild` on a generated project, so that Xcode chooses the flags.** The flags are Xcode's by construction, but the generated project's settings must match the app's, and a package's resource bundle is not made the way a project's target is. Kept as the fallback if direct `actool` cannot reproduce the reference's entries.
- **Reading `actool` itself to learn its flags.** Not allowed: Apple's tools are never looked inside (CONTRIBUTING.md, PLAN). Command lines and outputs only.
- **winCode's own `Assets.car` writer now.** It is the separate clean-room track and does not cover vector and packed renditions yet.
- **Only the Actions cache, no store on the PC.** The cache forgets after 7 days without use, so the job would run again for inputs that did not change.
- **A per-catalog hash.** Saves seconds, not minutes (section 4).
