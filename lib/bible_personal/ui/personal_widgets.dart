import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/bible_personal/bible_anchor.dart';
import 'package:mybrev_flutter/bible_personal/bible_personal_format.dart';
import 'package:mybrev_flutter/navigation/bible_navigation.dart';
import 'package:mybrev_flutter/providers/settings_provider.dart';
import 'package:mybrev_flutter/repositories/bible_repository.dart';
import 'package:mybrev_flutter/widgets/adaptive_app_bar.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Gutter of the design system: <360: 16; 360–599: 20; ≥600: 24.
double personalGutter(BuildContext context) {
  final width = MediaQuery.sizeOf(context).width;
  return width < 360 ? 16 : (width < 600 ? 20 : 24);
}

/// A secondary page of «Мая Біблія»: the shared floating app bar, a list on
/// the neutral page and the reader's text column width.
class PersonalPage extends StatelessWidget {
  const PersonalPage({
    super.key,
    required this.title,
    required this.children,
    this.actions,
    this.header,
    this.scrollKey,
    this.showTextScale = false,
  });

  final String title;
  final List<Widget> children;
  final List<Widget>? actions;

  /// Pinned below the app bar (search and filters).
  final Widget? header;
  final Key? scrollKey;

  /// The reader's font and size in the menu, for pages with spiritual texts.
  final bool showTextScale;

  static const _headerFade = 16.0;

  @override
  Widget build(BuildContext context) {
    final gutter = personalGutter(context);
    final background = Theme.of(context).scaffoldBackgroundColor;
    final top = MediaQuery.paddingOf(context).top + kFloatingAppBarContentInset;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AdaptiveAppBar.text(
        title,
        seasonColor: Colors.transparent,
        actions: actions,
        showOverflow: showTextScale,
        showTextScale: showTextScale,
      ),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: Column(
            children: [
              if (header != null)
                Padding(
                  padding: EdgeInsets.fromLTRB(gutter, top, gutter, 4),
                  child: header,
                ),
              Expanded(
                child: Stack(
                  children: [
                    ListView(
                      key: scrollKey,
                      padding: EdgeInsets.fromLTRB(
                        gutter,
                        header == null ? top : _headerFade,
                        gutter,
                        // The shell adds its floating dock to this padding.
                        24 + MediaQuery.paddingOf(context).bottom,
                      ),
                      children: children,
                    ),
                    // Lines fade under the pinned header instead of being cut.
                    if (header != null)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: _headerFade,
                        child: IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  background,
                                  background.withValues(alpha: 0),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// One surface for one group of rows (not a card per row).
class PersonalGroup extends StatelessWidget {
  const PersonalGroup({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Material(
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant, width: 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) Divider(height: 1, indent: 52, color: cs.outlineVariant),
            children[i],
          ],
        ],
      ),
    );
  }
}

class PersonalSectionLabel extends StatelessWidget {
  const PersonalSectionLabel(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(4, 20, 4, 8),
    child: Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              text.toUpperCase(),
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.tertiary,
                fontWeight: FontWeight.w800,
                letterSpacing: .6,
              ),
            ),
          ),
        ),
        ?trailing,
      ],
    ),
  );
}

/// An explanation with one way forward, instead of an empty big card.
class PersonalEmptyState extends StatelessWidget {
  const PersonalEmptyState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final text = Theme.of(context).textTheme;
    return Padding(
      key: const Key('personal-empty'),
      padding: const EdgeInsets.fromLTRB(12, 40, 12, 24),
      child: Column(
        children: [
          PhosphorIcon(icon, size: 32, color: cs.onSurfaceVariant),
          const SizedBox(height: 12),
          Text(
            title,
            textAlign: TextAlign.center,
            style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 6),
          Text(
            message,
            textAlign: TextAlign.center,
            style: text.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(height: 16),
            FilledButton.tonal(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
  }
}

class PersonalSearchField extends StatelessWidget {
  const PersonalSearchField({
    super.key,
    required this.controller,
    required this.hint,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    key: const Key('personal-search'),
    controller: controller,
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: hint,
      isDense: true,
      prefixIcon: const PhosphorIcon(
        PhosphorIconsRegular.magnifyingGlass,
        size: 19,
      ),
      suffixIcon: controller.text.isEmpty
          ? null
          : IconButton(
              tooltip: 'Ачысціць пошук',
              onPressed: () {
                controller.clear();
                onChanged('');
              },
              icon: const Icon(Icons.close_rounded, size: 19),
            ),
    ),
    onChanged: onChanged,
  );
}

/// The translation of a row, named only where lists mix translations.
class TranslationTag extends StatelessWidget {
  const TranslationTag(this.versionId, {super.key});

  final String versionId;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: cs.outlineVariant),
      ),
      child: Text(
        bibleVersionShort(versionId),
        semanticsLabel: kBibleVersionMeta[versionId]?.name,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: cs.onSurfaceVariant,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

/// Snack bar with an optional undo, shown above the shell's bottom chrome.
void showPersonalMessage(
  BuildContext context,
  String message, {
  VoidCallback? onUndo,
}) => showPersonalMessageOn(
  ScaffoldMessenger.maybeOf(context),
  message,
  onUndo: onUndo,
);

/// For a row that disappears with its own change: the messenger is taken
/// before the change, as the row's context is gone afterwards.
void showPersonalMessageOn(
  ScaffoldMessengerState? messenger,
  String message, {
  VoidCallback? onUndo,
}) {
  if (messenger == null || !messenger.mounted) return;
  messenger
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        duration: Duration(seconds: onUndo == null ? 3 : 5),
        // Flutter 3.38+ keeps action snackbars open unless opted out.
        persist: false,
        action: onUndo == null
            ? null
            : SnackBarAction(label: 'Адмяніць', onPressed: onUndo),
      ),
    );
}

const kPersonalSaveError = 'Не ўдалося захаваць. Паспрабуйце яшчэ.';

/// Runs a change of local data; a storage failure is said, not hidden. The
/// error itself is not logged: it could contain personal text.
Future<T?> runPersonalChange<T>(
  BuildContext context,
  Future<T> Function() change,
) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    return await change();
  } catch (_) {
    showPersonalMessageOn(messenger, kPersonalSaveError);
    return null;
  }
}

/// Opens [anchor] in the reader: its own translation, book and chapter, the
/// first saved verse (a whole chapter from its beginning). A place missing
/// from the loaded text is reported; the save is never changed or moved.
void openAnchorInBible(
  BuildContext context,
  WidgetRef ref,
  BibleAnchor anchor,
) {
  if (!anchorAvailable(anchor)) {
    showPersonalMessage(
      context,
      'Гэтага месца няма ў тэксце Бібліі на прыладзе. Запіс захаваны.',
    );
    return;
  }
  final verse =
      anchorFirstVerse(anchor) ??
      BibleRepository.getChapter(
        anchor.versionId,
        anchor.bookId,
        anchor.chapter,
      ).firstOrNull?.id;
  ref.read(settingsProvider.notifier).setBibleVersion(anchor.versionId);
  context.go(
    BibleNavigation.route(
      BibleLocation(
        versionId: anchor.versionId,
        bookId: anchor.bookId,
        chapter: anchor.chapter,
        verse: verse,
      ),
    ),
  );
}

/// The leading glyph of a save row.
class PersonalRowIcon extends StatelessWidget {
  const PersonalRowIcon(this.icon, {super.key, this.color});

  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    child: PhosphorIcon(
      icon,
      size: 20,
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}
