import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/ordo/dates.dart';
import 'package:mybrev_flutter/services/hive_service.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';

/// Until the next explicit close, every civil day from [from] has work.
/// Only this lower bound, a local minute and an opaque token leave the store.
typedef ReadingAlarm = ({String token, String from, int minute});

abstract interface class ReadingNotifications {
  Future<bool> allowed({required bool request});
  Future<void> replace(List<ReadingAlarm> alarms);
  Future<void> listen(ValueChanged<String>? onTap);
}

final class LocalReadingNotifications implements ReadingNotifications {
  static const _channel = MethodChannel('mybrev/reading-reminders');

  @override
  Future<bool> allowed({required bool request}) async =>
      await _channel.invokeMethod<bool>('allowed', request) ?? false;

  @override
  Future<void> replace(List<ReadingAlarm> alarms) =>
      _channel.invokeMethod<void>('replace', [
        for (final a in alarms)
          {'token': a.token, 'from': a.from, 'minute': a.minute},
      ]);

  @override
  Future<void> listen(ValueChanged<String>? onTap) async {
    if (onTap == null) {
      _channel.setMethodCallHandler(null);
      return;
    }
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'tap' && call.arguments is String) {
        onTap(call.arguments as String);
      }
    });
    final initial = await _channel.invokeMethod<String>('ready');
    if (initial != null) onTap(initial);
  }
}

final readingNotificationsProvider = Provider<ReadingNotifications>(
  (_) => LocalReadingNotifications(),
);

final planRemindersProvider = ChangeNotifierProvider<PlanReminders>(
  (ref) => PlanReminders(ref, ref.watch(readingNotificationsProvider)),
);

/// Never serialize the session or its journal into route restoration data.
class ReadingDestination {
  const ReadingDestination(this.session, this.dayId);
  final BiblePlanSession session;
  final String dayId;
  Object? toJson() => null;
}

enum ReminderProblem { denied, unavailable }

class PlanReminders extends ChangeNotifier {
  PlanReminders(this._ref, this._gateway);
  final Ref _ref;
  final ReadingNotifications _gateway;
  // Only an opt-in bit in ordinary preferences. Keep private storage lazy.
  static const _key = '${projectPrefix}readingReminders';
  static const _prefix = '${projectPrefix}reading.';
  StreamSubscription<BiblePlanChange>? _subscription;
  BiblePlanStore? _store;
  Future<void> _tail = Future.value();
  bool _disposed = false;
  Set<String> _due = {};
  int get count => _due.length;
  ReminderProblem? problem;

  Future<void> start(ValueChanged<ReadingDestination> open) async {
    try {
      await _gateway.listen((token) async {
        final target = await resolve(token);
        if (!_disposed && target != null) open(target);
      });
    } on Exception {
      // The reading UI remains usable without the native channel.
    }
    if (!_disposed) await refresh();
  }

  Future<BiblePlanStore> _attach() async {
    final store = await _ref.read(biblePlanStoreProvider.future);
    if (_disposed) {
      throw const BiblePlanStoreException(BiblePlanStoreError.unavailable);
    }
    if (store != _store) {
      unawaited(_subscription?.cancel());
      _store = store;
      _subscription = store.changes.listen((event) {
        if (event.kind != BiblePlanChangeKind.note &&
            event.kind != BiblePlanChangeKind.progress &&
            store.reminderMinute(event.runId) != null) {
          unawaited(refresh());
        }
      });
    }
    return store;
  }

  Future<void> _enqueue(Future<void> Function() work) {
    return _tail = _tail.then((_) async {
      if (_disposed) return;
      try {
        await work();
      } catch (_) {
        problem = ReminderProblem.unavailable;
      }
      if (!_disposed) notifyListeners();
    });
  }

  Future<void> refresh() => _enqueue(() async {
    if (!HiveService.isSettingsReady ||
        HiveService.settingsBox.get(_key) != true) {
      return;
    }
    await _sync(await _attach());
  });

  Future<void> set(String id, int? minute) => _enqueue(() async {
    final store = await _attach();
    final previous = store.reminderMinute(id);
    if (minute != null) {
      if (!await _gateway.allowed(
        request: previous == null || problem == ReminderProblem.denied,
      )) {
        problem = ReminderProblem.denied;
        _due = {};
        return;
      }
      await HiveService.settingsBox.put(_key, true);
    }
    await store.setReminder(id, minute);
    try {
      await _sync(store);
    } catch (_) {
      await store.setReminder(id, previous);
      await _sync(store);
      rethrow;
    }
  });

  String get _today => isoOf(_ref.read(biblePlanClockProvider)().toLocal());

  Future<ReadingDestination?> _next(
    BiblePlanStore store,
    String id, {
    bool opening = false,
  }) async {
    final session = opening
        ? await store.readingSession(
            id,
            () => _ref.read(biblePlanCatalogProvider.future),
          )
        : await store.session(id);
    if (store.activeRun(session.run.planId)?.id != id ||
        store.reminderMinute(id) == null) {
      return null;
    }
    final next = store.resume(
      session,
      _ref.read(biblePlanVersionProvider),
      skipRest: true,
    );
    return next == null ? null : ReadingDestination(session, next.dayId);
  }

  String _from(ReadingDestination target) {
    final plan = target.session.plan.plan;
    final index = plan.indexFor(target.dayId);
    return addDays(target.session.run.startDate, index);
  }

  Future<ReadingDestination?> resolve(String token) async {
    if (!token.startsWith(_prefix)) return null;
    final id = token.substring(_prefix.length);
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(id)) return null;
    try {
      final store = await _attach();
      if (store.reminderMinute(id) == null) return null;
      final target = await _next(store, id, opening: true);
      return target != null && _from(target).compareTo(_today) <= 0
          ? target
          : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> _sync(BiblePlanStore store) async {
    final alarms = <ReadingAlarm>[];
    var failed = false;
    for (final item in store.runs()) {
      final id = item.run.id;
      final minute = store.reminderMinute(id);
      if (minute == null) continue;
      if (item.status != BiblePlanRunStatus.active) {
        await store.setReminder(id, null);
        continue;
      }
      try {
        final target = await _next(store, id);
        if (target != null) {
          alarms.add((
            token: '$_prefix$id',
            from: _from(target),
            minute: minute,
          ));
        }
      } on BiblePlanStoreException {
        // A missing snapshot must not prevent another run from being scheduled.
        failed = true;
      }
    }
    final denied = alarms.isNotEmpty && !await _gateway.allowed(request: false);
    await _gateway.replace(denied ? [] : alarms);
    final today = _today;
    _due = {
      if (!denied)
        for (final alarm in alarms)
          if (alarm.from.compareTo(today) <= 0) alarm.token,
    };
    problem = denied
        ? ReminderProblem.denied
        : failed
        ? ReminderProblem.unavailable
        : null;
    if (!failed && alarms.isEmpty) await HiveService.settingsBox.delete(_key);
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    unawaited(_gateway.listen(null));
    super.dispose();
  }
}
