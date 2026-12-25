# plugins_demo

winCode's sample app with plugins, for the pure lane (ADR-0017, section 5). It is public and names no client, brand or
account: its identity in `wincode.yaml` is a placeholder (`com.example.pluginsdemo`, team `0000000000`), and a build for
a real app record sets those values in a private copy only.

It is Flutter's `flutter create` app on Flutter 3.47.5 (Swift Package Manager, no CocoaPods), changed where the proof
needs it:

| Part | What it exercises |
| --- | --- |
| `path_provider` | A package with a native build hook (`objective_c`, ADR-0010): the documents folder on screen |
| `shared_preferences` | A plugin class, and a resource bundle with a privacy manifest: a number that survives a relaunch |
| `url_launcher` | A link that opens in the browser, and the way back |
| `package_info_plus` | The version and build number that the device sees |
| `packages/demo_assets` | A local plugin whose Swift package has a small asset catalog (one image, light and dark), so that a resource bundle's catalog (the asset job's `bundle` kind) is in a build from scratch |
| `ios/Runner/Assets.xcassets` | A generated full-colour 1,024 pixel icon (`AppIcon`) and a launch colour (`LaunchBackground`, named by `UILaunchScreen`); no launch storyboard |
| `ios/Runner/PrivacyInfo.xcprivacy` | The app's own privacy manifest: no tracking, no collected data |
| `pluginsdemo://` | A custom URL scheme (`CFBundleURLTypes`, `FlutterDeepLinkingEnabled`): the app shows the address it was opened with |

The three images are generated, with no art or text: `dart run tool/make_assets.dart` writes them again.

## Building it

- **The pure lane:** `wincode build --lane pc` here (or `lane: pc`, as `wincode.yaml` says), with an LF checkout of
  Flutter 3.47.5 in `FLUTTER_ROOT`. winCode compiles the app's own catalog (ADR-0018). The plugin's catalog, which has a
  dark variant, is compiled by the asset job (ADR-0016) from `wincode-assets.json`; until the job's result for its hash is
  in the PC's store, the build stops there and names the hash. Running the job is a macOS run, which needs the
  maintainer's word `RUN` (stop S1). `wincode-assets.json` lists the app's catalog too, as the job made both until
  2026-12-25, so a change of the icon still changes the hash.
- **Xcode's build,** the standing reference: the `plugins_demo` job of `.github/workflows/oracle-reference-builds.yml`, a
  macOS run with its own `RUN` (stop S2).

The paths in `wincode-assets.json` are from the root of this repository. A copy of the sample elsewhere (the private test
repository of the proof) keeps the same path, `samples/plugins_demo`, so that the catalogs' hash is the same.
