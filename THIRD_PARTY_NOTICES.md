# Third-party notices

winCode's own licence ([LICENSE](LICENSE)) does not cover the code and text listed here. Each entry stays under its own licence.

| What | Where in this repository | Licence |
| --- | --- | --- |
| [xtool](https://github.com/xtool-org/xtool) 1.22.2, an exact copy | `third_party/xtool/` | MIT, Copyright (c) 2024 Kabir Oberai. Full text: [`third_party/xtool/LICENSE.md`](third_party/xtool/LICENSE.md) |
| [LZFSE](https://github.com/lzfse/lzfse), Apple's reference implementation, ported to Dart | `packages/wincode_core/lib/src/`: `lzfse.dart`, `lzfse_encode.dart`, `lzfse_fse.dart`, `lzvn.dart`, `lzvn_encode.dart` | BSD-3-Clause, Copyright (c) 2015-2016, Apple Inc. Full text: the head of each file |
| [Flutter](https://github.com/flutter/flutter) 3.47.5, the project files that `flutter create` writes | `samples/plugins_demo/`: `.gitignore`, `.metadata`, `analysis_options.yaml`, and the files under `ios/` except the icon, the launch colour and `PrivacyInfo.xcprivacy`. winCode changed some of them. `packages/wincode_core/test/fixtures/flutter_launch/`: `LaunchScreen.storyboard` and `Main.storyboard`, unchanged | BSD-3-Clause, Copyright 2014 The Flutter Authors. Full text: below |
| [Dart SDK](https://github.com/dart-lang/sdk), a few lines of `build/config/BUILDCONFIG.gn` and `build/config/compiler/BUILD.gn` | Quoted in the edits that `engine/build.sh` and `spikes/a-gen-snapshot/build.sh` make | BSD-3-Clause, Copyright (c) 2013 The Chromium Authors and Copyright 2012, the Dart project authors. Full text: as Flutter's below, with "Google LLC" in place of "Google Inc." |
| [Contributor Covenant](https://www.contributor-covenant.org) 2.1, adapted: the reporting contact is winCode's | `CODE_OF_CONDUCT.md` | [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) |

[third_party/README.md](third_party/README.md) records versions, commits and what was changed. It also covers code that winCode patches during a build but does not keep here.

Packages and tools that winCode downloads or runs, such as the Dart packages in each `pubspec.yaml`, zsign and xtool's release binary, are not in this repository. They come from their own projects, under their own licences.

`wincode.exe` has third-party code compiled into it. The script that builds it, `packages/wincode_cli/tool/build_exe.dart`, writes the notices of that code beside it, in `THIRD_PARTY_NOTICES.txt`.

## Flutter

```
Copyright 2014 The Flutter Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
```
