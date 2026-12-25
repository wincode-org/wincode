# 0020. winCode is source available, under its own licence

- Status: Accepted
- Date: 2026-12-25

## Context

winCode was published under the MIT License, which lets anyone modify, redistribute and sell it. The maintainer wants people to read the source and to use winCode for their own apps, and wants to keep every other right.

This is possible without asking anyone: every commit of winCode's own code is the maintainer's, and no outside pull request was ever merged.

## Decision

- **The winCode License replaces MIT** in [LICENSE](../../LICENSE). Anyone may view the source, and download and run unmodified copies to build, sign, test and publish their own apps, commercial ones included. Everything else needs written permission from the copyright holder.
- **winCode is called "source available",** not "open source".
- **Third-party code keeps its own licence and notices.** [THIRD_PARTY_NOTICES.md](../../THIRD_PARTY_NOTICES.md) lists it.
- **Outside pull requests are not accepted.** Bug reports and ideas go to the issues.

## Consequences

- Versions published earlier under MIT stay available under MIT. The change applies from the commit that makes it.
- Nothing in the repository conflicts with the new licence: the third-party code is under MIT, BSD-3-Clause and CC BY 4.0, which allow this and ask for their notices.
- GPL and AGPL tools (pymobiledevice3, xcross) stay separate programs that the user installs, as before (ADR-0002). Importing one would now conflict with winCode's licence itself.
- A binary release of winCode has to carry the notices of the third-party code in it: LZFSE's, and those of the Dart packages it is compiled with. `packages/wincode_cli/tool/build_exe.dart` writes them beside `wincode.exe`, from the list of files that the compiler read, with the licence of the Dart SDK. The SDK ships no notices for the libraries inside its own runtime, such as BoringSSL, so those are missing: to settle before the first binary release.
- With one copyright holder, the licence can change again. Code from anyone else would need a written agreement first.
- **Settled on 2026-12-25:** winCode writes files into the user's project, such as `wincode.yaml` and the workflow file, and the user sets values in them. The first text of the licence did not say that the user may edit them or keep them in a public repository. It now does: the user may edit them, and keep and publish them there.

## Alternatives considered

- **Stay with MIT:** simplest, but it allows what the maintainer does not want.
