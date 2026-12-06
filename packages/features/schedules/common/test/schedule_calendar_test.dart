import 'package:ledger/ledger.dart';
import 'package:money/money.dart';
import 'package:schedules_common/schedules_common.dart';
import 'package:schedules_common/testing.dart';
import 'package:test/test.dart';

void main() {
  SchedulesView viewOn(CivilDate today, List<Schedule> schedules) =>
      SchedulesView(
        today: today,
        schedules: schedules,
        accounts: const [],
        categories: const {},
        base: null,
        settings: const PaydaySettings(),
        todays: const [],
      );

  test('windows include both civil bounds across New Year in stable order', () {
    final today = CivilDate(2026, 12, 29);
    final view = viewOn(today, [
      for (final offset in [90, 89, 30, 29, 7, 6, 0])
        schedule(
          'bill-$offset',
          'Annual bill',
          10,
          today.addDays(offset),
          every: ScheduleEvery.year,
          onDay: ScheduleOnDay.post,
        ),
      schedule(
        'another',
        'Annual bill',
        10,
        today.addDays(6),
        every: ScheduleEvery.year,
      ),
    ]);
    List<String> ids(ScheduleWindow window) => [
      for (final it in view.calendar(window)) it.schedule.id,
    ];
    expect(ids(ScheduleWindow.week), ['bill-0', 'another', 'bill-6']);
    expect(ids(ScheduleWindow.month), [
      ...ids(ScheduleWindow.week),
      'bill-7',
      'bill-29',
    ]);
    expect(ids(ScheduleWindow.quarter), [
      ...ids(ScheduleWindow.month),
      'bill-30',
      'bill-89',
    ]);
    expect(view.ahead, view.calendar(ScheduleWindow.month));
  });

  test(
    'waiting is separate and month-end and advance dates follow the schedule',
    () {
      final today = CivilDate(2027, 1, 31);
      final salary = halvesRepository().schedules.singleWhere(
        (s) => s.id == 'pay',
      );
      final view = viewOn(today, [
        schedule('rent', 'Rent', 50, today),
        salary.movedTo(CivilDate(2027, 2, 5)),
      ]);
      final rows = view.calendar(ScheduleWindow.quarter);
      expect(view.waiting.map((s) => s.id), ['rent']);
      expect(rows.where((r) => r.schedule.id == 'rent').map((r) => r.on), [
        CivilDate(2027, 2, 28),
        CivilDate(2027, 3, 31),
        CivilDate(2027, 4, 30),
      ]);
      expect(rows.where((r) => r.schedule.id == 'pay').map((r) => r.on), [
        for (final month in [2, 3, 4]) ...[
          CivilDate(2027, month, 5),
          CivilDate(2027, month, 20),
        ],
      ]);
    },
  );
  test('totals follow actual dates, currencies and both salary amounts', () {
    final today = CivilDate(2026, 12, 1);
    Schedule payment(
      String id,
      TransactionKind kind,
      Money amount, {
      Money? advance,
    }) => Schedule(
      id: id,
      name: id,
      kind: kind,
      amount: amount,
      accountId: 'card',
      toAccountId: kind == TransactionKind.transfer ? 'savings' : null,
      every: ScheduleEvery.month,
      day: 5,
      next: CivilDate(2026, 12, 5),
      advanceDay: advance == null ? null : 20,
      advanceAmount: advance,
      onDay: ScheduleOnDay.ask,
      reminder: ScheduleReminder.onDay,
    );
    final dollars = Money(525, Currency.usd);
    final view = viewOn(today, [
      schedule('waiting', 'Waiting', 99, today),
      payment('rent', TransactionKind.expense, rub(10)),
      payment('cloud', TransactionKind.expense, dollars),
      payment('salary', TransactionKind.income, rub(50), advance: rub(12)),
      payment('save', TransactionKind.transfer, rub(7)),
    ]);
    final week = SchedulesLoaded(view, window: ScheduleWindow.week);
    expect(week.calendarTotals, {
      TransactionKind.expense: [dollars, rub(10)],
      TransactionKind.income: [rub(50)],
      TransactionKind.transfer: [rub(7)],
    });
    final month = SchedulesLoaded(view);
    expect(month.calendarTotals[TransactionKind.income], [rub(62)]);
    expect(month.calendarTotals[TransactionKind.expense], [dollars, rub(10)]);

    final income = SchedulesLoaded(
      view,
      calendarKind: TransactionKind.income,
      visibleCount: 1,
    );
    expect(income.visibleOccurrences.single.schedule.id, 'salary');
    expect(income.hasMore, isTrue);
    expect(income.calendarTotals, {
      TransactionKind.income: [rub(62)],
    });
    final transfers = SchedulesLoaded(
      view,
      calendarKind: TransactionKind.transfer,
      visibleCount: 1,
    );
    expect(transfers.visibleOccurrences.single.schedule.id, 'save');
    expect(transfers.hasMore, isFalse);
    expect(transfers.calendarTotals, {
      TransactionKind.transfer: [rub(7)],
    });
  });

  test(
    'account matches either transfer end before totals and pagination',
    () async {
      final transfer = savingsTransfer(boardToday.addDays(1));
      final bills = [
        for (var i = 0; i < 21; i++)
          schedule('bill-$i', 'Bill', 10, boardToday.addDays(1)),
      ];
      final repository = FakeSchedulesRepository(
        schedules: [...bills, transfer],
      );
      final cubit = SchedulesCubit(repository);
      addTearDown(cubit.close);
      await cubit.stream.firstWhere((s) => s is SchedulesLoaded);
      SchedulesLoaded state() => cubit.state as SchedulesLoaded;
      cubit
        ..selectWindow(ScheduleWindow.week)
        ..searchDirectory('Bill')
        ..selectCalendarAccount('card')
        ..showMoreOccurrences();
      expect(state().visibleOccurrences, hasLength(22));
      expect(state().calendarTotals[TransactionKind.transfer], [rub(100)]);
      expect(calendarAccountLabels(state().view).keys, [
        null,
        'card',
        'savings',
      ]);
      cubit.selectCalendarAccount('savings');
      expect(state().visibleCount, scheduleCalendarPageSize);
      expect(state().visibleOccurrences.single.schedule, transfer);
      expect(state().hasMore, isFalse);
      expect(state().calendarTotals, {
        TransactionKind.transfer: [rub(100)],
      });
      expect(state().directory, hasLength(21));
      cubit.selectCalendarKind(TransactionKind.expense);
      expect(state().visibleOccurrences, isEmpty);
      expect(state().calendarTotals, isEmpty);
      expect(state().calendarAccountId, 'savings');

      final updated = cubit.stream.firstWhere(
        (s) => s is SchedulesLoaded && !s.view.all.contains(transfer),
      );
      repository
        ..schedules = bills
        ..changed();
      await updated;
      expect(state().calendarAccountId, isNull);
      expect(state().showCalendarAccounts, isFalse);
      expect(state().window, ScheduleWindow.week);
      expect(state().calendarKind, TransactionKind.expense);
      expect(state().hasMore, isTrue);
      expect(state().calendarTotals, {
        TransactionKind.expense: [rub(210)],
      });
    },
  );

  test('the full window is counted before pagination and safely capped', () {
    final view = viewOn(boardToday, [
      for (var i = 0; i < 21; i++)
        schedule('bill-$i', 'Bill', 5000000000000, boardToday.addDays(1)),
    ]);
    final state = SchedulesLoaded(view);
    expect(state.hasMore, isTrue);
    expect(state.calendarTotals[TransactionKind.expense], [
      Money(Money.maxMinorUnits, Currency.rub),
    ]);
  });

  test(
    'midnight keeps both filters and the number of revealed dates',
    () async {
      final repository = FakeSchedulesRepository(
        schedules: [
          for (final id in ['a', 'b', 'c'])
            schedule(
              id,
              id,
              10,
              boardToday.addDays(1),
              every: ScheduleEvery.week,
            ),
        ],
      );
      final cubit = SchedulesCubit(repository);
      addTearDown(cubit.close);
      await cubit.stream.firstWhere((s) => s is SchedulesLoaded);
      cubit
        ..selectCalendarKind(TransactionKind.expense)
        ..selectWindow(ScheduleWindow.quarter)
        ..showMoreOccurrences();
      repository.day = boardToday.addDays(1);
      final updated = cubit.stream.firstWhere(
        (s) => s is SchedulesLoaded && s.view.today == repository.day,
      );
      await cubit.calendarChecked();
      final state = await updated as SchedulesLoaded;
      expect(state.window, ScheduleWindow.quarter);
      expect(state.calendarKind, TransactionKind.expense);
      expect(state.visibleCount, 40);
      expect(state.view.waiting, hasLength(3));
      expect(state.visibleOccurrences.first.on, repository.day.addDays(7));
    },
  );
}
