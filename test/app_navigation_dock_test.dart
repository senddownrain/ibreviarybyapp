import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mybrev_flutter/navigation/app_navigation.dart';
import 'package:mybrev_flutter/widgets/app_navigation_dock.dart';
import 'package:mybrev_flutter/widgets/reader/reader_scaffold.dart';

void main() {
  Widget app(
    TargetPlatform platform,
    ReaderChromeMode mode, {
    double width = 320,
    double textScale = 2,
    ValueChanged<AppBranch>? onSelect,
  }) => MaterialApp(
    key: ValueKey((platform, mode)),
    theme: ThemeData(useMaterial3: true, platform: platform),
    home: MediaQuery(
      data: MediaQueryData(
        size: Size(width, 640),
        textScaler: TextScaler.linear(textScale),
        viewPadding: EdgeInsets.only(bottom: 24),
      ),
      child: Scaffold(
        bottomNavigationBar: AppNavigationDock(
          activeBranch: AppBranch.readings,
          mode: mode,
          seasonColor: Colors.green,
          onSelect: onSelect ?? (_) {},
          onExpand: () {},
        ),
      ),
    ),
  );

  testWidgets('Full dock renders four destinations on iOS and Android', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    final selected = <AppBranch>[];
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      await tester.pumpWidget(
        app(platform, ReaderChromeMode.full, onSelect: selected.add),
      );
      await tester.pump();
      expect(find.byKey(const Key('app-dock-full')), findsOneWidget);
      expect(
        find.byKey(
          Key(
            platform == TargetPlatform.iOS
                ? 'app-dock-ios'
                : 'app-dock-android',
          ),
        ),
        findsOneWidget,
      );
      for (final label in ['Літургія', 'Чытанні', 'Малітоўнік', 'Біблія']) {
        expect(find.text(label), findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(label),
            matching: find.byType(RichText),
          ),
        );
        expect(paragraph.didExceedMaxLines, isFalse, reason: label);
        final destination = tester.getSize(
          find.byKey(Key('app-destination-$label')),
        );
        expect(destination.width, greaterThanOrEqualTo(48));
        expect(destination.height, greaterThanOrEqualTo(48));
      }
      expect(
        tester
            .getSize(find.byKey(const Key('app-dock-system-navigation-strip')))
            .height,
        24,
      );
      final strip = tester.widget<ColoredBox>(
        find.descendant(
          of: find.byKey(const Key('app-dock-system-navigation-strip')),
          matching: find.byType(ColoredBox),
        ),
      );
      expect(strip.color.a, closeTo(0.72, 0.01));
      final backing = tester.widget<Container>(
        find.byKey(
          Key(
            platform == TargetPlatform.iOS
                ? 'app-dock-ios'
                : 'app-dock-android',
          ),
        ),
      );
      final gradient =
          (backing.decoration! as BoxDecoration).gradient! as LinearGradient;
      expect(gradient.colors.first.a, 0);
      expect(gradient.colors[1].a, greaterThan(0));
      final prayerbook = find.bySemanticsLabel('Малітоўнік');
      expect(prayerbook, findsOneWidget);
      expect(
        tester
            .getSemantics(prayerbook)
            .getSemanticsData()
            .hasAction(SemanticsAction.tap),
        isTrue,
      );
      expect(tester.widget<Text>(find.text('Малітоўнік')).style?.fontSize, 12);
      await tester.tap(prayerbook);
      expect(selected.last, AppBranch.prayerbook);
      expect(tester.takeException(), isNull);
    }
    semantics.dispose();
  });

  testWidgets('dock keeps four equal buttons in one row with full labels', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      for (final width in [280.0, 320.0, 360.0, 390.0, 430.0, 700.0]) {
        for (final scale in [1.0, 1.5, 2.0]) {
          tester.view.physicalSize = Size(width, 640);
          await tester.pumpWidget(
            app(
              platform,
              ReaderChromeMode.full,
              width: width,
              textScale: scale,
            ),
          );
          await tester.pump();
          Rect? previous;
          for (final label in ['Літургія', 'Чытанні', 'Малітоўнік', 'Біблія']) {
            final reason = '$platform $width/$scale $label';
            final button = tester.getRect(
              find.byKey(Key('app-destination-$label')),
            );
            expect(button.width, greaterThanOrEqualTo(48), reason: reason);
            expect(button.height, greaterThanOrEqualTo(48), reason: reason);
            if (previous != null) {
              expect(button.top, closeTo(previous.top, 0.01), reason: reason);
              expect(
                button.width,
                closeTo(previous.width, 0.01),
                reason: reason,
              );
              expect(
                button.height,
                closeTo(previous.height, 0.01),
                reason: reason,
              );
              expect(
                button.left,
                closeTo(previous.right, 0.01),
                reason: reason,
              );
            }
            previous = button;

            final text = find.descendant(
              of: find.text(label),
              matching: find.byType(RichText),
            );
            final paragraph = tester.renderObject<RenderParagraph>(text);
            expect(paragraph.didExceedMaxLines, isFalse, reason: reason);
            expect(
              tester.getRect(text).width,
              lessThanOrEqualTo(button.width - 8 + 0.01),
              reason: reason,
            );
          }
          expect(
            tester.takeException(),
            isNull,
            reason: '$platform $width/$scale',
          );
        }
      }
    }
  });

  testWidgets('Compact expands without acting as a repeated tab', (
    tester,
  ) async {
    var expanded = false;
    var selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          bottomNavigationBar: AppNavigationDock(
            activeBranch: AppBranch.bible,
            mode: ReaderChromeMode.compact,
            seasonColor: Colors.green,
            onSelect: (_) => selected = true,
            onExpand: () => expanded = true,
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('app-dock-compact')));
    expect(find.byKey(const Key('app-dock-android')), findsOneWidget);
    expect(expanded, isTrue);
    expect(selected, isFalse);
  });

  testWidgets('Hidden removes the primary dock', (tester) async {
    await tester.pumpWidget(
      app(TargetPlatform.android, ReaderChromeMode.hidden),
    );
    expect(find.byKey(const Key('app-dock-hidden')), findsOneWidget);
    expect(find.text('Літургія'), findsNothing);
    expect(find.byKey(const Key('app-dock-android')), findsNothing);
  });
}
