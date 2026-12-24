# formats

Specifications of Apple file formats (for example `Assets.car`), written from observed outputs only. Implementations are written from these specs, never from Apple software. See CONTRIBUTING.md.

Status: the Mach-O conformance check, the entitlements read-back and the signature read-back are implemented in `packages/wincode_core`, and so are a writer and a reader of `Assets.car` for the catalogs that the spec covers (the catalog compiler, ADR-0018).

| File | Format | State |
| --- | --- | --- |
| [assets-car.md](assets-car.md) | `Assets.car`: the spec the catalog compiler is written from (ADR-0018) | Draft 9: the public sample, three observation runs (R5, R6 and R9), two compare-mode runs (R7 and R8) and the decisions after them. With both per-size icon lists, and what the lzfse encoder has to give |
| [assets-car-app-icon.md](assets-car-app-icon.md) | `Assets.car`, app icon | A-side observations from run 39513689791 |
| [assets-car-recipe.md](assets-car-recipe.md) | `Assets.car`, the `actool` invocations Xcode makes (app catalog, package bundle) | A-side observations from runs 44903169894 and 47323376814 |
| [macho-conformance.md](macho-conformance.md) | Mach-O load commands and chained fixups, SDK text stubs (`.tbd`) | Design of the conformance check, from public LLVM references |
| [code-signature-entitlements.md](code-signature-entitlements.md) | The entitlements blob of a Mach-O code signature | Read by `wincode preflight`, from Apple's open-source headers |
| [code-signature-verification.md](code-signature-verification.md) | Code directories, page and special-slot hashes, DER entitlements, the CMS signature, `CodeResources` | Checked by `wincode sign`, from Apple's open-source headers, the RFCs and zsign's source |
