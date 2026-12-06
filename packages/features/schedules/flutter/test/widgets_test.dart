import 'dart:async';

import 'package:design_flutter/design_flutter.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:l10n/l10n.dart';
import 'package:ledger/ledger.dart';
import 'package:schedules_common/schedules_common.dart';
import 'package:schedules_flutter/schedules_flutter.dart';

import 'fakes.dart';

void main() {
  setUp(() => LocaleSettings.setLocaleSync(AppLocale.ru));
  tearDown(() => LocaleSettings.setLocaleSync(AppLocale.en));

  Future<SchedulesCubit> pump(
    WidgetTester tester,
    FakeSchedulesRepository repository,
    Widget page,
  ) async {
    tester.view.physicalSize = const Size(780, 2400);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final cubit = SchedulesCubit(repository);
    addTearDown(cubit.close);
    await tester.pumpWidget(phone(cubit, page));
    await tester.pumpAndSettle();
    return cubit;
  }

  group('the card of the overview', () {
    var plans = 0;
    var lists = 0;
    Widget card() => Scaffold(
      body: SingleChildScrollView(
        child: SpendingCard(
          onOpenPlan: () => plans++,
          onOpenList: () => lists++,
        ),
      ),
    );

    setUp(() {
      plans = 0;
      lists = 0;
    });

    testWidgets('says what today may take and the nearest payments', (
      tester,
    ) async {
      await pump(tester, FakeSchedulesRepository(), card());

      expect(find.text('МОЖНО ТРАТИТЬ СЕГОДНЯ'), findsOneWidget);
      expect(find.text(nb('1 124 ₽')), findsOneWidget);
      expect(find.text('из ${nb('1 744 ₽')} на день'), findsOneWidget);
      expect(
        find.text('Потратили ${nb('620 ₽')} · до зарплаты 17 дней'),
        findsOneWidget,
      );
      expect(find.text('Аренда'), findsOneWidget);
      expect(find.text('Интернет'), findsOneWidget);
      expect(find.text('Netflix'), findsOneWidget);
      expect(find.text('Спортзал'), findsNothing);
      expect(find.text('25 ноя'), findsOneWidget);

      await tester.tap(find.text('МОЖНО ТРАТИТЬ СЕГОДНЯ'));
      await tester.tap(find.text('Все регулярные · 6'));
      expect((plans, lists), (1, 1));
    });

    testWidgets('says in a line what becomes of the money as usual', (
      tester,
    ) async {
      await pump(
        tester,
        FakeSchedulesRepository()..history = usualDays(2100),
        card(),
      );

      expect(
        find.text('Как обычно — деньги кончатся 2 декабря'),
        findsOneWidget,
      );
    });

    testWidgets('turns red and says what tomorrow allows after too much', (
      tester,
    ) async {
      await pump(tester, FakeSchedulesRepository(spentToday: 2100), card());

      expect(find.text('СЕГОДНЯ БОЛЬШЕ ДНЕВНОГО'), findsOneWidget);
      expect(find.text(nb('−356 ₽')), findsOneWidget);
      expect(
        find.text(
          'Потратили ${nb('2 100 ₽')} · завтра можно ${nb('1 721 ₽')} в день',
        ),
        findsOneWidget,
      );
    });

    testWidgets('asks for the payday without a salary', (tester) async {
      final repository = FakeSchedulesRepository()
        ..schedules = [
          for (final it in boardSchedules())
            if (it.kind != TransactionKind.income) it,
        ];
      await pump(tester, repository, card());

      expect(find.text('Сколько можно тратить в день?'), findsOneWidget);
      await tester.tap(find.text('УКАЗАТЬ ДЕНЬ ЗАРПЛАТЫ'));
      expect(plans, 1);
    });

    testWidgets('stays away without accounts', (tester) async {
      final repository = FakeSchedulesRepository()..accounts = const [];
      await pump(tester, repository, card());

      expect(find.text('МОЖНО ТРАТИТЬ СЕГОДНЯ'), findsNothing);
      expect(find.text('Сколько можно тратить в день?'), findsNothing);
    });

    testWidgets('starts the new day when the app comes back after a night', (
      tester,
    ) async {
      final repository = FakeSchedulesRepository();
      await pump(tester, repository, card());

      repository.day = boardToday.addDays(1);
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();

      // What was spent yesterday stays in the balance, and a day less is left.
      expect(find.text(nb('1 814 ₽')), findsOneWidget);
      expect(find.text('из ${nb('1 814 ₽')} на день'), findsOneWidget);
      expect(
        find.text('Потратили ${nb('0 ₽')} · до зарплаты 16 дней'),
        findsOneWidget,
      );
    });
  });

  group('the list of payments', () {
    final opened = <String>[];
    final made = <String>[];
    var added = 0;
    Widget page() => SchedulesPage(
      onBack: () {},
      onAdd: () => added++,
      onOpen: opened.add,
      onFind: made.add,
    );

    setUp(() {
      opened.clear();
      made.clear();
      added = 0;
    });

    testWidgets('shows the next 30 days and every payment', (tester) async {
      await pump(tester, FakeSchedulesRepository(), page());

      expect(find.text('КАЛЕНДАРЬ ПЛАТЕЖЕЙ'), findsOneWidget);
      expect(
        find.text('По плану до 5 декабря · ${nb('−49 949 ₽')}'),
        findsOneWidget,
      );
      expect(find.text('ВСЕ РЕГУЛЯРНЫЕ · 6'), findsOneWidget);
      expect(find.text('каждый месяц 25-го · спросить'), findsOneWidget);
      expect(find.text('каждый месяц 1-го · проводится сам'), findsOneWidget);
      expect(find.text('Дом · Зарплатная карта'), findsNWidgets(2));
      expect(find.textContaining('≈ ${nb('39 651 ₽')}'), findsOneWidget);

      await tester.drag(find.byType(ListView), const Offset(0, -450));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Страховка авто'));
      expect(opened, ['car']);
    });

    testWidgets(
      'filtering leaves waiting payments and the directory available',
      (tester) async {
        final repository = FakeSchedulesRepository()
          ..schedules = [
            schedule('rent', 'Аренда', 45000, boardToday, categoryId: 'home'),
          ];
        await pump(tester, repository, page());
        Future<void> pick(String label) async {
          await tester.ensureVisible(find.text(label));
          await tester.tap(find.text(label));
          await tester.pumpAndSettle();
        }

        await pick('90 дней');
        await pick('Доходы');
        expect(find.text(t.schedules.calendarKindEmpty), findsOneWidget);
        expect(find.text(t.schedules.calendarExpenses), findsNothing);
        expect(find.text('ЖДЁТ ПОДТВЕРЖДЕНИЯ'), findsOneWidget);
        expect(find.text('Аренда'), findsOneWidget);
        await pick('Все');
        expect(find.text(t.schedules.calendarExpenses), findsOneWidget);
        expect(find.text('Аренда'), findsNWidgets(3));
      },
    );

    testWidgets(
      'directory search opens a distant payment and clears in place',
      (tester) async {
        await pump(tester, FakeSchedulesRepository(), page());
        final field = find.byType(EditableText);
        await tester.ensureVisible(field);
        await tester.enterText(field, 'авто');
        await tester.pumpAndSettle();
        expect(find.text('НАЙДЕНО · 1'), findsOneWidget);
        final car = find.text('Страховка авто');
        await tester.ensureVisible(car);
        await tester.tap(car);
        expect(opened, ['car']);
        await tester.enterText(field, 'несуществующий');
        await tester.pumpAndSettle();
        expect(find.text(t.schedules.noMatches), findsOneWidget);
        await tester.tap(find.bySemanticsLabel(t.schedules.clearSearch));
        await tester.pumpAndSettle();
        expect(find.text('ВСЕ РЕГУЛЯРНЫЕ · 6'), findsOneWidget);
      },
    );

    testWidgets('pick a transfer destination and return to all accounts', (
      tester,
    ) async {
      await pump(
        tester,
        FakeSchedulesRepository(
          schedules: [
            ...boardSchedules(),
            savingsTransfer(boardToday.addDays(1)),
          ],
        ),
        page(),
      );
      Future<void> tap(String label) async {
        final target = find.text(label).last;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      await tap(t.schedules.calendarAllAccounts);
      await tap('Накопительный · RUB');
      expect(find.text(t.schedules.calendarTransfers), findsOneWidget);
      expect(find.text(t.schedules.calendarExpenses), findsNothing);
      await tap('Расходы');
      expect(find.text(t.schedules.calendarFilteredEmpty), findsOneWidget);
      await tap('Накопительный · RUB');
      await tap(t.schedules.calendarAllAccounts);
      expect(find.text(t.schedules.calendarExpenses), findsOneWidget);
      expect(find.text(t.schedules.calendarTransfers), findsNothing);
    });

    testWidgets('a quiet calendar can look further while today waits', (
      tester,
    ) async {
      // The only payment waits today, and its next time is a month on.
      final repository = FakeSchedulesRepository()
        ..schedules = [
          schedule('rent', 'Аренда', 45000, boardToday, categoryId: 'home'),
        ];
      await pump(tester, repository, page());

      expect(find.text('ЖДЁТ ПОДТВЕРЖДЕНИЯ'), findsOneWidget);
      expect(find.text(t.schedules.calendarEmpty), findsOneWidget);
      await tester.tap(find.text('90 дней'));
      await tester.pumpAndSettle();
      expect(find.text(t.schedules.calendarEmpty), findsNothing);
      expect(find.text(t.schedules.calendarExpenses), findsOneWidget);
      expect(find.text(nb('90 000 ₽')), findsOneWidget);
      expect(find.text('Аренда'), findsNWidgets(3));
      await tester.tap(find.text('Аренда').first);
      expect(opened, ['rent']);
      await tester.tap(find.text('7 дней'));
      await tester.pumpAndSettle();
      expect(find.text(t.schedules.calendarEmpty), findsOneWidget);
      expect(find.text(t.schedules.calendarExpenses), findsNothing);
      expect(find.text('ВСЕ РЕГУЛЯРНЫЕ · 1'), findsOneWidget);
    });

    testWidgets('the eye hides calendar totals when the period changes', (
      tester,
    ) async {
      final hidden = ValueNotifier(false);
      addTearDown(hidden.dispose);
      final repository = FakeSchedulesRepository()
        ..schedules = [
          schedule('rent', 'Аренда', 45000, boardToday.addDays(1)),
        ];
      await pump(
        tester,
        repository,
        HiddenAmounts(notifier: hidden, child: page()),
      );
      expect(find.text(nb('45 000 ₽')), findsOneWidget);
      hidden.value = true;
      await tester.pumpAndSettle();
      expect(find.text(nb('45 000 ₽')), findsNothing);
      await tester.tap(find.text('90 дней'));
      await tester.pumpAndSettle();
      expect(find.text(nb('135 000 ₽')), findsNothing);
      hidden.value = false;
      await tester.pumpAndSettle();
      expect(find.text(nb('135 000 ₽')), findsOneWidget);
    });

    testWidgets('a payment that waits is posted, and a toast says so', (
      tester,
    ) async {
      final repository = FakeSchedulesRepository()
        ..schedules = [
          ...boardSchedules().where((it) => it.id != 'rent'),
          schedule(
            'rent',
            'Аренда',
            45000,
            boardToday,
            categoryId: 'home',
          ),
        ];
      await pump(tester, repository, page());

      expect(find.text('ЖДЁТ ПОДТВЕРЖДЕНИЯ'), findsOneWidget);
      expect(find.text('Аренда · сегодня'), findsOneWidget);

      await tester.tap(find.text('ПРОВЕСТИ'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(repository.posted, ['rent']);
      expect(
        find.text('Провели «Аренда» · ${nb('−45 000 ₽')}'),
        findsOneWidget,
      );
      await tester.pumpAndSettle(const Duration(seconds: 5));
      expect(find.text('ЖДЁТ ПОДТВЕРЖДЕНИЯ'), findsNothing);
      expect(
        find.text('проведён сегодня · следующий 18 декабря'),
        findsOneWidget,
      );
    });

    testWidgets('a payment that a statement brought today says so at the '
        'top and in its row', (tester) async {
      final repository = FakeSchedulesRepository()
        ..imports = [
          LedgerImport(
            id: 'alfa',
            fileName: 'alfa.xlsx',
            firstDay: CivilDate(2026, 11, 1),
            lastDay: boardToday,
            importedAt: DateTime(2026, 11, 18, 9),
            transactions: 40,
            accountIds: const {'card'},
            format: 'alfa',
          ),
        ]
        ..schedules = [
          ...boardSchedules().where((it) => it.id != 'rent'),
          doneAs(
            schedule(
              'rent',
              'Аренда',
              45000,
              CivilDate(2026, 11, 17),
              categoryId: 'home',
            ),
            ScheduleDone.found,
            at: boardToday,
            importId: 'alfa',
          ),
        ];
      await pump(tester, repository, page());

      expect(find.text('ЖДЁТ ПОДТВЕРЖДЕНИЯ'), findsNothing);
      expect(
        find.text('Нашли «Аренда» в выписке Альфа-Банка'),
        findsOneWidget,
      );
      expect(
        find.text(
          '17 ноября · ${nb('−45 000 ₽')} · '
          'отметили платёж проведённым, копии не будет',
        ),
        findsOneWidget,
      );
      final status = find.text('нашли в выписке · следующий 17 декабря');
      await tester.scrollUntilVisible(
        status,
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(status, findsOneWidget);
    });

    testWidgets('names the advance and shows the salary of a month', (
      tester,
    ) async {
      await pump(tester, halvesRepository(), page());

      expect(find.text('Аванс'), findsOneWidget);
      expect(find.text('20'), findsOneWidget);
      expect(find.text(nb('+120 000 ₽')), findsOneWidget);
      expect(find.text(nb('+60 000 ₽')), findsNWidgets(2));
      expect(
        find.text('аванс 20-го и зарплата 5-го · спросить'),
        findsOneWidget,
      );
      // 29 600 ₽ in the morning and the advance of 60 000 ₽, less 49 949 ₽.
      expect(
        find.textContaining('≈ ${nb('39 651 ₽')} с авансом'),
        findsOneWidget,
      );
    });

    testWidgets('a payment that waits can be skipped', (tester) async {
      final repository = FakeSchedulesRepository()
        ..schedules = [
          schedule('rent', 'Аренда', 45000, boardToday, categoryId: 'home'),
        ];
      await pump(tester, repository, page());

      await tester.tap(find.text('ПРОПУСТИТЬ'));
      await tester.pump();

      expect(repository.skipped, ['rent']);
      expect(
        find.text('Пропустили «Аренда» · спросим 18 декабря'),
        findsOneWidget,
      );
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('shows what came every month, and a tap makes it a payment', (
      tester,
    ) async {
      await pump(
        tester,
        FakeSchedulesRepository()..history = boardFinds(),
        page(),
      );

      expect(find.text('ПОХОЖЕ НА РЕГУЛЯРНЫЕ · 3'), findsOneWidget);
      expect(find.text('12-го · 4 раза подряд'), findsOneWidget);
      expect(find.text(nb('−449 ₽')), findsOneWidget);
      // A bill whose amount changes comes at about what it costs.
      expect(find.text('около 10-го · 3 раза'), findsOneWidget);
      expect(find.text(nb('≈ −6 800 ₽')), findsOneWidget);
      expect(find.text('21-го · 3 раза подряд'), findsOneWidget);
      expect(
        find.text(
          'Повторялись каждый месяц. Нажмите, чтобы добавить, или ✕, если '
          'повтор случайный.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('ЖКУ Москва'));
      expect(made, ['zhku-11']);
    });

    testWidgets('✕ keeps a find away until «Вернуть» brings it back', (
      tester,
    ) async {
      final repository = FakeSchedulesRepository()..history = boardFinds();
      await pump(tester, repository, page());

      await tester.tap(find.bySemanticsLabel('Не регулярный: Облако Mail.ru'));
      await tester.pumpAndSettle();

      expect(find.text('Облако Mail.ru'), findsNothing);
      expect(find.text('ПОХОЖЕ НА РЕГУЛЯРНЫЕ · 2'), findsOneWidget);
      expect(find.text('Не будем предлагать «Облако Mail.ru»'), findsOneWidget);
      expect(repository.dismissed, hasLength(1));

      await tester.tap(find.text('Вернуть'));
      await tester.pumpAndSettle();

      expect(find.text('Облако Mail.ru'), findsOneWidget);
      expect(find.text('ПОХОЖЕ НА РЕГУЛЯРНЫЕ · 3'), findsOneWidget);
      expect(repository.dismissed, isEmpty);
    });

    testWidgets('a find leaves once the form that made it a payment has gone '
        'down, and a toast says so', (tester) async {
      final repository = FakeSchedulesRepository()..history = boardFinds();
      await pump(tester, repository, page());
      // Keep both section counts mounted throughout the sheet transition.
      tester.view.physicalSize = const Size(780, 3200);
      final navigator = tester.state<NavigatorState>(find.byType(Navigator));
      unawaited(
        navigator.push(
          CupertinoSheetRoute<void>(builder: (_) => const SizedBox.expand()),
        ),
      );
      await tester.pumpAndSettle();

      // The form saves the payment made of the latest time.
      repository
        ..schedules = [
          ...repository.schedules,
          Schedule(
            id: 'plus',
            kind: TransactionKind.expense,
            name: 'Яндекс Плюс',
            accountId: 'card',
            amount: rub(449),
            every: ScheduleEvery.month,
            day: 12,
            next: CivilDate(2026, 12, 12),
            onDay: ScheduleOnDay.post,
            reminder: ScheduleReminder.none,
            madeFrom: 'plus-11',
          ),
        ]
        ..changed();
      await tester.pump();
      navigator.pop();
      await tester.pump();
      await tester.pump(BirkaMotion.slow);

      // The find stays while the sheet goes down.
      expect(find.text('ПОХОЖЕ НА РЕГУЛЯРНЫЕ · 3'), findsOneWidget);
      expect(find.text('ВСЕ РЕГУЛЯРНЫЕ · 6'), findsOneWidget);

      await tester.pumpAndSettle();

      expect(find.text('ПОХОЖЕ НА РЕГУЛЯРНЫЕ · 2'), findsOneWidget);
      expect(find.text('ВСЕ РЕГУЛЯРНЫЕ · 7'), findsOneWidget);
      expect(find.text('Добавили в регулярные: «Яндекс Плюс»'), findsOneWidget);
      await tester.pumpAndSettle(const Duration(seconds: 5));
    });

    testWidgets('without payments the finds stand over the empty page', (
      tester,
    ) async {
      await pump(
        tester,
        FakeSchedulesRepository()
          ..schedules = const []
          ..history = boardFinds(),
        page(),
      );

      expect(find.text('НАШЛИ В ВАШИХ ОПЕРАЦИЯХ · 3'), findsOneWidget);
      expect(find.text('Регулярных платежей пока нет'), findsOneWidget);
    });

    testWidgets('without payments it offers to add one', (tester) async {
      await pump(
        tester,
        FakeSchedulesRepository()..schedules = const [],
        page(),
      );

      expect(find.text('Регулярных платежей пока нет'), findsOneWidget);
      await tester.tap(find.text('ДОБАВИТЬ ПЛАТЁЖ'));
      expect(added, 1);
    });
  });

  group('the money until the salary', () {
    final salaries = <String>[];
    var newSalaries = 0;
    var monthStarts = 0;
    Widget page() => PaydayPage(
      onBack: () {},
      onOpenSalary: salaries.add,
      onAddSalary: () => newSalaries++,
      onMonthStart: () => monthStarts++,
    );

    setUp(() {
      salaries.clear();
      newSalaries = 0;
      monthStarts = 0;
    });

    testWidgets('shows the sum in the open', (tester) async {
      await pump(tester, FakeSchedulesRepository(), page());

      expect(find.text('${nb('1 744 ₽')} в день'), findsOneWidget);
      expect(find.text('до зарплаты 5 декабря · 17 дней'), findsOneWidget);
      expect(find.text(nb('89 600 ₽')), findsOneWidget);
      expect(find.text('4 платежа до зарплаты'), findsOneWidget);
      expect(find.text(nb('−49 949 ₽')), findsOneWidget);
      expect(find.text(nb('−10 000 ₽')), findsOneWidget);
      expect(find.text('Остаётся на 17 дней'), findsOneWidget);
      expect(find.text(nb('29 651 ₽')), findsOneWidget);
      expect(find.text('из платежа «Зарплата»'), findsOneWidget);
      expect(find.text('5-е число'), findsOneWidget);

      await tester.tap(find.text('День зарплаты'));
      expect(salaries, ['pay']);
    });

    testWidgets('expands only the deductions in the selected period', (
      tester,
    ) async {
      final cubit = await pump(tester, FakeSchedulesRepository(), page());
      expect(find.text('Аренда'), findsNothing);
      await tester.tap(find.text('4 платежа до зарплаты'));
      await tester.pumpAndSettle();
      expect(find.text('25 ноября'), findsOneWidget);
      expect(find.text(nb('−45 000 ₽')), findsOneWidget);
      expect(find.text('Спортзал'), findsOneWidget);
      await cubit.countUntil(SpendUntil.monthEnd);
      await tester.idle();
      await tester.pump();
      expect(find.text('2 платежа до конца месяца'), findsOneWidget);
      expect(find.text('Аренда'), findsOneWidget);
      expect(find.text('Спортзал'), findsNothing);
      await tester.pumpAndSettle();
      await tester.tap(find.text('2 платежа до конца месяца'));
      await tester.pumpAndSettle();
      expect(find.text('Аренда'), findsNothing);
    });

    testWidgets('changing counted accounts immediately removes their bills', (
      tester,
    ) async {
      final repository = FakeSchedulesRepository(
        schedules: [
          ...boardSchedules(),
          Schedule(
            id: 'bus',
            kind: TransactionKind.expense,
            name: 'Bus fare',
            accountId: 'cash',
            amount: rub(60),
            every: ScheduleEvery.month,
            day: 20,
            next: CivilDate(2026, 11, 20),
            onDay: ScheduleOnDay.ask,
            reminder: ScheduleReminder.none,
          ),
        ],
      );
      final cubit = await pump(tester, repository, page());
      await tester.tap(find.text('5 платежей до зарплаты'));
      await tester.pumpAndSettle();
      expect(find.text('Bus fare'), findsOneWidget);
      await cubit.count('cash', counted: false);
      await tester.idle();
      await tester.pump();
      expect(find.text('4 платежа до зарплаты'), findsOneWidget);
      expect(find.text('Bus fare'), findsNothing);
      expect(find.text('Аренда'), findsOneWidget);
      await tester.pumpAndSettle();
    });

    testWidgets('says what becomes of the money at the usual pace', (
      tester,
    ) async {
      final repository = FakeSchedulesRepository()..history = usualDays(2100);
      await pump(tester, repository, page());

      expect(find.text('ЕСЛИ ТРАТИТЬ КАК ОБЫЧНО'), findsOneWidget);
      expect(find.text('Деньги кончатся 2 декабря'), findsOneWidget);
      expect(
        find.text(
          'Обычно вы тратите ≈ ${nb('2 100 ₽')} в день, а можно '
          '${nb('1 744 ₽')}. К 5 декабря не хватит ≈ ${nb('6 000 ₽')}.',
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(RegExp(r'^Деньги кончатся 2 декабря\. ')),
        findsOneWidget,
      );
      expect(find.text('сегодня'), findsOneWidget);
      expect(find.text('5 дек · зарплата'), findsOneWidget);
      expect(find.text('по плану: ${nb('1 744 ₽')} в день'), findsOneWidget);

      // A slower pace lasts until the salary.
      repository
        ..history = usualDays(1500)
        ..changed();
      await tester.pumpAndSettle();

      expect(find.text('Хватит до зарплаты'), findsOneWidget);
      expect(
        find.text(
          'Обычно вы тратите ≈ ${nb('1 500 ₽')} в день: к 5 декабря '
          'останется ≈ ${nb('4 200 ₽')}.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('says nothing of the usual pace on a young ledger', (
      tester,
    ) async {
      await pump(
        tester,
        FakeSchedulesRepository()..history = usualDays(2100, days: 10),
        page(),
      );

      expect(find.text('ЕСЛИ ТРАТИТЬ КАК ОБЫЧНО'), findsNothing);
    });

    testWidgets('takes the advance of the salary in the open', (
      tester,
    ) async {
      await pump(tester, halvesRepository(), page());

      expect(find.text('${nb('1 744 ₽')} в день'), findsOneWidget);
      expect(find.text('до зарплаты 5 декабря · 17 дней'), findsOneWidget);
      expect(find.text(nb('29 600 ₽')), findsOneWidget);
      expect(find.text('Аванс 20 ноября'), findsOneWidget);
      expect(find.text(nb('+60 000 ₽')), findsOneWidget);
      expect(find.text(nb('29 651 ₽')), findsOneWidget);
      expect(
        find.text(
          'До аванса 20 ноября хватает: ${nb('19 600 ₽')} на 2 дня',
        ),
        findsOneWidget,
      );
      expect(find.text('Аванс и зарплата'), findsOneWidget);
      expect(find.text('20-го и 5-го'), findsOneWidget);
    });

    testWidgets('counts other accounts and until the end of the month', (
      tester,
    ) async {
      final repository = FakeSchedulesRepository();
      await pump(tester, repository, page());

      // Wise is in another currency, so its switch does not move.
      final switches = tester.widgetList<Switch>(find.byType(Switch)).toList();
      expect(switches.map((it) => it.value), [true, true, false, false]);
      expect(switches.last.onChanged, isNull);
      expect(find.text('другая валюта, пока не считаем'), findsOneWidget);

      await tester.tap(find.byType(Switch).at(1));
      await tester.pumpAndSettle();
      expect(repository.settings.accounts, {'card'});

      await tester.tap(find.text('Конца месяца'));
      await tester.pumpAndSettle();
      expect(repository.settings.until, SpendUntil.monthEnd);
      expect(find.text('День зарплаты'), findsNothing);
    });

    testWidgets('asks when the months start, and offers the payday', (
      tester,
    ) async {
      const hint =
          'Зарплата приходит 5-го: месяц можно начинать с этого дня, тогда '
          'ноябрь — с 5 ноября по 4 декабря.';
      final repository = FakeSchedulesRepository();
      await pump(tester, repository, page());
      await tester.scrollUntilVisible(
        find.text(hint),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();

      expect(find.text('Начало месяца'), findsOneWidget);
      expect(find.text('для обзора и отчётов'), findsOneWidget);
      expect(find.text('1 число'), findsOneWidget);
      await tester.tap(find.text('Начало месяца'));
      expect(monthStarts, 1);

      // Once the months start on the payday, the hint has nothing to offer.
      repository
        ..monthStart = 5
        ..changed();
      await tester.pumpAndSettle();
      expect(find.text('5 число'), findsOneWidget);
      expect(find.text(hint), findsNothing);
    });

    testWidgets('offers to add a salary when no income brings one', (
      tester,
    ) async {
      final repository = FakeSchedulesRepository()
        ..schedules = [
          for (final it in boardSchedules())
            if (it.kind != TransactionKind.income) it,
        ];
      await pump(tester, repository, page());

      expect(find.text('Сколько можно тратить в день?'), findsOneWidget);
      await tester.tap(find.text('добавьте регулярное поступление'));
      expect(newSalaries, 1);
    });
  });
}
