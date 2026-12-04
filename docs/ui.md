# Birka interface rules

## Before implementation

Check the [mockups and design system](design/) for each affected host.
Draw missing flows and update changed ones before implementation. Copy any
design made on claude.ai into `docs/design` in the same pull request.

## Both hosts

- Use [design tokens](adr/0007-design-tokens.md) for colors, sizes, type
  and motion. Change `packages/design/tokens/tokens/` and run `make tokens`.
  Never edit generated files or hard-code a value covered by a token.
  Flutter widgets read `BirkaColors.of(context)` and
  `BirkaTextStyles.of(context)`. New icons go into
  `packages/design/flutter/icons/` and into `BirkaGlyph` of both kits, and a
  test keeps the two in step.
- Add [UI strings](adr/0010-strings.md) to every language in the feature's
  files under `packages/core/l10n/lib/i18n` and run `make gen`. Only the
  static landing page keeps its English copy in code.
- Always render amounts with `formatMoney`.

## Jaspr

- The site is static ([ADR 0008](adr/0008-web-host.md)): code that needs
  the browser stays inside `@client` components, and paths stay relative to
  `<base href>`. Pages are listed in `apps/web/lib/app.dart`, and what depends
  on an id stays on its page behind a fragment. After adding a `@client`
  component or `@css` styles, run `make build-web` and commit the regenerated
  `*.options.dart` files.

## Flutter

- The Flutter app draws edge to edge behind see-through system bars, so
  screens keep their content out of the bars with `SafeArea`.
- A screen opens by its kind ([ADR 0017](adr/0017-motion.md)): deeper
  pages push the way of the platform, a page grows out of the card that
  opens it in a `BirkaZoomPage` (the card is a `BirkaZoomSource`, its place
  on the page a `BirkaZoomTarget`), something new opens in a
  `BirkaSheetPage`, a change of what is on screen in a `BirkaFadePage`.
  Motion takes its durations and curves from `BirkaMotion` and turns into
  fades when `BirkaMotion.reduced` says so.
- A list between a header and a button that stay in place goes into
  `ScrollEdgeFade`: it fades softly into them instead of breaking off.
- What shows one month at a time turns with a swipe (`SwipeBetween`) and
  slides between months (`SlideSwitcher`, `SlideSwitcher.sliver` for a lazy
  list), and the chip of its month passes the month as `order`.
- An amount that can change on screen gets `value` on `AmountText`, and
  `rise` when its change is good or bad news (ADR 0017); a list of such
  amounts keys its rows. A short list whose rows come and go goes into
  `AnimatedColumn` and a long one into `SliverAnimatedColumn`, a
  `GlassListGroup` opens and closes rows that have keys, and such a list
  takes the month, filter or search into its key, so that narrowing it
  changes it at once. The parts of a `BirkaRing` carry the ids of what they
  stand for. A row of options with one picked, such as the periods of a
  chart, is a `ChipSwitch` (`wrap` when it takes more than a line), and a
  chart passes its period as `series`, so that it draws itself again. The
  main button of a form gets `done` once the form is saved and closes it in
  `onDone`, after its check mark.

## Brand assets

- For app icons and launch screens, edit `packages/design/brand/coin.svg`,
  then run `make icon-masters` and `make icons`. Never edit generated icons
  by hand. The art of the
  first screen comes from `welcome.svg` next to it, through `make icon-masters`.
