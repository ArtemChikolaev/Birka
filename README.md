# Birka

Local-first expense tracker for money across currencies, banks and countries.

**Status:** early development. Version 0.2.0 is out: a test build for Android
on the [Releases](https://github.com/ArtemChikolaev/Birka/releases) page, and
the [site](https://artemchikolaev.github.io/Birka/) in any browser. Both keep
your capital, accounts, categories and operations on the device, add your
currencies up at the rates of the Bank of Russia, report on your months and
save a copy of everything to a file. Both import statements, CSV and Excel of
banks and Zenmoney and the PDF of Sberbank, and sort what they bring in an
inbox with hints from past choices. The app also keeps regular payments, says
how much you can spend today and reminds of the payments in notifications and
in a calendar of its own.

## Why

Our money lives in several currencies, banks and countries. The trackers we
tried either keep one currency per budget, ask for bank passwords, or keep our
data on their servers. Birka is the tracker we are building for ourselves:
the data stays on the device, every amount keeps its own currency, and reports
convert at the rate of the day. We plan to keep developing it.

The name comes from the *birka* (бирка), an old tally stick on which debts were
recorded with notches, and from Birka, a Viking Age trading town where coins
from many countries changed hands.

## What it will do

- Accounts in any currency: cash, cards, deposits, loans.
- Expenses, income and transfers between currencies at the actual rate.
- Categories, budgets, recurring payments and reports in a base currency.
- Import from bank statements (CSV, Excel, the PDF of Sberbank; later OFX)
  instead of bank passwords.
- Android, iOS and the web from one codebase; the data stays on the device.
- Later: end-to-end encrypted sync through a small self-hosted server.

<p>
  <img src="docs/design/mockups/01-overview.png" width="240" alt="Overview">
  <img src="docs/design/mockups/02-quick-add.png" width="240" alt="Quick add">
  <img src="docs/design/mockups/05-reports.png" width="240" alt="Reports">
</p>

These are mockups of the first version; every screen is in
[docs/design](docs/design/).

## How it is built

- **One pure-Dart core** (money, domain rules, storage, BLoC state) shared by
  two thin hosts: a **Flutter** app for Android and iOS, which also runs on
  macOS during development, and a **Jaspr** web app.
- **Local-first:** SQLite through Drift on every platform, including the web.
- **Exact money:** amounts are integers in minor units, never `double`. Core
  tests run on the Dart VM, dart2js and dart2wasm, so every platform computes
  the same result ([ADR 0003](docs/adr/0003-money-representation.md)).
- **One repository, three zones:** the app, the design system and, later, a Go
  sync relay ([ADR 0001](docs/adr/0001-single-repository.md)).
- **One look on every platform:** colors, glass, type and motion are design
  tokens in the DTCG format, generated into Dart and CSS
  ([ADR 0007](docs/adr/0007-design-tokens.md)).
- **Toolchain:** Flutter 3.38.10 and Dart 3.10.9
  ([ADR 0002](docs/adr/0002-toolchain.md)).

## Repository layout

```text
apps/mobile              Flutter host: Android, iOS, macOS during development
apps/web                 Jaspr host: a static site with interactive islands
packages/core/money      Money and Currency value types
packages/core/database   the one Drift database: its schema and migrations
packages/core/ledger     accounts, categories, transactions and their rules
packages/core/rates      exchange rates: where they come from and what they add up to
packages/core/device_settings  what a person picks for one device
packages/core/l10n       strings in Russian and English, amounts for people
packages/design/tokens   design tokens and their generator for Dart and CSS
packages/design/flutter  theme, fonts and glass widgets for Flutter
packages/design/jaspr    styles, web fonts and glass components for Jaspr
packages/design/brand    the app icon and the art of the first screen: SVG and PNG masters
packages/features        one folder per feature: accounts, backup, categories, help, import,
                         inbox, notifications, onboarding, overview, reports, schedules,
                         settings, tags, transactions
server/auth              optional email and Telegram code service in Go with a private SQLite database
tools                    repository tooling: package boundary checks, dev scripts
third_party/drift        drift 2.31.0 with fixes of 2.34.2 and 2.35.1, until the Flutter upgrade
docs/adr                 architecture decision records
```

Each feature lives in one folder, `packages/features/<feature>/`, with its
data, domain and presentation layers and a Flutter and a Jaspr UI
([ADR 0006](docs/adr/0006-feature-first-packages.md)).

## Getting started

You need Flutter 3.38.10 (pinned in `.fvmrc`) and GNU Make, and CocoaPods to
build for iOS and macOS. The account service tests also require Go 1.25 or later.
See the [account service guide](server/README.md) for email and Telegram Gateway configuration and local delivery tests. Without a configured service, both hosts work as guest apps.

```bash
make bootstrap                      # fetch dependencies
make check                          # format, analysis, boundaries, tests
make test-core COMPILER=dart2wasm   # core tests in Chrome via WebAssembly
make run-mobile                     # the Flutter app on macOS
make run-web                        # the site on localhost:8080
make build-web check-site           # every page of the built site in Chrome
make doctor-web                     # inspect the current build; use BASE=/Birka/ for a Pages build
make verify-web FLOW=category-limit # record two expenses on the built site and reload
make verify-web FLOW=backup-roundtrip # save a ledger and restore the download in a fresh browser
make verify-web FLOW=statement-reimport # import the same CSV twice and check the account
make verify-web FLOW=currency-transfer # verify the transfer at 390 and 1440 CSS pixels
make verify-flutter FLOW=category-limit # run the same limit journey in the native macOS app
make verify-flutter FLOW=currency-transfer # reopen SQLite and read both transfer entries in Flutter
make verify-flutter FLOW=backup-roundtrip # restore a saved file into a separate ledger on macOS
make verify-flutter FLOW=statement-reimport # reopen SQLite and import the same CSV again on macOS
make build-apk                      # a release APK for Android
make tokens                         # regenerate the design tokens
```

Each `verify-web` run prints its own directory under `build/verify-web/`.
It checks the generated HTML base path, JavaScript client, database worker
and SQLite WebAssembly file before opening Chrome. `check-site` runs the
same check. Use `doctor-web` to run just that part with the build's `BASE`.
The transfer runs in fresh profiles at 390 × 844 and 1440 × 844. It checks
where the form opened, then reads both balances after reloading. Other journeys
default to 390 × 844. Use `WIDTH=1440` on a verification command to run one
width. Clicks scroll the control into view and use a point it can receive.

Open each `report.json` for the requested width, measured viewport, outcome
and text Chrome read on each page. Its `buildId` comes from the site's HTML.
`make build-web` embeds the source commit and UTC build time, with `-dirty`
when the checkout has local changes. An older or unstamped build reports
`null`; a failure before Chrome opens has a null viewport.
If a journey fails while its tab is open, look next to the report for
`failure.png`. The Web CI job publishes these files in the
`web-verification` artifact for seven days.

In VS Code, Run and Debug has a configuration for the site, for macOS, the iOS
simulator and the Android emulator, and one that starts all three apps. The iOS
and Android ones start the device if none is running.

For a hosted macOS run, open **Actions → Verify Flutter → Run workflow**.
Select the branch or enter a commit SHA. On a pull request, adding the
`verify-flutter` label includes the native journeys in the required CI checks
for the current head and subsequent pushes while the label is present.
Each `flutter-<flow>` artifact records the tested commit, displayed amounts
and result after reopening SQLite. The backup and CSV journeys supply the
paths returned by the macOS file panels. The plugin handles file I/O, and
both hosts use the same synthetic CSV from `tools/fixtures/`.

## Contributing

Every change, ours included, lands in `main` through a pull request with green
checks, and changes from other contributors also need the maintainer's
approval; repository rulesets enforce both
([ADR 0004](docs/adr/0004-branches-and-releases.md)). Pull requests can receive an
advisory Codex review through the maintainer's ChatGPT subscription
([ADR 0034](docs/adr/0034-codex-review.md)). People and coding agents follow
the same [project rules](CLAUDE.md) and [interface rules](docs/ui.md).

## License

[MIT](LICENSE). The bundled Inter and Manrope fonts come under the SIL Open
Font License 1.1: see `packages/design/flutter/fonts/`.
