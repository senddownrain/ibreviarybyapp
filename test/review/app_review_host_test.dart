import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:mybrev_flutter/discovery/discovery_providers.dart';
import 'package:mybrev_flutter/discovery/discovery_state.dart';
import 'package:mybrev_flutter/discovery/discovery_storage.dart';
import 'package:mybrev_flutter/discovery/tour/tour_host.dart';
import 'package:mybrev_flutter/review/app_review_controller.dart';
import 'package:mybrev_flutter/review/app_review_host.dart';
import 'package:mybrev_flutter/review/app_review_state.dart';
import 'package:mybrev_flutter/review/app_review_storage.dart';
import 'package:mybrev_flutter/review/native_review_adapter.dart';

class _Adapter implements NativeReviewAdapter {
  int requests = 0;
  @override
  Future<bool> requestReview() async => ++requests > 0;
  @override
  Future<bool> openStoreListing() async => true;
}

void main() {
  late _Adapter adapter;
  late GoRouter router;
  late MemoryAppReviewStorage storage;
  late MemoryDiscoveryStorage discovery;

  final loading = ValueNotifier(false);
  setUp(() => loading.value = false);

  Future<void> returnFromText(WidgetTester tester) async {
    router.go('/hours/ora/1');
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    router.go('/hours');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  Future<void> wait(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 100));
  }

  Future<void> pump(
    WidgetTester tester, {
    bool eligible = true,
    DateTime Function()? clock,
  }) async {
    adapter = _Adapter();
    storage = MemoryAppReviewStorage();
    discovery = MemoryDiscoveryStorage();
    final first = DateTime.now().subtract(const Duration(days: 30));
    if (eligible) {
      storage.value = AppReviewState(
        firstLaunchMs: first.millisecondsSinceEpoch,
        usageDays: [
          for (var i = 1; i <= 5; i++)
            AppReviewController.dayKey(first.add(Duration(days: i))),
        ],
      ).encode();
    }
    router = GoRouter(
      initialLocation: '/hours',
      routes: [
        for (final path in ['/readings', '/bible'])
          GoRoute(
            path: path,
            builder: (context, state) => const Scaffold(
              body: AppReviewHost(
                idle: Duration(seconds: 2),
                child: Text('text'),
              ),
            ),
          ),
        GoRoute(
          path: '/hours',
          builder: (context, state) => Scaffold(
            body: Column(
              children: [
                const AppReviewHost(
                  idle: Duration(seconds: 2),
                  child: Text('root'),
                ),
                ValueListenableBuilder<bool>(
                  valueListenable: loading,
                  builder: (_, value, _) => value
                      ? const CircularProgressIndicator()
                      : const SizedBox(),
                ),
              ],
            ),
          ),
          routes: [
            GoRoute(
              path: 'ora/:id',
              builder: (context, state) => const Scaffold(body: Text('reader')),
            ),
          ],
        ),
      ],
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appReviewVersionProvider.overrideWithValue(() async => '1.0+6'),
          tourEnabledProvider.overrideWithValue(true),
          discoveryStorageProvider.overrideWithValue(discovery),
          appReviewStorageProvider.overrideWithValue(storage),
          nativeReviewAdapterProvider.overrideWithValue(adapter),
          if (clock != null)
            appReviewControllerProvider.overrideWithValue(
              AppReviewController(
                storage: storage,
                adapter: adapter,
                clock: clock,
              ),
            ),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('no request on launch or while staying on the root', (
    tester,
  ) async {
    await pump(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(adapter.requests, 0);
  });

  testWidgets('not while reading; once after returning and idling', (
    tester,
  ) async {
    await pump(tester);
    router.go('/hours/ora/1');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(adapter.requests, 0, reason: 'never inside a text');
    router.go('/hours');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(adapter.requests, 0, reason: 'idle not elapsed yet');
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(adapter.requests, 1);
  });

  testWidgets('leaving again before the idle ends cancels it', (tester) async {
    await pump(tester);
    router.go('/hours/ora/1');
    await tester.pumpAndSettle();
    router.go('/hours');
    await tester.pump(const Duration(seconds: 1));
    router.go('/hours/ora/2');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(adapter.requests, 0);
  });

  testWidgets('never over the readings or the Bible text', (tester) async {
    await pump(tester);
    for (final path in ['/readings', '/bible']) {
      // Pushed, so that the one host on the root lives on, as in the shell.
      router.push(path);
      await tester.pumpAndSettle();
      await wait(tester);
      expect(adapter.requests, 0, reason: path);
      router.pop();
      await tester.pump();
      router.push(path);
      await tester.pumpAndSettle();
    }
    router.go('/hours');
    await tester.pumpAndSettle();
    await wait(tester);
    expect(adapter.requests, 1, reason: 'back at a menu after reading');
  });

  testWidgets('a touch restarts the idle time', (tester) async {
    await pump(tester);
    await returnFromText(tester);
    final finger = await tester.startGesture(const Offset(200, 300));
    await tester.pump(const Duration(seconds: 10));
    expect(adapter.requests, 0, reason: 'the finger is still down');
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    expect(adapter.requests, 0);
    await wait(tester);
    expect(adapter.requests, 1);
  });

  testWidgets('never over loading or in the background', (tester) async {
    await pump(tester);
    loading.value = true;
    await returnFromText(tester);
    await wait(tester);
    expect(adapter.requests, 0);

    loading.value = false;
    await returnFromText(tester);
    addTearDown(
      () => tester.binding.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await wait(tester);
    expect(adapter.requests, 0);
  });

  testWidgets('a session kept for days counts each return', (tester) async {
    var now = DateTime(2026, 12, 1, 9);
    await pump(tester, eligible: false, clock: () => now);
    expect(AppReviewState.decode(storage.value).usageDays, ['2026-12-01']);

    now = DateTime(2026, 12, 2, 9);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(AppReviewState.decode(storage.value).usageDays, [
      '2026-12-01',
      '2026-12-02',
    ]);
  });

  testWidgets('a tour answered after the return cancels the request', (
    tester,
  ) async {
    await pump(tester);
    await returnFromText(tester);
    final repository = await ProviderScope.containerOf(
      tester.element(find.text('root')),
    ).read(discoveryRepositoryProvider.future);
    await repository.setTourStatus(TourStatus.completed);
    await wait(tester);
    expect(adapter.requests, 0);
  });

  testWidgets('a new install is never asked', (tester) async {
    await pump(tester, eligible: false);
    router.go('/hours/ora/1');
    await tester.pumpAndSettle();
    router.go('/hours');
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 10));
    expect(adapter.requests, 0);
  });
}
