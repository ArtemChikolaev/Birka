import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:ledger/ledger.dart';
import 'package:meta/meta.dart';
import 'package:money/money.dart';
import 'package:schedules_common/src/domain/payday_settings.dart';
import 'package:schedules_common/src/domain/repeat_finds.dart';
import 'package:schedules_common/src/domain/schedules_repository.dart';
import 'package:schedules_common/src/domain/spending_plan.dart';
import 'package:schedules_common/src/domain/usual_pace.dart';

/// An account that the money of the days can count. It is locked when it is
/// in another currency than the totals, which the plan cannot add up yet.
typedef CountedAccount = ({
  AccountBalance row,
  bool counted,
  bool locked,
});

/// Rolling windows for the regular payment calendar, including today.
enum ScheduleWindow {
  /// Seven civil days.
  week(7),

  /// The default thirty civil days.
  month(30),

  /// Ninety civil days.
  quarter(90)
  ;

  const ScheduleWindow(this.days);

  /// Number of days shown, including the first and last.
  final int days;

  /// The last day visible when the calendar starts [today].
  CivilDate endFrom(CivilDate today) => today.addDays(days - 1);
}

/// How many upcoming occurrences the calendar reveals at a time.
const scheduleCalendarPageSize = 20;

/// Everything the regular payments show, as it is now.
@immutable
final class SchedulesView {
  /// Creates the view of [schedules] on [today].
  SchedulesView({
    required this.today,
    required this.schedules,
    required this.accounts,
    required this.categories,
    required this.base,
    required this.settings,
    required this.todays,
    this.imports = const [],
    this.monthStart = 1,
    this.history = const [],
    this.dismissed = const {},
  });

  /// The day it shows.
  final CivilDate today;

  /// The regular payments, the nearest first.
  final List<Schedule> schedules;

  /// The accounts, archived ones included.
  final List<AccountBalance> accounts;

  /// The categories of both kinds by their ids.
  final Map<String, Category> categories;

  /// The currency of the totals: the picked one, or that of the first
  /// account. `null` without accounts.
  final Currency? base;

  /// How this device counts the money of the days.
  final PaydaySettings settings;

  /// The transactions of today.
  final List<Transaction> todays;

  /// The imports whose transactions the ledger holds.
  final List<LedgerImport> imports;

  /// The day of the calendar that the months start on (ADR 0024).
  final int monthStart;

  /// The transactions of the last half year, for the operations that came
  /// every month.
  final List<Transaction> history;

  /// The keys of the finds that the person dismissed.
  final Set<String> dismissed;

  /// The operations that came every month and have no payment yet, the most
  /// months first (ADR 0023, point 23).
  late final List<RepeatFind> finds = findRepeats(
    history,
    today: today,
    schedules: schedules,
    dismissed: dismissed,
  );

  /// The accounts by their ids.
  late final Map<String, Account> accountsById = {
    for (final row in accounts) row.account.id: row.account,
  };

  /// Accounts used by any rule, even outside the selected window.
  late final Map<String, Account> calendarAccounts = () {
    final ids = {
      for (final schedule in schedules) ...[
        schedule.accountId,
        ?schedule.toAccountId,
      ],
    };
    return {
      for (final account in accountsById.values)
        if (ids.contains(account.id)) account.id: account,
    };
  }();

  /// The payments that a statement brought today, with the import of the
  /// statement when the ledger still lists it.
  late final List<({Schedule schedule, LedgerImport? import})> found = () {
    final byId = {for (final import in imports) import.id: import};
    return [
      for (final schedule in schedules)
        if (schedule.last case ScheduleLast(
          done: ScheduleDone.found,
          :final importId,
        ) when doneToday(schedule))
          (schedule: schedule, import: byId[importId]),
    ];
  }();

  /// Whether something was done to [schedule] today, so that its line says
  /// what rather than how often it comes.
  bool doneToday(Schedule schedule) => switch (schedule.last) {
    final last? => CivilDate.of(last.at.toLocal()) == today,
    null => false,
  };

  /// The payments that wait for the person: those that ask, whose day has
  /// come.
  late final List<Schedule> waiting = [
    for (final schedule in schedules)
      if (schedule.onDay == ScheduleOnDay.ask && schedule.isDue(today))
        schedule,
  ];

  /// The times of the next 30 days, today included, apart from those that
  /// wait, the earliest first.
  late final List<Occurrence> ahead = _occurrences(ScheduleWindow.month);
  late final List<Occurrence> _quarter = _occurrences(ScheduleWindow.quarter);
  late final List<Occurrence> _week = _occurrences(ScheduleWindow.week);

  /// The selected window, independent of the overview and payday plan.
  List<Occurrence> calendar(ScheduleWindow window) => switch (window) {
    ScheduleWindow.week => _week,
    ScheduleWindow.month => ahead,
    ScheduleWindow.quarter => _quarter,
  };

  List<Occurrence> _occurrences(ScheduleWindow window) {
    final end = window.endFrom(today);
    final waits = {for (final schedule in waiting) schedule.id};
    return [
      for (final schedule in schedules)
        for (final on in schedule.timesUntil(end))
          if (on.compareTo(today) >= 0 &&
              !(waits.contains(schedule.id) && on == schedule.next))
            (schedule: schedule, on: on),
    ]..sort((a, b) {
      final day = a.on.compareTo(b.on);
      return day != 0 ? day : a.schedule.id.compareTo(b.schedule.id);
    });
  }

  /// The nearest times from today on, the ones that wait first.
  late final List<Occurrence> upcoming = [
    for (final schedule in waiting) (schedule: schedule, on: schedule.next),
    ...ahead,
  ];

  /// Every regular payment: the incomes first, then the nearest first.
  late final List<Schedule> all = [
    ...schedules.where((it) => it.kind == TransactionKind.income),
    ...schedules.where((it) => it.kind != TransactionKind.income),
  ];

  /// The accounts that the money of the days can count, archived ones left
  /// out, the counted ones marked.
  late final List<CountedAccount> countable = [
    for (final row in accounts)
      if (!row.account.archived)
        (
          row: row,
          counted: row.account.currency == base && _counts(row.account),
          locked: row.account.currency != base,
        ),
  ];

  /// The accounts that the money of the days counts.
  late final List<AccountBalance> counted = [
    for (final it in countable)
      if (it.counted) it.row,
  ];

  /// How much can be spent each day, or `null` without accounts or when it
  /// counts until a salary that no regular income brings.
  late final SpendingPlan? plan = switch (base) {
    final base? => SpendingPlan.of(
      today: today,
      until: settings.until,
      currency: base,
      schedules: schedules,
      counted: counted,
      todays: todays,
      aside: Money(settings.asideMinor, base),
      monthStart: monthStart,
    ),
    null => null,
  };

  /// What the counted accounts spend a day as usual, or `null` while the
  /// ledger is too young to tell (ADR 0023, point 24).
  late final Money? usual = switch (base) {
    final base? => usualPace(
      history,
      today: today,
      counted: {for (final row in counted) row.account.id},
      schedules: schedules,
      currency: base,
    ),
    null => null,
  };

  /// What becomes of the money of the days at the [usual] pace, or `null`
  /// without a plan or a pace.
  late final SpendingForecast? forecast = switch ((plan, usual)) {
    (final plan?, final usual?) => SpendingForecast(plan, usual),
    _ => null,
  };

  /// The regular income that brings the next salary to a counted account, its
  /// advance aside.
  late final Schedule? salary = () {
    final ids = {for (final row in counted) row.account.id};
    Schedule? found;
    CivilDate? first;
    for (final schedule in schedules) {
      if (schedule.kind != TransactionKind.income ||
          !ids.contains(schedule.accountId)) {
        continue;
      }
      var time = schedule.next;
      while (time.compareTo(today) <= 0 || schedule.isAdvance(time)) {
        time = schedule.after(time);
      }
      if (first == null || time.compareTo(first) < 0) {
        first = time;
        found = schedule;
      }
    }
    return found;
  }();

  bool _counts(Account account) => switch (settings.accounts) {
    final ids? => ids.contains(account.id),
    null =>
      account.type == AccountType.debit || account.type == AccountType.cash,
  };
}

/// The currency of the totals: the [picked] one, or that of the first of
/// the [accounts] that is not archived. `null` without such an account.
Currency? totalsCurrency(Currency? picked, List<AccountBalance> accounts) =>
    picked ??
    accounts
        .where((row) => !row.account.archived)
        .firstOrNull
        ?.account
        .currency;

/// What the regular payments show.
@immutable
sealed class SchedulesState {
  const SchedulesState();
}

/// The first read has not come back yet.
final class SchedulesLoading extends SchedulesState {
  /// Creates the state.
  const SchedulesLoading();
}

/// The regular payments are here.
final class SchedulesLoaded extends SchedulesState {
  /// Creates the state with [view].
  const SchedulesLoaded(
    this.view, {
    this.window = ScheduleWindow.month,
    this.calendarKind,
    this.calendarAccountId,
    this.directoryQuery = '',
    this.visibleCount = scheduleCalendarPageSize,
  });

  /// The selected period on the regular payments page.
  final ScheduleWindow window;

  /// Search text for the directory only, retained across ledger updates.
  final String directoryQuery;

  /// The selected payment kind, or null for all payments.
  final TransactionKind? calendarKind;

  /// An account on either side of a payment, or null for all accounts.
  final String? calendarAccountId;

  /// Keep the reset option available if only the selected account remains.
  bool get showCalendarAccounts =>
      calendarAccountId != null || view.calendarAccounts.length > 1;

  Iterable<Occurrence> get _matches {
    final dates = view.calendar(window);
    final account = calendarAccountId;
    if (calendarKind == null && account == null) return dates;
    return dates.where((it) {
      final schedule = it.schedule;
      return (calendarKind == null || schedule.kind == calendarKind) &&
          (account == null ||
              schedule.accountId == account ||
              schedule.toAccountId == account);
    });
  }

  /// How many occurrences may currently be shown.
  final int visibleCount;

  /// The visible rows of the selected calendar.
  Iterable<Occurrence> get visibleOccurrences => _matches.take(visibleCount);

  /// Sum the whole window before pagination. Each transfer contributes once.
  Map<TransactionKind, List<Money>> get calendarTotals {
    final amounts = <TransactionKind, List<Money>>{};
    for (final occurrence in _matches) {
      final schedule = occurrence.schedule;
      (amounts[schedule.kind] ??= []).add(schedule.amountOn(occurrence.on));
    }
    return {
      for (final kind in const [
        TransactionKind.expense,
        TransactionKind.income,
        TransactionKind.transfer,
      ])
        if (amounts[kind] case final values?) kind: sumByCurrency(values),
    };
  }

  /// Whether more dates can be revealed without changing the period.
  bool get hasMore => _matches.skip(visibleCount).isNotEmpty;

  /// What they show.
  final SchedulesView view;
}

/// The regular payments could not be read.
final class SchedulesFailed extends SchedulesState {
  /// Creates the state.
  const SchedulesFailed();
}

/// Follows the regular payments, the accounts they count and the settings of
/// the money of the days, for the list of payments, the card of the overview
/// and the page of the money until the salary (ADR 0023).
class SchedulesCubit extends Cubit<SchedulesState> {
  /// Creates the cubit and starts to follow [_repository].
  SchedulesCubit(this._repository) : super(const SchedulesLoading()) {
    _follow();
  }

  final SchedulesRepository _repository;
  List<StreamSubscription<void>> _subscriptions = const [];

  CivilDate? _today;
  List<Schedule>? _schedules;
  List<AccountBalance>? _accounts;
  List<Category>? _expenses;
  List<Category>? _incomes;
  (Currency?,)? _base;
  PaydaySettings? _settings;
  List<Transaction>? _todays;
  List<LedgerImport>? _imports;
  int? _monthStart;
  List<Transaction>? _history;
  Set<String>? _dismissed;

  ScheduleWindow _window = ScheduleWindow.month;
  TransactionKind? _calendarKind;
  String? _calendarAccountId;
  String _directoryQuery = '';
  int _visibleCount = scheduleCalendarPageSize;

  /// Selects a calendar period and starts it on the first page.
  void selectWindow(ScheduleWindow window) {
    final current = state;
    if (current is! SchedulesLoaded || window == _window) return;
    _window = window;
    _visibleCount = scheduleCalendarPageSize;
    _emitView(current.view);
  }

  /// Narrows dates and totals together, keeping the selected period.
  void selectCalendarKind(TransactionKind? kind) {
    final current = state;
    if (current is! SchedulesLoaded || kind == _calendarKind) return;
    _calendarKind = kind;
    _visibleCount = scheduleCalendarPageSize;
    _emitView(current.view);
  }

  /// Keep the period, kind and directory search while changing accounts.
  void selectCalendarAccount(String? id) {
    final current = state;
    if (current is! SchedulesLoaded || id == _calendarAccountId) return;
    if (id != null && !current.view.calendarAccounts.containsKey(id)) return;
    _calendarAccountId = id;
    _visibleCount = scheduleCalendarPageSize;
    _emitView(current.view);
  }

  /// Search all regular payments without resetting the calendar.
  void searchDirectory(String query) {
    final current = state;
    if (current is! SchedulesLoaded || query == _directoryQuery) return;
    _directoryQuery = query;
    _emitView(current.view);
  }

  /// Reveals the next page of the selected calendar.
  void showMoreOccurrences() {
    final current = state;
    if (current is! SchedulesLoaded || !current.hasMore) return;
    _visibleCount += scheduleCalendarPageSize;
    _emitView(current.view);
  }

  void _emitView(SchedulesView view) {
    if (_calendarAccountId != null &&
        !view.calendarAccounts.containsKey(_calendarAccountId)) {
      _calendarAccountId = null;
      _visibleCount = scheduleCalendarPageSize;
    }
    emit(
      SchedulesLoaded(
        view,
        window: _window,
        calendarKind: _calendarKind,
        calendarAccountId: _calendarAccountId,
        directoryQuery: _directoryQuery,
        visibleCount: _visibleCount,
      ),
    );
  }

  /// Reads everything again after a failure.
  Future<void> retry() async {
    final cancelled = _cancel();
    emit(const SchedulesLoading());
    _follow();
    await cancelled;
  }

  /// Catches up with the calendar after a night in the background, since
  /// the money of the day, the payments that wait and the payment calendar all
  /// start today. What it shows stays until the new day comes in.
  Future<void> calendarChecked() async {
    if (_repository.today() == _today) return;
    final cancelled = _cancel();
    _follow();
    await cancelled;
  }

  /// Records the next time of [schedule], for [amount] when it differs.
  Future<void> post(Schedule schedule, {Money? amount}) =>
      _repository.post(schedule.id, amount: amount);

  /// Moves [schedule] on to its time after the next one.
  Future<void> skip(Schedule schedule) => _repository.skip(schedule.id);

  /// Counts the money of the days [until] the salary or the end of the month.
  Future<void> countUntil(SpendUntil until) =>
      _saveSettings((settings) => settings.copyWith(until: until));

  /// Counts account [id] in the money of the days, or stops counting it.
  Future<void> count(String id, {required bool counted}) {
    final view = _view();
    if (view == null) return Future.value();
    final ids = {
      for (final it in view.countable)
        if (it.counted) it.row.account.id,
    };
    counted ? ids.add(id) : ids.remove(id);
    return _saveSettings((settings) => settings.copyWith(accounts: ids));
  }

  /// Keeps [find] from coming back.
  Future<void> dismiss(RepeatFind find) => _repository.dismissFind(find.key);

  /// Lets the find of [key] come back, as «Вернуть» does after a dismissal.
  Future<void> restore(String key) =>
      _repository.dismissFind(key, dismissed: false);

  /// Keeps [amount] aside from the money of the days.
  Future<void> keepAside(Money amount) => _saveSettings(
    (settings) => settings.copyWith(asideMinor: amount.minorUnits),
  );

  Future<void> _saveSettings(
    PaydaySettings Function(PaydaySettings settings) change,
  ) {
    final settings = _settings;
    if (settings == null) return Future.value();
    return _repository.saveSettings(change(settings));
  }

  void _follow() {
    void failed(Object _) => emit(const SchedulesFailed());
    final today = _repository.today();
    _today = today;
    _schedules = null;
    _accounts = null;
    _expenses = null;
    _incomes = null;
    _base = null;
    _settings = null;
    _todays = null;
    _imports = null;
    _monthStart = null;
    _history = null;
    _dismissed = null;
    _subscriptions = [
      _repository.watchSchedules().listen((schedules) {
        _schedules = schedules;
        _show();
      }, onError: failed),
      _repository.watchAccounts().listen((accounts) {
        _accounts = accounts;
        _show();
      }, onError: failed),
      _repository.watchCategories(CategoryKind.expense).listen((categories) {
        _expenses = categories;
        _show();
      }, onError: failed),
      _repository.watchCategories(CategoryKind.income).listen((categories) {
        _incomes = categories;
        _show();
      }, onError: failed),
      _repository.watchBaseCurrency().listen((base) {
        _base = (base,);
        _show();
      }, onError: failed),
      _repository.watchSettings().listen((settings) {
        _settings = settings;
        _show();
      }, onError: failed),
      _repository.watchDay(today).listen((todays) {
        _todays = todays;
        _show();
      }, onError: failed),
      _repository.watchImports().listen((imports) {
        _imports = imports;
        _show();
      }, onError: failed),
      _repository.watchMonthStart().listen((day) {
        _monthStart = day;
        _show();
      }, onError: failed),
      _repository.watchHistory(today.addMonths(-repeatHistoryMonths)).listen((
        history,
      ) {
        _history = history;
        _show();
      }, onError: failed),
      _repository.watchDismissedFinds().listen((keys) {
        _dismissed = keys;
        _show();
      }, onError: failed),
    ];
  }

  SchedulesView? _view() => switch (state) {
    SchedulesLoaded(:final view) => view,
    _ => null,
  };

  void _show() {
    if ((
          _today,
          _schedules,
          _accounts,
          _expenses,
          _incomes,
          _base,
          _settings,
          _todays,
          _imports,
          _monthStart,
          _history,
          _dismissed,
        )
        case (
          final today?,
          final schedules?,
          final accounts?,
          final expenses?,
          final incomes?,
          (final picked,)?,
          final settings?,
          final todays?,
          final imports?,
          final monthStart?,
          final history?,
          final dismissed?,
        )) {
      _emitView(
        SchedulesView(
          today: today,
          schedules: schedules,
          accounts: accounts,
          categories: {
            for (final category in [...expenses, ...incomes])
              category.id: category,
          },
          base: totalsCurrency(picked, accounts),
          settings: settings,
          todays: todays,
          imports: imports,
          monthStart: monthStart,
          history: history,
          dismissed: dismissed,
        ),
      );
    }
  }

  Future<void> _cancel() =>
      Future.wait(_subscriptions.map((subscription) => subscription.cancel()));

  @override
  Future<void> close() async {
    await _cancel();
    return super.close();
  }
}
