import 'package:decimal/decimal.dart';
import 'package:design_jaspr/design_jaspr.dart';
import 'package:jaspr/jaspr.dart';
import 'package:jaspr_bloc/jaspr_bloc.dart';
import 'package:jaspr_bloc/testing.dart';
import 'package:jaspr_test/jaspr_test.dart';
import 'package:l10n/l10n.dart';
import 'package:reports_common/reports_common.dart';
import 'package:reports_jaspr/reports_jaspr.dart';

final class _FakeRepository implements ReportsRepository {
  Currency? main = Currency.rub;
  Currency? base;
  RateBook rates = const RateBook.empty();
  final rows = <(CategoryKind, CivilDate), List<CategoryTotal>>{};
  List<CivilDate> monthList = const [];
  Exception? readFailure;

  Stream<T> _read<T>(T value) => Stream.multi((controller) {
    if (readFailure case final failure?) {
      controller.addError(failure);
    } else {
      controller.add(value);
    }
  });

  @override
  Stream<Currency?> watchMainCurrency() => _read(main);

  @override
  Stream<Currency?> watchBaseCurrency() => _read(base);

  /// The day the months start on.
  int start = 1;

  @override
  int monthStart() => start;

  @override
  Stream<int> watchMonthStart() => Stream.value(start);

  @override
  Stream<RateBook> watchRates() => _read(rates);

  @override
  Stream<List<CategoryDayTotal>> watchDays(
    CategoryKind kind, {
    required CivilDate from,
    required CivilDate to,
  }) => _read([
    for (final MapEntry(key: (rowKind, month), value: totals) in rows.entries)
      if (rowKind == kind)
        for (final CategoryTotal(:category, :total) in totals)
          CategoryDayTotal(category, month, total),
  ]);

  @override
  Future<List<CivilDate>> months({int start = 1}) async => monthList;
}

CategoryTotal _total(
  String name,
  Money total, {
  CategoryKind kind = CategoryKind.expense,
  String? color = '#4ade80',
}) => CategoryTotal(
  Category(
    id: name,
    kind: kind,
    name: name,
    archived: false,
    sortOrder: 0,
    color: color,
  ),
  total,
);

/// Holds whether the amounts are hidden, as the host does.
class _Host extends StatefulComponent {
  const _Host({required this.child});

  final Component child;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  var _hidden = false;

  void toggle() => setState(() => _hidden = !_hidden);

  @override
  Component build(BuildContext context) => HiddenAmounts(
    hidden: _hidden,
    onToggle: toggle,
    child: component.child,
  );
}

void main() {
  const space = ' ';
  Money rub(int minorUnits) => Money(minorUnits, Currency.rub);
  final october = CivilDate(2026, 10, 1);
  final september = CivilDate(2026, 9, 1);

  Finder categoryRow(String name) =>
      find.descendant(of: find.byType(ShareLine), matching: find.text(name));

  late _FakeRepository repository;
  late DateTime now;

  Future<void> pump(
    ComponentTester tester, {
    String? note,
    bool wide = false,
  }) async {
    tester.pumpComponent(
      _Host(
        child: BlocProvider(
          create: (_) => ReportsCubit(repository, now: () => now),
          child: ReportsPage(note: note, wide: wide),
        ),
      ),
    );
    await tester.pump();
  }

  Future<void> tap(ComponentTester tester, String text) async {
    await tester.click(
      find.ancestor(of: find.text(text), matching: find.tag('button')).first,
    );
    await tester.pump();
  }

  Future<void> hideAmounts(ComponentTester tester) async {
    final host = find.byType(_Host).evaluate().single as StatefulElement;
    (host.state as _HostState).toggle();
    await tester.pump();
  }

  String classesOf(String text) {
    final element = find.ancestor(
      of: find.text(text),
      matching: find.tag('span'),
    );
    return (element.evaluate().first.component as DomComponent).classes ?? '';
  }

  List<Map<String, String>> stylesOf(String classes) => [
    for (final element
        in find
            .byComponentPredicate(
              (component) =>
                  component is DomComponent && component.classes == classes,
            )
            .evaluate())
      (element.component as DomComponent).styles?.properties ?? const {},
  ];

  setUp(() {
    now = DateTime(2026, 10, 31, 9, 30);
    repository = _FakeRepository();
    repository.rows[(CategoryKind.expense, october)] = [
      _total('Продукты', rub(2430000)),
      _total('Кафе', rub(1285000), color: '#fbbf24'),
    ];
    repository.rows[(CategoryKind.expense, september)] = [
      _total('Продукты', rub(2531250)),
      _total('Кафе', rub(951900)),
    ];
    repository.rows[(CategoryKind.income, october)] = [
      _total('Зарплата', rub(21000000), kind: CategoryKind.income),
    ];
    repository.rows[(CategoryKind.income, september)] = [
      _total('Зарплата', rub(20000000), kind: CategoryKind.income),
    ];
    repository.monthList = [october, september];
    setIsClientForTesting(true);
    LocaleSettings.setLocaleSync(AppLocale.ru);
  });
  tearDown(() {
    resetIsClientForTesting();
    LocaleSettings.setLocaleSync(AppLocale.en);
  });

  testComponents(
    'expands daily totals in original currencies and collapses them',
    (tester) async {
      for (var i = 1; i <= 4; i++) {
        repository.rows[(CategoryKind.expense, october.addDays(i))] = [
          _total('Продукты', rub(500)),
          _total('Кафе', Money(125, Currency.usd)),
        ];
      }
      await pump(tester);
      Future<void> toggle(String label) => tap(tester, label);
      expect(find.text('5 октября'), findsOneComponent);
      expect(find.text('2 октября'), findsNothing);
      await toggle(t.reports.allDays);
      expect(find.text('2 октября'), findsOneComponent);
      expect(
        find.text(formatMoney(Money(125, Currency.usd))),
        findsNComponents(4),
      );
      final dollars = find.text(formatMoney(Money(125, Currency.usd)));
      await toggle('2 октября');
      expect(dollars, findsNComponents(5));
      await toggle('5 октября');
      expect(dollars, findsNComponents(5));
      await toggle('5 октября');
      expect(dollars, findsNComponents(4));
      await toggle('2 октября');
      await hideAmounts(tester);
      expect(dollars, findsNothing);
      await toggle(t.reports.fewerDays);
      expect(find.text('2 октября'), findsNothing);
    },
  );

  testComponents('shows the month with the change against the last one', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Отчёты'), findsOneComponent);
    expect(find.text('Октябрь'), findsOneComponent);
    expect(find.byType(BirkaRing), findsOneComponent);
    expect(
      find.descendant(
        of: find.byType(BirkaRing),
        matching: find.text('37${space}150$space₽'),
      ),
      findsOneComponent,
    );
    expect(find.text('+7% к сентябрю'), findsOneComponent);
  });

  testComponents('a tiny original amount still gives the day a row', (
    tester,
  ) async {
    repository
      ..rows.clear()
      ..rows[(CategoryKind.expense, october)] = [
        _total('Travel', Money(1, Currency.usd)),
      ]
      ..rates = RateBook([
        DayRates(october, {'USD': Decimal.parse('0.01')}),
      ]);
    await pump(tester);
    expect(find.text(t.reports.noExpenses), findsNothing);
    expect(find.text('1 октября'), findsOneComponent);
    expect(find.text(formatMoney(Money(1, Currency.usd))), findsOneComponent);
  });

  testComponents('the ring takes the colors of the categories', (tester) async {
    await pump(tester);

    final ring =
        find.byType(BirkaRing).evaluate().single.component as BirkaRing;
    expect(ring.slices.map((slice) => slice.color), ['#4ade80', '#fbbf24']);
    expect(ring.slices.map((slice) => slice.value), [2430000, 1285000]);
  });

  testComponents('a category without a color stays quiet', (tester) async {
    repository.rows[(CategoryKind.expense, october)] = [
      _total('Продукты', rub(100), color: null),
    ];
    await pump(tester);

    final ring =
        find.byType(BirkaRing).evaluate().single.component as BirkaRing;
    expect(ring.slices.single.color, 'var(--color-text-subtle)');
  });

  testComponents('shows what waits for a category under its own name', (
    tester,
  ) async {
    repository.rows[(CategoryKind.expense, october)]!.add(
      CategoryTotal(null, rub(500000)),
    );
    await pump(tester);

    expect(categoryRow('Без категории'), findsOneComponent);
    final ring =
        find.byType(BirkaRing).evaluate().single.component as BirkaRing;
    expect(ring.slices.last.color, 'var(--color-text-subtle)');
  });

  testComponents('shows each category with its change and its bar', (
    tester,
  ) async {
    await pump(tester);

    expect(categoryRow('Продукты'), findsOneComponent);
    expect(find.text('24${space}300$space₽'), findsOneComponent);
    expect(find.text('−4%'), findsOneComponent);
    expect(categoryRow('Кафе'), findsOneComponent);
    expect(find.text('+35%'), findsOneComponent);
    final widths = stylesOf(
      'share-line__fill',
    ).map((styles) => styles['width']);
    expect(widths.first, '100.0%');
    expect(double.parse(widths.last!.replaceAll('%', '')), closeTo(52.9, 0.1));
  });

  testComponents('a wide page has the ring on one half and the categories '
      'on the other', (tester) async {
    await pump(tester, note: 'Только в этом браузере', wide: true);

    final halves = find
        .byComponentPredicate(
          (component) =>
              component is DomComponent &&
              component.classes == 'birka-split__main',
        )
        .evaluate()
        .toList();
    expect(halves, hasLength(2));
    Finder inHalf(int index, Finder finder) => find.descendant(
      of: find.byElementPredicate((element) => element == halves[index]),
      matching: finder,
    );
    expect(inHalf(0, find.byType(BirkaRing)), findsOneComponent);
    expect(inHalf(0, categoryRow('Продукты')), findsNothing);
    expect(inHalf(1, categoryRow('Продукты')), findsOneComponent);
    expect(inHalf(1, find.text('Только в этом браузере')), findsOneComponent);
  });

  testComponents('more expenses read as bad news', (tester) async {
    await pump(tester);

    expect(classesOf('+35%'), contains('amount--negative'));
    expect(classesOf('−4%'), contains('amount--positive'));
    expect(classesOf('+7% к сентябрю'), contains('amount--negative'));
  });

  testComponents('more income reads as good news', (tester) async {
    await pump(tester);

    await tap(tester, 'Доходы');

    expect(categoryRow('Зарплата'), findsOneComponent);
    expect(classesOf('+5%'), contains('amount--positive'));
  });

  testComponents('no change reads as neither', (tester) async {
    repository.rows[(CategoryKind.expense, september)] = [
      _total('Продукты', rub(2430000)),
      _total('Кафе', rub(1285000)),
    ];
    await pump(tester);

    expect(classesOf('0% к сентябрю'), contains('amount--muted'));
  });

  testComponents('shows the biggest changes on the wide report', (
    tester,
  ) async {
    await pump(tester, wide: true);
    expect(find.text('Главные изменения'), findsOneComponent);
    expect(
      find.text('1–31 октября по сравнению с 1–30 сентября'),
      findsOneComponent,
    );
    expect(classesOf('+3${space}331$space₽'), contains('amount--negative'));
    expect(classesOf('−1${space}012,50$space₽'), contains('amount--positive'));
    await tap(tester, 'Доходы');
    expect(classesOf('+10${space}000$space₽'), contains('amount--positive'));
  });

  testComponents('shows the last months with their average', (tester) async {
    await pump(tester);

    expect(find.text('По месяцам'), findsOneComponent);
    expect(find.text('в среднем 36$spaceтыс.$space₽'), findsOneComponent);
    expect(find.text('Май'), findsOneComponent);
    expect(find.text('Окт'), findsOneComponent);
    expect(find.text('37k'), findsOneComponent);
    final bars =
        (find.byType(BirkaBars).evaluate().single.component as BirkaBars).bars;
    expect(bars, hasLength(6));
    expect(bars.last.highlighted, isTrue);
    expect(bars.first.highlighted, isFalse);
  });

  testComponents('the category picker scopes the chart in the wide report', (
    tester,
  ) async {
    await pump(tester, wide: true);
    BirkaSelect<String?> picker() =>
        find.byType(BirkaSelect<String?>).evaluate().single.component
            as BirkaSelect<String?>;
    picker().onChanged('Кафе');
    await tester.pump();
    expect(picker().selected, 'Кафе');
    final bars =
        (find.byType(BirkaBars).evaluate().single.component as BirkaBars).bars;
    expect(bars.last.value, 1285000);
    expect(find.text('в среднем 11$spaceтыс.$space₽'), findsOneComponent);
    picker().onChanged(null);
    await tester.pump();
    expect(find.text('в среднем 36$spaceтыс.$space₽'), findsOneComponent);
  });

  testComponents('another month can be picked', (tester) async {
    await pump(tester);

    await tap(tester, 'Октябрь');
    await tap(tester, 'Сентябрь');

    expect(
      find.descendant(
        of: find.byType(BirkaRing),
        matching: find.text('34${space}831,50$space₽'),
      ),
      findsOneComponent,
    );
    expect(find.text('Октябрь'), findsNothing);
  });

  testComponents('the chip closes the choice of a month too', (tester) async {
    await pump(tester);

    await tap(tester, 'Октябрь');
    expect(find.text('Сентябрь'), findsOneComponent);

    await tap(tester, 'Октябрь');
    expect(find.text('Сентябрь'), findsNothing);
  });

  testComponents('a month of another year says which', (tester) async {
    repository.monthList = [CivilDate(2025, 12, 1)];
    await pump(tester);

    await tap(tester, 'Октябрь');

    expect(find.text('Декабрь 2025'), findsOneComponent);
  });

  testComponents('a month with nothing says so and keeps the bars', (
    tester,
  ) async {
    now = DateTime(2026, 11, 15);
    await pump(tester);

    expect(find.text('В этом месяце расходов нет.'), findsOneComponent);
    expect(find.byType(BirkaRing), findsNothing);
    expect(find.byType(BirkaBars), findsOneComponent);
  });

  testComponents('without any operations there are no bars', (tester) async {
    repository.rows.clear();
    await pump(tester);

    await tap(tester, 'Доходы');

    expect(find.text('В этом месяце доходов нет.'), findsOneComponent);
    expect(find.byType(BirkaBars), findsNothing);
  });

  testComponents('says that the amounts took the rate of their day', (
    tester,
  ) async {
    repository
      ..rates = RateBook([
        DayRates(october, {'EUR': Decimal.fromInt(100)}),
      ])
      ..rows[(CategoryKind.expense, october)] = [
        _total('Продукты', rub(100000)),
        _total('Кафе', Money(1000, Currency.eur)),
      ];
    await pump(tester);

    expect(find.text('2${space}000$space₽'), findsOneComponent);
    expect(find.text('Курс ЦБ РФ на день операции'), findsOneComponent);
  });

  testComponents('a report in one currency speaks of no rate', (tester) async {
    repository.rates = RateBook([
      DayRates(october, {'EUR': Decimal.fromInt(100)}),
    ]);
    await pump(tester);

    expect(find.text('Курс ЦБ РФ на день операции'), findsNothing);
  });

  testComponents('other currencies stand apart', (tester) async {
    repository.rows[(CategoryKind.expense, october)] = [
      _total('Продукты', rub(100)),
      _total('Кафе', Money(500, Currency.eur)),
    ];
    await pump(tester);

    expect(find.text('5$space€'), findsNComponents(2));
  });

  testComponents('hidden amounts hide the figures and the average', (
    tester,
  ) async {
    await pump(tester);

    await hideAmounts(tester);

    expect(find.text('37${space}150$space₽'), findsNothing);
    expect(find.text('37k'), findsNothing);
    expect(find.text('в среднем •••$space₽'), findsOneComponent);
    expect(find.text('+35%'), findsOneComponent);
    expect(find.text('+7% к сентябрю'), findsOneComponent);
  });

  testComponents('a long total takes smaller type, unless it is hidden', (
    tester,
  ) async {
    repository.rows[(CategoryKind.expense, october)] = [
      _total('Продукты', rub(123456789)),
    ];
    await pump(tester);

    const total = '1${space}234${space}567,89$space₽';
    expect(classesOf(total), contains('text-body-strong'));

    await hideAmounts(tester);

    expect(
      find.descendant(
        of: find.byType(BirkaRing),
        matching: find.text('•••$space₽'),
      ),
      findsOneComponent,
    );
    expect(classesOf('•••$space₽'), contains('text-heading'));
  });

  testComponents('a failure offers another try', (tester) async {
    repository.readFailure = Exception('disk');
    await pump(tester);

    expect(find.text('Не удалось прочитать отчёт.'), findsOneComponent);

    repository.readFailure = null;
    await tap(tester, 'Повторить');

    expect(find.byType(BirkaRing), findsOneComponent);
  });

  testComponents('says where the data lives, once it is read', (tester) async {
    repository.readFailure = Exception('disk');
    await pump(tester, note: 'Только в этом браузере');

    expect(find.text('Только в этом браузере'), findsNothing);

    repository.readFailure = null;
    await tap(tester, 'Повторить');

    expect(find.text('Только в этом браузере'), findsOneComponent);
  });

  testComponents('coming back in a new month follows the calendar', (
    tester,
  ) async {
    await pump(tester);

    now = DateTime(2026, 11, 1, 8);
    final page = find.byType(ReportsPage).evaluate().single;
    await page.read<ReportsCubit>().calendarChecked();
    await tester.pump();

    expect(find.text('Ноябрь'), findsOneComponent);
  });
}
