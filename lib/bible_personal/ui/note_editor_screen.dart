import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_models.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_providers.dart';
import 'package:mybrev_flutter/bible_personal/ui/personal_widgets.dart';
import 'package:mybrev_flutter/widgets/adaptive_app_bar.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

enum _LeaveChoice { save, discard, stay }

/// A new note to [anchor], or an edit of the note [noteId]. Plain text only;
/// after a successful save the editor returns where it was opened from.
class BibleNoteEditorScreen extends ConsumerStatefulWidget {
  const BibleNoteEditorScreen({super.key, this.anchor, this.noteId});

  final BibleAnchor? anchor;
  final String? noteId;

  @override
  ConsumerState<BibleNoteEditorScreen> createState() =>
      _BibleNoteEditorScreenState();
}

class _BibleNoteEditorScreenState extends ConsumerState<BibleNoteEditorScreen> {
  final _title = TextEditingController();
  final _body = TextEditingController();
  BibleNote? _original;
  BibleAnchor? _anchor;
  bool _saving = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    final id = widget.noteId;
    if (id != null) {
      _original = ref.read(biblePersonalProvider).note(id);
      _anchor = _original?.anchor;
      _title.text = _original?.title ?? '';
      _body.text = _original?.body ?? '';
    } else {
      _anchor = widget.anchor;
    }
    _title.addListener(_changed);
    _body.addListener(_changed);
  }

  void _changed() => setState(() {});

  @override
  void dispose() {
    _title.dispose();
    _body.dispose();
    super.dispose();
  }

  bool get _canSave => !_saving && _body.text.trim().isNotEmpty;

  bool get _dirty =>
      _title.text.trim() != (_original?.title ?? '') ||
      _body.text != (_original?.body ?? '');

  Future<bool> _save() async {
    final anchor = _anchor;
    if (!_canSave || anchor == null) return false;
    setState(() => _saving = true);
    final controller = ref.read(biblePersonalProvider.notifier);
    final original = _original;
    final saved = await runPersonalChange(
      context,
      () => original == null
          ? controller.addNote(anchor, title: _title.text, body: _body.text)
          : controller.updateNote(
              original.id,
              title: _title.text,
              body: _body.text,
            ),
    );
    if (!mounted) return saved != null;
    if (saved == null) {
      // The text stays in the fields; nothing is confirmed.
      setState(() => _saving = false);
      return false;
    }
    _done = true;
    showPersonalMessage(
      context,
      original == null ? 'Нататка захавана' : 'Змены захаваны',
    );
    Navigator.of(context).pop();
    return true;
  }

  Future<void> _confirmLeave() async {
    final choice = await showDialog<_LeaveChoice>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Захаваць нататку?'),
        content: const Text('Змены яшчэ не захаваныя.'),
        actions: [
          TextButton(
            key: const Key('note-leave-discard'),
            onPressed: () => Navigator.pop(context, _LeaveChoice.discard),
            child: const Text('Не захоўваць'),
          ),
          TextButton(
            key: const Key('note-leave-stay'),
            onPressed: () => Navigator.pop(context, _LeaveChoice.stay),
            child: const Text('Працягнуць'),
          ),
          FilledButton(
            key: const Key('note-leave-save'),
            onPressed: _body.text.trim().isEmpty
                ? null
                : () => Navigator.pop(context, _LeaveChoice.save),
            child: const Text('Захаваць'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case _LeaveChoice.save:
        await _save();
      case _LeaveChoice.discard:
        _done = true;
        Navigator.of(context).pop();
      case _LeaveChoice.stay:
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final anchor = _anchor;
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    final isNew = widget.noteId == null;
    if (anchor == null) {
      return PersonalPage(
        title: isNew ? 'Новая нататка' : 'Нататка',
        children: const [
          PersonalEmptyState(
            icon: PhosphorIconsRegular.notePencil,
            title: 'Нататку нельга адкрыць',
            message: 'Месца ў Бібліі не вызначана або нататка выдалена.',
          ),
        ],
      );
    }
    final excerpt = anchor.isChapter ? '' : anchorExcerpt(anchor);
    final gutter = personalGutter(context);
    return PopScope<void>(
      canPop: _done || !_dirty,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _confirmLeave();
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: AdaptiveAppBar.text(
          isNew ? 'Новая нататка' : 'Рэдагаванне',
          seasonColor: Colors.transparent,
          actions: [
            // A word where it fits; with large text on a narrow screen the
            // same action is a labelled check mark, so the title keeps room.
            if (MediaQuery.sizeOf(context).width /
                    MediaQuery.textScalerOf(context).scale(1) <
                260)
              IconButton(
                key: const Key('note-save'),
                tooltip: 'Захаваць',
                onPressed: _canSave ? _save : null,
                icon: const PhosphorIcon(PhosphorIconsBold.check),
              )
            else
              TextButton(
                key: const Key('note-save'),
                onPressed: _canSave ? _save : null,
                child: const Text('Захаваць'),
              ),
          ],
        ),
        body: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: ListView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.manual,
              padding: EdgeInsets.fromLTRB(
                gutter,
                MediaQuery.paddingOf(context).top + kFloatingAppBarContentInset,
                gutter,
                24 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                PersonalGroup(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  anchorReference(anchor),
                                  style: text.titleSmall?.copyWith(
                                    color: cs.tertiary,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              TranslationTag(anchor.versionId),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            anchor.isChapter ? 'Увесь раздзел' : excerpt,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: text.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
                              fontStyle: anchor.isChapter
                                  ? null
                                  : FontStyle.italic,
                              height: 1.4,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                TextField(
                  key: const Key('note-title-field'),
                  controller: _title,
                  maxLength: 120,
                  textCapitalization: TextCapitalization.sentences,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(
                    labelText: 'Назва (неабавязкова)',
                    counterText: '',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('note-body-field'),
                  controller: _body,
                  autofocus: isNew,
                  minLines: 6,
                  maxLines: null,
                  keyboardType: TextInputType.multiline,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Вашы думкі, разважанні, малітва…',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    PhosphorIcon(
                      PhosphorIconsRegular.lockSimple,
                      size: 16,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Нататка захоўваецца на гэтай прыладзе',
                        style: text.bodySmall?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
