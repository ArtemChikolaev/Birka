# Birka

`AGENTS.md` points here. Write code, docs, comments and commits in English.
Before adding code or dependencies, look for reusable packages, types and
helpers in the repository and its dependencies. Check the relevant
[decisions](docs/adr/).

## Start with the affected area

- For user-facing features, check each host's mockups and draw missing or
  changed flows first. For any UI, strings, tokens, assets or routing work,
  follow the relevant sections of the [interface rules](docs/ui.md).
- For limits, quick-add spending, transfers, backup restores or repeated
  CSV imports, use [verify-birka](.agents/skills/verify-birka/SKILL.md)
  before changing behavior. Follow the affected journey cards.
- Keep fixtures synthetic. Real statements, exports and screenshots with
  data stay in ignored `private/`. Never commit secrets, tokens or keystores.
  Use GitHub secrets in CI. No bank passwords or readable server data.

## Architecture

- Birka tracks expenses locally. UI reads only the local database. Network
  sync runs in the background. Flutter and Jaspr render shared Dart logic.
- In `packages/features/<feature>/common`, keep BLoCs in presentation and
  use presentation → domain ← data. Domain knows neither database nor UI.
  Features never depend on each other. Move shared logic to `packages/core`.
- Core and common are pure Dart. Keep Flutter and Jaspr separate.
  `packages/design` knows nothing about money or features. Use constructor
  injection. Limit `get_it` to hosts in `apps/` and feature registration.
  Fix boundary violations in code. CI runs `make check-deps`.
- Use the pinned Flutter and Dart toolchain (`.fvmrc`, ADR 0002). No incidental
  upgrades. Use `path:` internally and explicit caret versions from ADR 0002
  externally. Avoid pub.dev name collisions. Never format `third_party/drift`
  and change it only by applying upstream commits (ADR 0015).

## Money and data invariants

- `Money(minorUnits, currency)`: `int` minor units within ±(2^53 − 1), never
  `double`. No bitwise operators on amounts: on the web they work on 32 bits.
- Split amounts with `Money.allocate`; never divide and round by hand.
- Exchange rates are `Decimal` with an explicit rounding mode.
- A transaction date is a civil date; period boundaries use the user's time
  zone.
- A transaction has one entry, or two for a transfer, and its allocations add
  up to the amount. Balances are computed from entries, never stored
  ([ADR 0009](docs/adr/0009-data-model.md)).
- Deleting leaves a tombstone, nothing cascades, and every change also goes
  into the `changes` outbox. The two exceptions are a restore from a copy and
  a wipe, which replace or empty the whole ledger
  ([ADR 0016](docs/adr/0016-ledger-copy.md)). Everything that touches the
  ledger goes through `LedgerRepository`, which keeps these rules.
- After a change to the tables, bump `schemaVersion`, run `make gen` and add
  the migration step. Past steps never change.

## Pull requests

- Squash into `main` through a green PR. Other contributors need owner approval
  (ADR 0004). Use a Conventional Commits title and explain what changed, why
  and how you verified it. Address actionable findings and resolve review
  threads before merge. Check CI after merge.
- Keep `All checks` in `ci.yml` as the sole required check. Include every new
  CI job in its `needs`. Keep Codex review advisory (ADR 0034). No path filters
  on required workflows. Pin actions by SHA with the version in a comment.

## Code Review Rules

- Follow changes to money from input through storage to both hosts. Check
  integer minor units, explicit exchange-rate rounding, and civil dates at
  month boundaries across the VM, JavaScript and WebAssembly.
- Check that ledger writes and their outbox entries share a transaction,
  tombstones survive, and migrations and backup restores read older data.
- Verify that Flutter and Jaspr expose the same shared rules. Inspect the
  actual host wiring, browser persistence and routes under the Pages base path.
  Keep fixtures synthetic and personal records out of logs and screenshots.

## Verification

- Run `make check`. For core changes also run `make test-core COMPILER=dart2js`
  and `make test-core COMPILER=dart2wasm`.
- For site changes run `make build-web` and `make check-site`. Reuse the same
  build for mapped journeys when inputs match. Pass the same `BASE` to every
  command (`BASE=/Birka/` for Pages).
- For long runs keep the exit status and inspect the summary and failures.
  Report failed or missing checks. Update the ADR or README in the same PR
  when a decision or command changes.
