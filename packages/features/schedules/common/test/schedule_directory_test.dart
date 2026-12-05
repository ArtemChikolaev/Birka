import 'package:ledger/ledger.dart';
import 'package:schedules_common/schedules_common.dart';
import 'package:schedules_common/testing.dart';
import 'package:test/test.dart';

void main() {
  test(
    'words span fields in any order and clearing restores the directory',
    () async {
      final repository = FakeSchedulesRepository();
      final cubit = SchedulesCubit(repository);
      addTearDown(cubit.close);
      await cubit.stream.firstWhere((s) => s is SchedulesLoaded);
      SchedulesLoaded state() => cubit.state as SchedulesLoaded;
      final all = state().view.all;
      cubit.selectWindow(ScheduleWindow.week);
      final totals = state().calendarTotals;

      cubit.searchDirectory('  КАРТ   дом  ');
      expect(state().directory, all.where((s) => s.categoryId == 'home'));
      expect(state().directory, hasLength(2));
      cubit.searchDirectory('авто');
      expect(state().directory.single.id, 'car');
      expect(state().calendarTotals, totals);
      expect(state().window, ScheduleWindow.week);
      cubit.searchDirectory('   ');
      expect(state().searching, isFalse);
      expect(state().directory, all);
    },
  );

  test(
    'both transfer accounts match and live changes keep the query',
    () async {
      final transfer = Schedule(
        id: 'save',
        name: 'На счёт',
        kind: TransactionKind.transfer,
        accountId: 'card',
        toAccountId: 'savings',
        amount: rub(100),
        every: ScheduleEvery.month,
        day: boardToday.day,
        next: boardToday,
        onDay: ScheduleOnDay.ask,
        reminder: ScheduleReminder.none,
      );
      final repository = FakeSchedulesRepository(
        schedules: [transfer, ...boardSchedules()],
      );
      final cubit = SchedulesCubit(repository);
      addTearDown(cubit.close);
      await cubit.stream.firstWhere((s) => s is SchedulesLoaded);
      const query = 'накоп КАРТА счет';
      cubit.searchDirectory(query);
      expect((cubit.state as SchedulesLoaded).directory.single, transfer);
      final updated = cubit.stream
          .where((s) => s is SchedulesLoaded && !s.view.all.contains(transfer))
          .first;
      repository
        ..schedules = boardSchedules()
        ..changed();
      final state = await updated as SchedulesLoaded;
      expect(state.directoryQuery, query);
      expect(state.directory, isEmpty);
    },
  );
}
