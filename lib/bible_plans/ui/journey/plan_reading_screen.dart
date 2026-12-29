import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';

import 'journey_hooks.dart';

/// Leads the reader through the texts of one day. A mark is stored first and
/// only then the next text opens. Pops with true at the conclusion.
class BiblePlanReadingScreen extends ConsumerStatefulWidget {
  const BiblePlanReadingScreen({
    super.key,
    required this.session,
    required this.dayId,
    required this.reading,
    this.position,
  });

  final BiblePlanSession session;
  final String dayId;
  final int reading;

  /// The place left in this reading, if that is where it is opened.
  final BiblePlanPosition? position;

  @override
  ConsumerState<BiblePlanReadingScreen> createState() =>
      _BiblePlanReadingScreenState();
}

class _BiblePlanReadingScreenState
    extends ConsumerState<BiblePlanReadingScreen> {
  late BiblePlanVersion _version =
      widget.position?.version ?? ref.read(biblePlanVersionProvider);
  late int _reading = widget.reading;
  late int _part = widget.position?.part ?? _firstPart(widget.reading);
  late int? _verse = widget.position?.verse;
  String? _action;

  String get _runId => widget.session.run.id;
  BiblePlanStore get _store => ref.read(biblePlanStoreProvider).requireValue;
  BiblePlanDay get _day => widget.session.plan.plan.daysById[widget.dayId]!;
  List<BiblePlanPart> _parts(int reading) =>
      widget.session.plan.partsFor(widget.dayId, reading, _version);

  bool get _archived =>
      _store.runs().firstWhere((item) => item.run.id == _runId).status ==
      BiblePlanRunStatus.archived;

  /// After the parts that were already confirmed in this translation.
  int _firstPart(int reading) {
    final state = _store.day(_runId, widget.dayId);
    if (state.read.contains(reading)) return 0;
    final done = state.partsOf(_version, reading);
    final last = _parts(reading).length - 1;
    var part = 0;
    while (part < last && done.contains(part)) {
      part++;
    }
    return part;
  }

  void _go(int reading, int part) => setState(() {
    _reading = reading;
    _part = part;
    _verse = null;
    _action = null;
  });

  Future<void> _continue(bool confirmed) async {
    var state = _store.day(_runId, widget.dayId);
    if (!confirmed) {
      final action = _action ??= newBiblePlanActionId();
      try {
        state = await _store.confirmPart(
          widget.session,
          dayId: widget.dayId,
          reading: _reading,
          version: _version,
          part: _part,
          actionId: action,
          expectedRev: state.rev,
        );
      } on BiblePlanStoreException catch (error) {
        // Only an unconfirmed write may be repeated as the same action.
        if (error.code != BiblePlanStoreError.write) _action = null;
        rethrow;
      }
    }
    if (!mounted) return;
    if (_part + 1 < _parts(_reading).length) return _go(_reading, _part + 1);
    final count = _day.readings.length;
    if (confirmed && _reading + 1 < count) return _go(_reading + 1, 0);
    // After the last text go back to the ones that were passed over.
    for (var step = 1; step < count; step++) {
      final reading = (_reading + step) % count;
      if (!state.read.contains(reading)) {
        if (_archived) break;
        return _go(reading, _firstPart(reading));
      }
    }
    Navigator.of(context).pop(true);
  }

  void _previous() {
    if (_part > 0) return _go(_reading, _part - 1);
    _go(_reading - 1, _parts(_reading - 1).length - 1);
  }

  void _savePosition(int verse) {
    if (_archived || _store.day(_runId, widget.dayId).closed) return;
    unawaited(
      _store
          .savePosition(
            widget.session,
            BiblePlanPosition(
              dayId: widget.dayId,
              reading: _reading,
              version: _version,
              part: _part,
              verse: verse,
            ),
          )
          // A lost place is not a lost mark: nothing to interrupt reading for.
          .catchError((Object _) {}, test: (error) => error is Exception),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = _store.day(_runId, widget.dayId);
    final parts = _parts(_reading);
    final confirmed =
        _archived ||
        state.read.contains(_reading) ||
        state.partsOf(_version, _reading).contains(_part);
    return ref
        .watch(biblePlanJourneyHooksProvider)
        .reader(
          context,
          BiblePlanReaderRequest(
            part: parts[_part],
            partCount: parts.length,
            readingCount: _day.readings.length,
            confirmed: confirmed,
            initialVerse: _verse,
            onContinue: () => _continue(confirmed),
            onVersionChanged: (version) {
              // The same choice as in the ordinary Bible reader. Its place in
              // every translation is kept separately and does not move.
              ref.read(settingsProvider.notifier).setBibleVersion(version.name);
              // Numbering can differ: the same reading starts over.
              _version = version;
              _go(_reading, 0);
            },
            onPosition: _savePosition,
            onPrevious: _reading == 0 && _part == 0 ? null : _previous,
          ),
        );
  }
}
