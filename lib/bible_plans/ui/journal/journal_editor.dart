import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/bible_plans/domain/book_ids.dart';
import 'package:mybrev_flutter/bible_plans/domain/model.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_providers.dart';
import 'package:mybrev_flutter/bible_plans/storage/plan_store.dart';
import 'package:mybrev_flutter/bible_plans/ui/plan_reference.dart';
import 'package:mybrev_flutter/widgets/reading_scaffold.dart';

enum _Leave { save, discard, stay }

/// The one note of a day. Unsaved text is kept as a draft while typing and
/// when the app goes to the background; only «Захаваць» changes the note.
class BiblePlanJournalEditor extends ConsumerStatefulWidget {
  const BiblePlanJournalEditor({
    super.key,
    required this.runId,
    required this.dayId,
    this.session,
  });

  final String runId;
  final String dayId;

  /// Needed for the first save only: an existing note opens without its plan.
  final BiblePlanSession? session;

  @override
  ConsumerState<BiblePlanJournalEditor> createState() =>
      _BiblePlanJournalEditorState();
}

class _BiblePlanJournalEditorState extends ConsumerState<BiblePlanJournalEditor>
    with WidgetsBindingObserver {
  static const _draftDelay = Duration(milliseconds: 800);

  final _text = TextEditingController();
  Timer? _draftTimer;
  BiblePlanStore? _store;
  BiblePlanNote? _note;

  /// The note this text was started from; it differs after another edit.
  String? _baseRev;
  bool _outdated = false;
  bool _failed = false;
  bool _busy = false;
  bool _done = false;
  String? _action;
  String _lastDraft = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final store = await ref.read(biblePlanStoreProvider.future);
      final journal = store.journal(widget.runId, widget.dayId);
      if (!mounted) return;
      _text.text = journal.draft?.text ?? journal.note?.text ?? '';
      _lastDraft = _text.text;
      _text.addListener(_changed);
      setState(() {
        _store = store;
        _note = journal.note;
        _baseRev = journal.draft == null
            ? journal.note?.rev
            : journal.draft!.baseRev;
        _outdated = journal.draftOutdated;
      });
    } on Exception {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _draftTimer?.cancel();
    if (!_done) unawaited(_keepDraft());
    _text.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) unawaited(_keepDraft());
  }

  bool get _dirty => _store != null && _text.text != (_note?.text ?? '');
  bool get _canSave =>
      _store != null && !_busy && !_outdated && _text.text.trim().isNotEmpty;

  void _changed() {
    setState(() {});
    // Changed text is another action than the one that failed.
    _action = null;
    _draftTimer?.cancel();
    _draftTimer = Timer(_draftDelay, () => unawaited(_keepDraft()));
  }

  Future<void> _keepDraft() async {
    _draftTimer?.cancel();
    final store = _store;
    final text = _text.text;
    if (store == null || _done || _busy || text == _lastDraft) return;
    _lastDraft = text;
    try {
      if (text == (_note?.text ?? '')) {
        await store.discardDraft(widget.runId, widget.dayId);
      } else {
        await store.saveDraft(
          widget.runId,
          widget.dayId,
          text: text,
          baseRev: _baseRev,
        );
      }
    } on Exception {
      // The text is still in the field, the next change tries again.
      _lastDraft = '\u0000';
    }
  }

  Future<void> _save() async {
    final store = _store;
    if (store == null || !_canSave) return;
    _draftTimer?.cancel();
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await store.saveNote(
        widget.runId,
        widget.dayId,
        session: widget.session,
        text: _text.text,
        actionId: _action ??= newBiblePlanActionId(),
        expectedRev: _baseRev,
      );
    } on BiblePlanStoreException catch (error) {
      if (!mounted) return;
      if (error.code == BiblePlanStoreError.conflict) {
        // Both texts stay: the saved one is shown above the field.
        setState(() {
          _action = null;
          _note = store.journal(widget.runId, widget.dayId).note;
          _outdated = true;
        });
      }
      setState(() => _busy = false);
      showPersonalMessageOn(messenger, kPersonalSaveError);
      return;
    }
    _done = true;
    showPersonalMessageOn(messenger, 'Нататка захавана');
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final note = _note;
    final store = _store;
    if (note == null || store == null || _busy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Выдаліць нататку?'),
        content: const Text(
          'Яе нельга будзе аднавіць. Адзнакі дня застануцца.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Скасаваць'),
          ),
          FilledButton(
            key: const Key('plan-note-delete-confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Выдаліць'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _draftTimer?.cancel();
    setState(() => _busy = true);
    final deleted = await runPersonalChange(context, () async {
      await store.deleteNote(widget.runId, widget.dayId, expectedRev: note.rev);
      return true;
    });
    if (!mounted) return;
    if (deleted == null) {
      setState(() => _busy = false);
      return;
    }
    _done = true;
    Navigator.of(context).pop();
  }

  Future<void> _leave() async {
    final choice = await showDialog<_Leave>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Захаваць нататку?'),
        content: const Text('Змены яшчэ не захаваныя.'),
        actions: [
          TextButton(
            key: const Key('plan-note-discard'),
            onPressed: () => Navigator.pop(context, _Leave.discard),
            child: const Text('Не захоўваць'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, _Leave.stay),
            child: const Text('Працягнуць'),
          ),
          FilledButton(
            key: const Key('plan-note-leave-save'),
            onPressed: _canSave
                ? () => Navigator.pop(context, _Leave.save)
                : null,
            child: const Text('Захаваць'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (choice == _Leave.save) return _save();
    if (choice != _Leave.discard) return;
    _draftTimer?.cancel();
    final dropped = await runPersonalChange(context, () async {
      await _store!.discardDraft(widget.runId, widget.dayId);
      return true;
    });
    if (dropped == null || !mounted) return;
    setState(() => _done = true);
    Navigator.of(context).pop();
  }

  /// The reader's explicit choice between two versions of the text.
  void _resolve({required bool keepMine}) {
    final saved = _note;
    _baseRev = saved?.rev;
    _outdated = false;
    if (!keepMine) _text.text = saved?.text ?? '';
    setState(() {});
    _lastDraft = '\u0000';
    unawaited(_keepDraft());
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final plan = widget.session?.plan.plan;
    final day = plan?.dayFor(widget.dayId);
    final note = _note;
    final readings =
        note?.readings ??
        [
          for (final item in day?.readings ?? <BiblePlanReading>[])
            item.address,
        ];
    return PopScope<void>(
      canPop: _done || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !_busy) unawaited(_leave());
      },
      child: PersonalPage(
        title: 'Нататка да дня',
        header: const SizedBox.shrink(),
        actions: [
          if (note != null)
            IconButton(
              key: const Key('plan-note-delete'),
              tooltip: 'Выдаліць нататку',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _busy ? null : _delete,
            ),
        ],
        children: [
          if (_failed)
            const Text('Не ўдалося адкрыць нататку. Яна не выдалена.')
          else ...[
            Text(
              note?.planTitle ?? plan?.title ?? '',
              style: theme.textTheme.titleSmall,
            ),
            Text(
              biblePlanDayHeading(
                note?.dayNumber ??
                    (day == null ? 0 : plan!.indexFor(widget.dayId) + 1),
                note == null
                    ? widget.session?.displayDay(widget.dayId).title
                    : note.dayTitle,
              ),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              [
                for (final address in readings)
                  biblePlanAddressLabel(address, BiblePlanVersion.bel),
              ].join(' · '),
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 16),
            if (_outdated) ...[
              PersonalGroup(
                children: [
                  Padding(
                    key: const Key('plan-note-outdated'),
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text(
                          'Нататка была зменена пасля гэтага чарнавіка. '
                          'Захаваны тэкст:',
                        ),
                        const SizedBox(height: 8),
                        ReadingScaffold(
                          builder: (_, textStyle) => Text(
                            note?.text ?? 'Нататка выдалена',
                            style: note == null ? null : textStyle,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            TextButton(
                              key: const Key('plan-note-keep-draft'),
                              onPressed: () => _resolve(keepMine: true),
                              child: const Text('Пакінуць чарнавік'),
                            ),
                            TextButton(
                              key: const Key('plan-note-keep-saved'),
                              onPressed: () => _resolve(keepMine: false),
                              child: const Text('Узяць захаваны'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
            ],
            ReadingScaffold(
              builder: (_, textStyle) => TextField(
                key: const Key('plan-note-field'),
                controller: _text,
                style: textStyle,
                enabled: _store != null && !_busy,
                minLines: 6,
                maxLines: null,
                keyboardType: TextInputType.multiline,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'Вашы думкі, разважанні, малітва…',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('plan-note-save'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 52)),
              onPressed: _canSave && _dirty ? _save : null,
              child: const Text('Захаваць'),
            ),
            const SizedBox(height: 12),
            const Text(
              'Нататка захоўваецца толькі на гэтай прыладзе. Яна знікне, калі '
              'выдаліць праграму, і не пераносіцца на новую прыладу.',
            ),
          ],
        ],
      ),
    );
  }
}

String biblePlanDayHeading(int number, String? title) =>
    title == null ? 'Дзень $number' : 'Дзень $number. $title';

/// «1 студзеня» of the last change, for lists.
String biblePlanNoteDate(BiblePlanNote note) => personalDate(note.updatedAt);
