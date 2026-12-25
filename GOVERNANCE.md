# Governance

## Current state

winCode has a single maintainer, [@AlphaaCode](https://github.com/AlphaaCode). The maintainer has final say on scope, releases and merges. Decisions of lasting consequence are recorded as ADRs in `docs/adr/` so the reasoning stays public.

## Outside contributions

winCode is source available, not open source ([LICENSE](LICENSE), [ADR-0020](docs/adr/0020-source-available-licence.md)). Outside pull requests are not accepted. Bug reports and ideas go to the [issues](https://github.com/wincode-org/wincode/issues), and the maintainer decides what is built.

## Co-maintainers

Co-maintainers join only when the maintainer invites them. They get write access and are added to `CODEOWNERS`. Maintainers may step down at any time, and inactive maintainers (about 6 months) can be moved to emeritus.

## Decisions

Day-to-day: with a single maintainer, the maintainer may merge their own PRs once CI is green. A PR from a co-maintainer needs one other maintainer's approval as well as green CI. Larger changes: open an ADR PR and allow at least a week for comment. Once there is more than one maintainer, decisions are by consensus, falling back to a simple majority of maintainers.

## Code of Conduct

Enforced per [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md).
