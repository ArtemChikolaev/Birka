import 'dart:async';

import 'package:design_flutter/design_flutter.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:l10n/l10n.dart';
import 'package:reports_common/reports_common.dart';

/// What a month took or brought, by category and against the months before.
///
/// It lives in a tab under the navigation bar, and needs a [ReportsCubit]
/// above it.
class ReportsPage extends StatefulWidget {
  /// Creates the page.
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(context.read<ReportsCubit>().calendarChecked()),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: BirkaTokens.spaceLg);
    return SafeArea(
      bottom: false,
      // Glass panels share one backdrop, which keeps scrolling smooth.
      child: BackdropGroup(
        child: BlocBuilder<ReportsCubit, ReportsState>(
          builder: (context, state) {
            final cubit = context.read<ReportsCubit>();
            final report = state.report;
            // A swipe turns to the month before or after, and the month on
            // screen slides away for it.
            return SwipeBetween(
              onPrevious: () => unawaited(cubit.previousMonth()),
              onNext: () => unawaited(cubit.nextMonth()),
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  BirkaTokens.spaceLg,
                  BirkaTokens.spaceLg,
                  BirkaTokens.spaceLg,
                  GlassNavBar.clearance +
                      MediaQuery.viewPaddingOf(context).bottom,
                ),
                children: [
                  _Header(state: state),
                  const SizedBox(height: BirkaTokens.spaceMd),
                  GlassSegmented<CategoryKind>(
                    segments: {
                      for (final kind in CategoryKind.values)
                        kind: kindLabel(kind),
                    },
                    selected: state.kind,
                    onChanged: (kind) => unawaited(cubit.kindChanged(kind)),
                  ),
                  gap,
                  SlideSwitcher(
                    value: state.month,
                    follow: true,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        ...switch (state.status) {
                          ReportsStatus.loading => const <Widget>[],
                          ReportsStatus.failed => [const _Failure()],
                          ReportsStatus.ready => [
                            if (report.isEmpty && state.dailyTotals.isEmpty)
                              _Empty(kind: state.kind)
                            else if (!report.isEmpty) ...[
                              // Another month or kind starts the figures
                              // anew, so that they roll only when the money
                              // moves.
                              Center(
                                key: ValueKey((
                                  'ring',
                                  state.month,
                                  state.kind,
                                )),
                                child: _Ring(state: state),
                              ),
                              gap,
                              _Lines(
                                key: ValueKey((
                                  'lines',
                                  state.month,
                                  state.kind,
                                )),
                                report: report,
                                kind: state.kind,
                              ),
                            ],
                            if (state.categoryChanges.isNotEmpty) ...[
                              gap,
                              _Changes(
                                key: ValueKey((state.month, state.kind)),
                                state: state,
                              ),
                            ],
                            if (report.others.isNotEmpty) ...[
                              const SizedBox(height: BirkaTokens.spaceSm),
                              _Others(amounts: report.others),
                            ],
                            if (state.converted) ...[
                              const SizedBox(height: BirkaTokens.spaceSm),
                              const _RateNote(),
                            ],
                            if (state.dailyTotals.isNotEmpty) ...[
                              gap,
                              _DailyTotals(
                                key: ValueKey((
                                  'days',
                                  state.month,
                                  state.kind,
                                )),
                                state: state,
                              ),
                            ],
                            if (report.average != null) ...[
                              gap,
                              _Months(state: state),
                            ],
                          ],
                        },
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.state});

  final ReportsState state;

  Future<void> _pickMonth(BuildContext context) async {
    final cubit = context.read<ReportsCubit>();
    final colors = BirkaColors.of(context);
    final months = await cubit.months();
    if (!context.mounted) return;
    final picked = await showModalBottomSheet<CivilDate>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: colors.background,
      builder: (context) => ChoiceSheet(
        title: t.transactions.pickMonth,
        children: [
          GlassListGroup(
            children: [
              for (final month in months)
                GlassListRow(
                  title: reportMonthLabel(month, today: state.today),
                  trailing: month == state.month
                      ? BirkaIcon(BirkaGlyph.check, color: colors.accent)
                      : null,
                  onTap: () => Navigator.of(context).pop(month),
                ),
            ],
          ),
        ],
      ),
    );
    if (picked != null) await cubit.monthChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Text(
            t.app.reports,
            style: BirkaTextStyles.of(
              context,
            ).title.copyWith(color: BirkaColors.of(context).text),
          ),
        ),
        const SizedBox(width: BirkaTokens.spaceXs),
        BirkaChip(
          glyph: BirkaGlyph.calendar,
          label: reportMonthLabel(state.month, today: state.today),
          selected: false,
          order: state.month,
          onTap: () => _pickMonth(context),
        ),
      ],
    );
  }
}

/// The color of a category, whose color is its own choice.
Color _colorOf(Category? category, BirkaColors colors) {
  final color = category?.color;
  return color == null ? colors.textSubtle : BirkaColors.fromHex(color);
}

/// How a change reads: a rise of expenses is bad news, and of income good news.
Color _toneOf(int percent, CategoryKind kind, BirkaColors colors) {
  if (percent == 0) return colors.textMuted;
  final good = (percent > 0) == (kind == CategoryKind.income);
  return good ? colors.positive : colors.negative;
}

/// The big ring with the total of the month in the middle.
class _Ring extends StatelessWidget {
  const _Ring({required this.state});

  final ReportsState state;

  static const double _size = 196;
  static const double _thickness = 18;

  @override
  Widget build(BuildContext context) {
    final styles = BirkaTextStyles.of(context);
    final colors = BirkaColors.of(context);
    final report = state.report;
    final change = report.change;
    // A ring grows into its shares whenever it comes, such as with a month.
    return BirkaRing(
      size: _size,
      thickness: _thickness,
      intro: true,
      label: t.reports.ring,
      slices: [
        for (final line in report.lines)
          RingSlice(
            line.total.minorUnits.toDouble(),
            _colorOf(line.category, colors),
            id: categoryKey(line.category),
          ),
      ],
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SectionLabel(kindLabel(state.kind), color: colors.textMuted),
          const SizedBox(height: BirkaTokens.spaceXxs),
          AmountText(
            formatMoney(report.total!),
            value: report.total!.minorUnits,
            rise: _riseOf(state.kind),
            style: styles.heading.copyWith(color: colors.text),
          ),
          if (change != null) ...[
            const SizedBox(height: BirkaTokens.spaceXxs),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                changeAgainst(change, month: state.month),
                maxLines: 1,
                style: styles.caption.copyWith(
                  color: _toneOf(change, state.kind, colors),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Each category with its change, its amount and a bar against the biggest one.
class _Lines extends StatelessWidget {
  const _Lines({required this.report, required this.kind, super.key});

  final Report report;
  final CategoryKind kind;

  @override
  Widget build(BuildContext context) {
    return GlassListGroup(
      children: [
        for (final line in report.lines)
          _Line(
            key: ValueKey(categoryKey(line.category)),
            line: line,
            kind: kind,
          ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.line, required this.kind, super.key});

  final ReportLine line;
  final CategoryKind kind;

  @override
  Widget build(BuildContext context) {
    final styles = BirkaTextStyles.of(context);
    final colors = BirkaColors.of(context);
    final change = line.change;
    return ShareLine(
      color: _colorOf(line.category, colors),
      title: line.category?.name ?? t.app.noCategory,
      note: change == null ? null : percentLabel(change),
      noteColor: change == null ? null : _toneOf(change, kind, colors),
      fraction: line.share,
      amount: AmountText(
        formatMoney(line.total),
        value: line.total.minorUnits,
        rise: _riseOf(kind),
        style: styles.bodyStrong.copyWith(color: colors.text),
      ),
    );
  }
}

/// What the month took in the currencies that the report does not follow.
class _Others extends StatelessWidget {
  const _Others({required this.amounts});

  final List<Money> amounts;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: AmountText(
        amounts.map(formatMoney).join(' · '),
        tone: AmountTone.muted,
        style: BirkaTextStyles.of(context).caption,
      ),
    );
  }
}

/// Says what stands behind the amounts.
class _RateNote extends StatelessWidget {
  const _RateNote();

  @override
  Widget build(BuildContext context) {
    return Text(
      t.reports.dayRates,
      textAlign: TextAlign.center,
      style: BirkaTextStyles.of(
        context,
      ).caption.copyWith(color: BirkaColors.of(context).textSubtle),
    );
  }
}

/// The categories that moved most between the two periods.
class _Changes extends StatelessWidget {
  const _Changes({required this.state, super.key});

  final ReportsState state;

  @override
  Widget build(BuildContext context) {
    final styles = BirkaTextStyles.of(context);
    final colors = BirkaColors.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => GlassListGroup(
        children: [
          Padding(
            key: const ValueKey(0),
            padding: const EdgeInsets.all(BirkaTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(t.reports.biggestChanges),
                const SizedBox(height: BirkaTokens.spaceXxs),
                Text(
                  changesPeriodLabel(state),
                  style: styles.caption.copyWith(color: colors.textMuted),
                ),
              ],
            ),
          ),
          for (final (:category, :delta) in state.categoryChanges)
            GlassListRow(
              key: ValueKey(categoryKey(category)),
              title: category?.name ?? t.app.noCategory,
              trailing: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .55,
                ),
                child: AmountText(
                  signedMoney(delta),
                  value: delta.minorUnits,
                  rise: _riseOf(state.kind),
                  style: styles.bodyStrong,
                  tone:
                      (delta.isPositive == (state.kind == CategoryKind.income))
                      ? AmountTone.positive
                      : AmountTone.negative,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Daily amounts in the currencies of the original operations.
class _DailyTotals extends StatelessWidget {
  const _DailyTotals({required this.state, super.key});

  final ReportsState state;

  @override
  Widget build(BuildContext context) {
    final styles = BirkaTextStyles.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => GlassListGroup(
        children: [
          Padding(
            key: const ValueKey('heading'),
            padding: const EdgeInsets.all(BirkaTokens.spaceMd),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SectionLabel(t.reports.byDay),
                const SizedBox(height: BirkaTokens.spaceXxs),
                Text(
                  t.reports.originalCurrencies,
                  style: styles.caption.copyWith(
                    color: BirkaColors.of(context).textMuted,
                  ),
                ),
              ],
            ),
          ),
          for (final (:day, :amounts) in state.visibleDays) ...[
            Semantics(
              key: ValueKey(day),
              expanded: state.expandedDay == day,
              child: GlassListRow(
                title: reportDayLabel(day, today: state.today),
                onTap: () => context.read<ReportsCubit>().toggleDay(day),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _amounts(context, amounts, constraints.maxWidth * .55),
                    const SizedBox(width: BirkaTokens.spaceXs),
                    AnimatedRotation(
                      turns: state.expandedDay == day ? .25 : 0,
                      duration: BirkaMotion.reduced(context)
                          ? Duration.zero
                          : BirkaMotion.base,
                      curve: BirkaMotion.standardCurve,
                      child: BirkaIcon(
                        BirkaGlyph.chevron,
                        size: 18,
                        color: BirkaColors.of(context).textSubtle,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (state.expandedDay == day)
              for (final row in state.dayCategories)
                Padding(
                  key: ValueKey((
                    day,
                    categoryKey(row.category),
                    row.total.currency,
                  )),
                  padding: const EdgeInsets.only(left: BirkaTokens.spaceMd),
                  child: GlassListRow(
                    title: row.category?.name ?? t.app.noCategory,
                    trailing: _amounts(context, [
                      row.total,
                    ], constraints.maxWidth * .55),
                  ),
                ),
          ],
          if (state.dailyTotals.length > reportDayPreviewCount)
            Semantics(
              key: const ValueKey('toggle'),
              expanded: state.allDaysShown,
              child: Center(
                child: AccentLink(
                  label: state.allDaysShown
                      ? t.reports.fewerDays
                      : t.reports.allDays,
                  chevron: false,
                  onTap: context.read<ReportsCubit>().toggleDays,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _amounts(BuildContext context, List<Money> amounts, double maxWidth) =>
      ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            for (final amount in amounts)
              FittedBox(
                fit: BoxFit.scaleDown,
                key: ValueKey(amount.currency),
                child: AmountText(
                  reportDayAmount(amount, hidden: HiddenAmounts.of(context)),
                  value: amount.minorUnits,
                  rise: _riseOf(state.kind),
                  style: BirkaTextStyles.of(context).bodyStrong,
                ),
              ),
          ],
        ),
      );
}

/// The last months as bars.
class _Months extends StatelessWidget {
  const _Months({required this.state});

  final ReportsState state;

  @override
  Widget build(BuildContext context) {
    final styles = BirkaTextStyles.of(context);
    final colors = BirkaColors.of(context);
    final history = state.history;
    final average = history.average;
    final choices = historyCategoryLabels(state.historyCategories);
    final selected = state.selectedHistoryCategory;
    return GlassSurface(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SectionLabel(t.reports.byMonth, color: colors.text),
              if (average != null)
                Flexible(
                  child: Text(
                    // A compact amount would tell its size by its word.
                    averageLabel(
                      HiddenAmounts.of(context)
                          ? HiddenAmounts.mask(context, formatMoney(average))
                          : formatCompactMoney(average),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: styles.caption.copyWith(color: colors.textMuted),
                  ),
                ),
            ],
          ),
          const SizedBox(height: BirkaTokens.spaceMd),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: BirkaChip(
              label: choices[selected]!,
              selected: false,
              trailingGlyph: BirkaGlyph.chevron,
              trailingTurns: 1,
              onTap: () async {
                final picked = await showChoiceSheet<String?>(
                  context,
                  title: t.transactions.category,
                  choices: choices.keys.toList(),
                  selected: selected,
                  labelOf: (id) => choices[id]!,
                );
                if (context.mounted && picked != null) {
                  context.read<ReportsCubit>().historyCategoryChanged(
                    picked.$1,
                  );
                }
              },
            ),
          ),
          const SizedBox(height: BirkaTokens.spaceMd),
          BirkaBars(
            key: ValueKey(selected),
            bars: [
              for (final (index, month) in history.months.indexed)
                BirkaBar(
                  value: month.total.minorUnits.toDouble(),
                  amount: formatCompactFigure(month.total),
                  label: shortMonthLabel(month.month),
                  highlighted: index == history.months.length - 1,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.kind});

  final CategoryKind kind;

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      padding: const EdgeInsets.all(BirkaTokens.spaceLg),
      child: Text(
        emptyLabel(kind),
        style: BirkaTextStyles.of(
          context,
        ).body.copyWith(color: BirkaColors.of(context).textMuted),
      ),
    );
  }
}

class _Failure extends StatelessWidget {
  const _Failure();

  @override
  Widget build(BuildContext context) {
    return GlassSurface(
      padding: const EdgeInsets.all(BirkaTokens.spaceLg),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t.reports.failed,
            style: BirkaTextStyles.of(
              context,
            ).body.copyWith(color: BirkaColors.of(context).text),
          ),
          const SizedBox(height: BirkaTokens.spaceMd),
          BirkaButton(
            label: t.app.retry,
            onPressed: () => context.read<ReportsCubit>().retry(),
          ),
        ],
      ),
    );
  }
}

/// What more money of [kind] means: more spent is bad news, more earned good.
AmountRise _riseOf(CategoryKind kind) => switch (kind) {
  CategoryKind.expense => AmountRise.bad,
  CategoryKind.income => AmountRise.good,
};
