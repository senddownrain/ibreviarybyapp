// B9 (FL-01): the Prayerbook start page, opened while the texts are still
// being decoded, never reports an empty catalog as the result.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_bundle.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/providers/prayers_provider.dart';
import 'package:mybrev_flutter/screens/prayers_screen.dart';
import 'package:mybrev_flutter/services/hive_service.dart';

void main() {
  testWidgets('loading and failure show no empty-catalog claims', (
    tester,
  ) async {
    late Directory temp;
    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('b9-prayerbook-');
      await HiveService.init(path: temp.path, loadBundle: false);
      await HiveService.settingsBox.put('favoriteIds', '["somewhere"]');
    });
    addTearDown(() async {
      await tester.runAsync(() async {
        await Hive.close();
        await temp.delete(recursive: true);
      });
    });
    var pending = Completer<void>();
    var attempts = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prayersContentProvider.overrideWith((ref) {
            attempts++;
            return pending.future;
          }),
        ],
        child: const MaterialApp(home: PrayersScreen()),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('prayerbook-empty-favorites')), findsNothing);
    expect(find.textContaining('0 малітваў'), findsNothing);

    pending.completeError(StateError('simulated'));
    await tester.pump();
    await tester.pump();
    expect(find.byKey(const Key('prayerbook-empty-favorites')), findsNothing);
    expect(find.textContaining('0 малітваў'), findsNothing);
    pending = Completer<void>();
    await tester.ensureVisible(find.text('Паўтарыць'));
    await tester.tap(find.text('Паўтарыць'));
    await tester.pump();
    expect(attempts, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('background loading of the rest waits for the screen', (
    tester,
  ) async {
    late Directory temp;
    final frame = Completer<void>();
    final store = ContentStore.instance;
    await tester.runAsync(() async {
      temp = await Directory.systemTemp.createTemp('b9-preload-');
      Hive.init(temp.path);
      await store.open();
      store.preloadAll(beforeRest: () => frame.future);
      await store.ensureLoaded(kLiturgicalCollections);
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    expect(store.isLoaded('prayers'), isFalse);
    await tester.runAsync(() async {
      frame.complete();
      await store.idle();
    });
    expect(store.isLoaded('prayers'), isTrue);
    await tester.runAsync(() async {
      await Hive.close();
      await temp.delete(recursive: true);
    });
  });
}
