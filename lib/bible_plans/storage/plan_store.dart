/// Runs, explicit progress and the day journal of the Bible reading plans.
///
/// ```text
/// schema            '1'
/// r:<run>           one reading of a plan, with the digests of its snapshot
/// d:<run>:<day>     marks and closing of one day
/// m:<run>           optional local reminder minute
/// p:<run>           last position inside the run
/// n:<run>:<day>     the note of the day
/// w:<run>:<day>     unsaved text of that note
/// s:<plan sha>      (blob) index of a pinned plan, written after its chunks
/// s:<plan sha>:<n>  (blob) canonical plan bytes, up to 64 Ki UTF-16 units
/// ```
///
/// Every reader action is committed by writing exactly one record, so after an
/// interruption either the previous or the new state is visible. Nothing here
/// is synchronized, measured or logged, and no other box is touched.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/catalog.dart';
import 'package:mybrev_flutter/bible_plans/domain/corpus_index.dart';
import 'package:mybrev_flutter/bible_plans/domain/editorial.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/ordo/dates.dart';

import 'plan_box.dart';
import 'plan_records.dart';

export 'plan_records.dart';

/// Returns the attested index of an edition, or null when it is not available.
typedef BiblePlanCorpusResolver =
    Future<BiblePlanCorpusIndex?> Function(String corpusSha256);

final _actionPattern = RegExp(r'^[0-9a-f]{32}$');

/// Make one per tap and reuse it when that tap is retried.
String newBiblePlanActionId() {
  final random = Random.secure();
  return [
    for (var i = 0; i < 16; i++)
      random.nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();
}

Never _fail(BiblePlanStoreError code, {String? runId}) =>
    throw BiblePlanStoreException(code, runId: runId);

final class BiblePlanStore {
  BiblePlanStore._(this._box, this._corpus, this._clock);

  static const _chunk = 64 * 1024;

  final BiblePlanBox _box;
  final BiblePlanCorpusResolver _corpus;
  final DateTime Function() _clock;

  final _runs = <String, BiblePlanRun>{};
  final _days = <String, Map<String, BiblePlanDayState>>{};
  final _positions = <String, BiblePlanPosition>{};
  final _damaged = <String>{};
  final _sessions = <String, ValidatedBiblePlan>{};
  final _pendingPositions = <String, BiblePlanPosition>{};
  final _changes = StreamController<BiblePlanChange>.broadcast();
  Future<void> _tail = Future.value();
  bool _reopen = false;

  static Future<BiblePlanStore> open(
    BiblePlanBox box, {
    required BiblePlanCorpusResolver corpus,
    DateTime Function() clock = DateTime.now,
  }) async {
    final store = BiblePlanStore._(box, corpus, clock);
    if (box.read('schema') == null) {
      if (box.keys.isNotEmpty) _fail(BiblePlanStoreError.corrupt);
      try {
        await box.write('schema', '1');
      } catch (_) {
        _fail(BiblePlanStoreError.write);
      }
    }
    store._load();
    return store;
  }

  Stream<BiblePlanChange> get changes => _changes.stream;

  /// Records that could not be read. They stay in the box.
  int get damagedRecords => _damaged.length;

  Future<void> close() => _serial(() async {
    await _changes.close();
    await _box.close();
  });

  void _load() {
    if (_box.read('schema') != '1') _fail(BiblePlanStoreError.unavailable);
    _runs.clear();
    _days.clear();
    _positions.clear();
    _damaged.clear();
    for (final key in _box.keys) {
      try {
        switch (key.substring(0, 2)) {
          case 'r:':
            final run = BiblePlanRun.fromJson(_json(key));
            if (key != 'r:${run.id}') throw const FormatException();
            _runs[run.id] = run;
          case 'd:':
            (_days[key.substring(2, 34)] ??= {})[key.substring(35)] =
                BiblePlanDayState.fromJson(_json(key));
          case 'p:':
            _positions[key.substring(2)] = BiblePlanPosition.fromJson(
              _json(key),
            );
        }
      } catch (_) {
        _damaged.add(key);
      }
    }
  }

  Json _json(String key) => (jsonDecode(_box.read(key)!) as Map).cast();

  // Writes ------------------------------------------------------------------

  Future<T> _serial<T>(Future<T> Function() action) {
    final result = _tail.then((_) async {
      if (_reopen) {
        try {
          await _box.reopen();
          _load();
        } catch (_) {
          _fail(BiblePlanStoreError.unavailable);
        }
        _reopen = false;
      }
      return action();
    });
    _tail = result.then<void>((_) {}, onError: (_) {});
    return result;
  }

  /// The disk state after a failed write is unknown, so the next operation
  /// reads it again before anything else is appended to the file.
  Future<void> _guard(Future<void> Function() write) async {
    try {
      await write();
    } catch (_) {
      _reopen = true;
      _fail(BiblePlanStoreError.write);
    }
  }

  Future<void> _commit(String key, Json value) =>
      _guard(() => _box.write(key, jsonEncode(value)));

  void _emit(BiblePlanChangeKind kind, String runId, [String? dayId]) {
    _changes.add((kind: kind, runId: runId, dayId: dayId));
  }

  void _action(String id) {
    if (!_actionPattern.hasMatch(id)) _fail(BiblePlanStoreError.invalid);
  }

  DateTime get _now => _clock().toUtc();

  // Runs --------------------------------------------------------------------

  /// Newest first.
  List<BiblePlanRunSummary> runs() =>
      [for (final run in _runs.values) _summary(run)]
        ..sort((a, b) => b.run.startedAt.compareTo(a.run.startedAt));

  BiblePlanRunSummary _summary(BiblePlanRun run) {
    final closed = (_days[run.id]?.values ?? const <BiblePlanDayState>[])
        .where((day) => day.closed)
        .length;
    final retired =
        run.archivedAt != null || _runs.values.any((r) => r.replaces == run.id);
    return (
      run: run,
      closedDays: closed,
      status: retired
          ? BiblePlanRunStatus.archived
          : !run.cyclic && closed >= run.dayCount
          ? BiblePlanRunStatus.completed
          : BiblePlanRunStatus.active,
    );
  }

  BiblePlanRun? activeRun(String planId) => _runs.values
      .where(
        (run) =>
            run.planId == planId &&
            _summary(run).status == BiblePlanRunStatus.active,
      )
      .firstOrNull;

  BiblePlanRun _run(String id) {
    if (_damaged.contains('r:$id')) _fail(BiblePlanStoreError.corrupt);
    return _runs[id] ?? _fail(BiblePlanStoreError.missing);
  }

  /// Pins the plan and starts a run whose id is [actionId]. With an earlier run
  /// of the plan the reader has to confirm; an active one is then archived.
  Future<BiblePlanSession> start(
    ValidatedBiblePlan plan, {
    required String actionId,
    bool confirmRestart = false,
  }) => _serial(() async {
    _action(actionId);
    final repeated = _runs[actionId];
    if (repeated != null) {
      if (repeated.planSha256 != plan.planSha256) {
        _fail(BiblePlanStoreError.invalid);
      }
      return BiblePlanSession(repeated, plan);
    }
    final active = activeRun(plan.plan.id);
    if (!confirmRestart) {
      if (active != null) {
        _fail(BiblePlanStoreError.activeExists, runId: active.id);
      }
      if (_runs.values.any((run) => run.planId == plan.plan.id)) {
        _fail(BiblePlanStoreError.restartNeedsConfirmation);
      }
    }
    await _pin(plan);
    final start = _clock().toLocal();
    final run = BiblePlanRun(
      id: actionId,
      rev: actionId,
      planId: plan.plan.id,
      revision: plan.plan.revision,
      planSha256: plan.planSha256,
      corpusSha256: plan.corpusSha256,
      title: plan.plan.title,
      hasRest: plan.plan.days.any((day) => day.isRest),
      dayCount: plan.plan.cyclic ? 0 : plan.plan.days.length,
      startedAt: start.toUtc(),
      startedOn: isoOf(start),
      replaces: active?.id,
    );
    await _commit('r:${run.id}', run.toJson());
    _runs[run.id] = run;
    _sessions[plan.planSha256] = plan;
    if (active != null) _emit(BiblePlanChangeKind.archived, active.id);
    _emit(BiblePlanChangeKind.started, run.id);
    return BiblePlanSession(run, plan);
  });

  Future<void> _pin(ValidatedBiblePlan plan) async {
    final sha = plan.planSha256;
    for (final entry in plan.objects.entries) {
      final key = 'v2:${entry.key}';
      await _guard(() => _box.writeBlob(key, utf8.decode(entry.value)));
      final saved = await _box.readBlob(key);
      if (saved == null || sha256Hex(utf8.encode(saved)) != entry.key) {
        _fail(BiblePlanStoreError.write);
      }
    }
    if (await _pinned(sha) != null) return;
    final text = utf8.decode(plan.canonicalBytes);
    var count = 0;
    for (var start = 0; start < text.length; count++) {
      var end = min(start + _chunk, text.length);
      if (end < text.length && text.codeUnitAt(end - 1) & 0xfc00 == 0xd800) {
        end--;
      }
      final part = text.substring(start, end);
      await _guard(() => _box.writeBlob('s:$sha:$count', part));
      start = end;
      // Let frames through between the chunks (HOTFIX-2).
      await Future<void>.delayed(Duration.zero);
    }
    await _guard(
      () => _box.writeBlob('s:$sha', jsonEncode({'v': 1, 'chunks': count})),
    );
    if (await _pinned(sha) == null) _fail(BiblePlanStoreError.write);
  }

  /// The exact pinned bytes, or null when they are absent or damaged.
  Future<Uint8List?> _pinned(String sha) async {
    try {
      final index = await _box.readBlob('s:$sha');
      if (index == null) return null;
      final head = _checkedIndex(jsonDecode(index));
      final text = StringBuffer();
      for (var i = 0; i < head; i++) {
        text.write((await _box.readBlob('s:$sha:$i'))!);
      }
      final bytes = utf8.encode(text.toString());
      return sha256Hex(bytes) == sha ? bytes : null;
    } catch (_) {
      return null;
    }
  }

  static int _checkedIndex(Object? value) {
    if (value is! Map || value['v'] != 1) throw const FormatException();
    return value['chunks'] as int;
  }

  /// Opens a run with its own pinned plan, never with the current catalog.
  Future<BiblePlanSession> session(String runId) => _serial(() async {
    final run = _run(runId);
    final cached = _sessions[run.planSha256];
    if (cached != null && cached.corpusSha256 == run.corpusSha256) {
      return BiblePlanSession(run, cached);
    }
    final bytes = await _pinned(run.planSha256);
    if (bytes == null) _fail(BiblePlanStoreError.corrupt);
    final corpus = await _corpus(run.corpusSha256);
    if (corpus == null) _fail(BiblePlanStoreError.corpusUnavailable);
    ValidatedBiblePlan? plan;
    if (bytes.length <= 8192 &&
        (jsonDecode(utf8.decode(bytes)) as Map)['format'] == 2) {
      try {
        plan = await readPlanPackage(run.planSha256, (sha, limit) async {
          if (sha == run.planSha256) return bytes;
          final value = await _box.readBlob('v2:$sha');
          return value == null ? null : utf8.encode(value);
        }, corpus);
      } catch (_) {
        _fail(BiblePlanStoreError.corrupt);
      }
    } else {
      final result = await restoreBiblePlanSnapshot(
        bytes,
        expectedPlanSha256: run.planSha256,
        corpus: corpus,
        expectedCorpusSha256: run.corpusSha256,
      );
      plan = result.catalog?.plans.single;
    }
    if (plan == null ||
        plan.plan.id != run.planId ||
        plan.plan.revision != run.revision ||
        (plan.plan.cyclic ? 0 : plan.plan.days.length) != run.dayCount) {
      _fail(BiblePlanStoreError.corrupt);
    }
    _sessions[run.planSha256] = plan;
    return BiblePlanSession(run, plan);
  });

  /// Read the local catalog once per opening, outside the storage queue.
  /// Only the original validated snapshot is cached by session().
  Future<BiblePlanSession> readingSession(
    String runId,
    Future<BiblePlanCatalog> Function() localCatalog,
  ) async {
    final pinned = await session(runId);
    bool active() => activeRun(pinned.run.planId)?.id == runId;
    if (!active()) return pinned;
    try {
      final current = (await localCatalog()).plansById[pinned.run.planId];
      if (current != null &&
          await compatibleEditorialRevision(pinned.plan, current) &&
          active()) {
        return BiblePlanSession.withEditorial(
          pinned.run,
          pinned.plan,
          current.plan,
        );
      }
    } catch (_) {
      // A catalog failure must never block access to a valid local snapshot.
    }
    return pinned;
  }

  /// Restoring is refused while another run of the plan is active.
  Future<BiblePlanRun> setArchived(
    String runId, {
    required bool archived,
    required String actionId,
    required String expectedRev,
  }) => _serial(() async {
    _action(actionId);
    final run = _run(runId);
    if (run.rev == actionId) return run;
    if (run.rev != expectedRev) _fail(BiblePlanStoreError.conflict);
    if (archived == (run.archivedAt != null)) return run;
    if (!archived) {
      final other = activeRun(run.planId);
      if (other != null) {
        _fail(BiblePlanStoreError.activeExists, runId: other.id);
      }
    }
    final next = run.archive(actionId, archived ? _now : null);
    await _commit('r:$runId', next.toJson());
    _runs[runId] = next;
    _emit(
      archived ? BiblePlanChangeKind.archived : BiblePlanChangeKind.restored,
      runId,
    );
    return next;
  });

  int? reminderMinute(String runId) {
    final value = int.tryParse(_box.read('m:$runId') ?? '');
    return value != null && value >= 0 && value < 1440 ? value : null;
  }

  Future<void> setReminder(String runId, int? minute) => _serial(() async {
    final key = 'm:$runId';
    if (minute == null) {
      if (_box.read(key) != null) await _guard(() => _box.remove(key));
      return;
    }
    if (minute < 0 ||
        minute >= 1440 ||
        _summary(_run(runId)).status != BiblePlanRunStatus.active) {
      _fail(BiblePlanStoreError.invalid);
    }
    await _guard(() => _box.write(key, '$minute'));
  });

  // Progress ----------------------------------------------------------------

  BiblePlanDayState day(String runId, String dayId) {
    if (_damaged.contains('d:$runId:$dayId')) {
      _fail(BiblePlanStoreError.corrupt);
    }
    return _days[runId]?[dayId] ?? const BiblePlanDayState();
  }

  /// Confirms one part of a reading. The reading counts once every part of one
  /// translation is confirmed; parts of two translations are never added up.
  Future<BiblePlanDayState> confirmPart(
    BiblePlanSession session, {
    required String dayId,
    required int reading,
    required BiblePlanVersion version,
    required int part,
    required String actionId,
    required String? expectedRev,
  }) => _changeDay(session, dayId, actionId, expectedRev, (current) {
    final count = _partCount(session, dayId, reading, version);
    if (part < 0 || part >= count) _fail(BiblePlanStoreError.invalid);
    if (current.read.contains(reading)) return null;
    final confirmed = {...current.partsOf(version, reading), part};
    return BiblePlanDayState(
      rev: actionId,
      read: {...current.read, if (confirmed.length == count) reading},
      parts: {
        ...current.parts,
        version: {...?current.parts[version], reading: confirmed},
      },
    );
  });

  /// Takes back a reading in both translations and reopens the day. The note
  /// stays.
  Future<BiblePlanDayState> undoReading(
    BiblePlanSession session, {
    required String dayId,
    required int reading,
    required String actionId,
    required String? expectedRev,
  }) => _changeDay(session, dayId, actionId, expectedRev, (current) {
    if (!current.read.contains(reading) &&
        !current.parts.values.any((parts) => parts.containsKey(reading))) {
      return null;
    }
    return BiblePlanDayState(
      rev: actionId,
      read: {...current.read}..remove(reading),
      parts: {
        for (final entry in current.parts.entries)
          entry.key: {...entry.value}..remove(reading),
      },
    );
  });

  /// «Завяршыць дзень»: only after every reading was marked.
  Future<BiblePlanDayState> closeDay(
    BiblePlanSession session, {
    required String dayId,
    required String actionId,
    required String? expectedRev,
  }) => _changeDay(session, dayId, actionId, expectedRev, (current) {
    if (current.closed) return null;
    final readings = session.plan.plan.dayFor(dayId)!.readings.length;
    for (var i = 0; i < readings; i++) {
      if (!current.read.contains(i)) _fail(BiblePlanStoreError.invalid);
    }
    final local = _clock().toLocal();
    String two(int value) => value.toString().padLeft(2, '0');
    return BiblePlanDayState(
      rev: actionId,
      read: current.read,
      parts: current.parts,
      closedAt: local.toUtc(),
      closedOn: '${local.year}-${two(local.month)}-${two(local.day)}',
    );
  });

  Future<BiblePlanDayState> _changeDay(
    BiblePlanSession session,
    String dayId,
    String actionId,
    String? expectedRev,
    BiblePlanDayState? Function(BiblePlanDayState current) change,
  ) => _serial(() async {
    _action(actionId);
    final run = _run(session.run.id);
    if (run.planSha256 != session.plan.planSha256 ||
        session.plan.plan.dayFor(dayId) == null) {
      _fail(BiblePlanStoreError.invalid);
    }
    final current = day(run.id, dayId);
    if (current.rev == actionId) return current;
    if (current.rev != expectedRev) _fail(BiblePlanStoreError.conflict);
    final before = _summary(run).status;
    if (before == BiblePlanRunStatus.archived) {
      _fail(BiblePlanStoreError.archived);
    }
    if (run.cyclic &&
        !current.closed &&
        session.plan.plan.indexFor(dayId) > currentCycle(run.id)) {
      _fail(BiblePlanStoreError.invalid);
    }
    final next = change(current);
    if (next == null) return current;
    if (before == BiblePlanRunStatus.completed && !next.closed) {
      final other = activeRun(run.planId);
      if (other != null) {
        _fail(BiblePlanStoreError.activeExists, runId: other.id);
      }
    }
    await _commit('d:${run.id}:$dayId', next.toJson());
    (_days[run.id] ??= {})[dayId] = next;
    _emit(
      next.closed == current.closed
          ? BiblePlanChangeKind.progress
          : next.closed
          ? BiblePlanChangeKind.dayClosed
          : BiblePlanChangeKind.dayReopened,
      run.id,
      dayId,
    );
    if (before == BiblePlanRunStatus.active &&
        _summary(run).status == BiblePlanRunStatus.completed) {
      _emit(BiblePlanChangeKind.completed, run.id);
    }
    return next;
  });

  int _partCount(
    BiblePlanSession session,
    String dayId,
    int reading,
    BiblePlanVersion version,
  ) {
    final readings = session.plan.plan.dayFor(dayId)?.readings ?? const [];
    if (reading < 0 || reading >= readings.length) {
      _fail(BiblePlanStoreError.invalid);
    }
    return readings[reading].partsFor(version).length;
  }

  // Position ----------------------------------------------------------------

  /// Not progress. Calls that arrive while one is being written are merged,
  /// only the latest is stored.
  Future<void> savePosition(
    BiblePlanSession session,
    BiblePlanPosition position,
  ) {
    final count = _partCount(
      session,
      position.dayId,
      position.reading,
      position.version,
    );
    if (position.part < 0 || position.part >= count) {
      _fail(BiblePlanStoreError.invalid);
    }
    final id = session.run.id;
    _pendingPositions[id] = position;
    return _serial(() async {
      final latest = _pendingPositions.remove(id);
      if (latest == null) return;
      _run(id);
      await _commit('p:$id', latest.toJson());
      _positions[id] = latest;
    });
  }

  /// The place the reader left, also when that day is closed by now.
  BiblePlanPosition? position(String runId) => _positions[runId];

  int chaptersRead(String id) =>
      (_days[id]?.values ?? const <BiblePlanDayState>[]).fold(
        0,
        (total, state) => total + state.read.length,
      );

  int currentCycle(String id) {
    var index = 0;
    while (day(id, 'cycle-${index + 1}').closed) {
      index++;
    }
    return index;
  }

  /// First day not closed; in it the reading that was left open, else the first
  /// unmarked one, else the conclusion. Null when every day is closed.
  BiblePlanResume? resume(
    BiblePlanSession session,
    BiblePlanVersion version, {
    bool skipRest = false,
  }) {
    final runId = session.run.id;
    final plan = session.plan.plan;
    final candidates = plan.cyclic
        ? [plan.dayAt(currentCycle(runId))]
        : plan.days;
    for (final item in candidates) {
      if (skipRest && item.isRest) continue;
      final state = day(runId, item.id);
      if (state.closed) continue;
      final saved = _positions[runId];
      final open = [
        for (var i = 0; i < item.readings.length; i++)
          if (!state.read.contains(i)) i,
      ];
      if (open.isEmpty) return (dayId: item.id, position: null);
      final here =
          saved != null &&
          saved.dayId == item.id &&
          open.contains(saved.reading);
      final reading = here ? saved.reading : open.first;
      if (here && saved.version == version) {
        return (dayId: item.id, position: saved);
      }
      // Verse numbers of two translations can differ, so a changed language
      // starts the same reading over, after the parts already confirmed in it.
      final done = state.partsOf(version, reading);
      final count = item.readings[reading].partsFor(version).length;
      var part = 0;
      while (part < count - 1 && done.contains(part)) {
        part++;
      }
      return (
        dayId: item.id,
        position: BiblePlanPosition(
          dayId: item.id,
          reading: reading,
          version: version,
          part: part,
        ),
      );
    }
    return null;
  }

  // Journal -----------------------------------------------------------------

  /// Notes of every run, archived ones included, latest change first.
  List<BiblePlanNote> notes() {
    final result = <BiblePlanNote>[];
    for (final key in _box.keys.where((key) => key.startsWith('n:'))) {
      try {
        result.add(BiblePlanNote.fromJson(_json(key)));
      } catch (_) {
        _damaged.add(key);
      }
    }
    return result..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  BiblePlanJournal journal(String runId, String dayId) {
    T? read<T>(String key, T Function(Json) parse) {
      if (_box.read(key) == null) return null;
      try {
        return parse(_json(key));
      } catch (_) {
        _fail(BiblePlanStoreError.corrupt);
      }
    }

    final note = read('n:$runId:$dayId', BiblePlanNote.fromJson);
    var draft = read('w:$runId:$dayId', BiblePlanDraft.fromJson);
    // Saving was interrupted after the note and before removing its draft.
    if (draft != null && draft.text == note?.text) draft = null;
    return (
      note: note,
      draft: draft,
      draftOutdated: draft != null && draft.baseRev != note?.rev,
    );
  }

  Future<void> saveDraft(
    String runId,
    String dayId, {
    required String text,
    required String? baseRev,
  }) => _serial(() async {
    _run(runId);
    await _commit(
      'w:$runId:$dayId',
      BiblePlanDraft(text: text, baseRev: baseRev, updatedAt: _now).toJson(),
    );
  });

  Future<void> discardDraft(String runId, String dayId) =>
      _serial(() => _dropDraft(runId, dayId));

  Future<void> _dropDraft(String runId, String dayId) async {
    final key = 'w:$runId:$dayId';
    if (_box.read(key) != null) await _guard(() => _box.remove(key));
  }

  /// Independent from progress: allowed for archived runs as well. A new note
  /// takes its heading from [session]; an existing one is edited without it,
  /// so it stays editable even when the plan itself cannot be opened.
  Future<BiblePlanNote> saveNote(
    String runId,
    String dayId, {
    BiblePlanSession? session,
    required String text,
    required String actionId,
    required String? expectedRev,
  }) => _serial(() async {
    _action(actionId);
    _run(runId);
    final current = journal(runId, dayId).note;
    if (current?.rev == actionId) return current!;
    if (current?.rev != expectedRev) _fail(BiblePlanStoreError.conflict);
    if (text.trim().isEmpty) _fail(BiblePlanStoreError.invalid);
    final now = _now;
    final plan = session?.run.id == runId ? session!.plan.plan : null;
    final item = plan?.dayFor(dayId);
    if (current == null && item == null) _fail(BiblePlanStoreError.invalid);
    final note = BiblePlanNote(
      runId: runId,
      dayId: dayId,
      rev: actionId,
      text: text,
      createdAt: current?.createdAt ?? now,
      updatedAt: now,
      planTitle: current?.planTitle ?? plan!.title,
      dayNumber: current?.dayNumber ?? plan!.indexFor(dayId) + 1,
      dayTitle: current == null
          ? session!.displayDay(dayId).title
          : current.dayTitle,
      readings:
          current?.readings ??
          [for (final reading in item!.readings) reading.address],
    );
    await _commit('n:$runId:$dayId', note.toJson());
    _emit(BiblePlanChangeKind.note, runId, dayId);
    try {
      await _dropDraft(runId, dayId);
    } on BiblePlanStoreException {
      // The note is saved. An equal draft is ignored by [journal].
    }
    return note;
  });

  Future<void> deleteNote(
    String runId,
    String dayId, {
    required String expectedRev,
  }) => _serial(() async {
    final current = journal(runId, dayId).note;
    if (current == null) return;
    if (current.rev != expectedRev) _fail(BiblePlanStoreError.conflict);
    // The draft goes first: without the note it would look like new text.
    await _dropDraft(runId, dayId);
    await _guard(() => _box.remove('n:$runId:$dayId'));
    _emit(BiblePlanChangeKind.note, runId, dayId);
  });
}
