import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
import 'before/content_store.dart' as old;
import 'before/release_v1_updater.dart' as previous;
import 'before/builder.dart' as fixture;

fixture.FakeTransport generate(int count) {
  final records = fixture.corpus();
  final n = count - records.values.fold<int>(0, (a, v) => a + v.length);
  for (var i = 0; i < n; i++) {
    records['days']!['extra-$i'] = {
      'id': 'extra-$i',
      '_date': '01.12',
      'laudesAnt1': '$i ${"Хвала Богу. " * 90}',
    };
  }
  final transport = fixture.FakeTransport();
  fixture.build(records, seq: 1).publish(transport);
  return transport;
}

Future<void> measure(String label, Future<void> Function() task) async {
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final watch = Stopwatch()..start();
  final gaps = <int>[];
  var last = 0;
  void sample() {
    final now = watch.elapsedMilliseconds;
    gaps.add(now - last);
    last = now;
  }

  final timer = Timer.periodic(
    const Duration(milliseconds: 16),
    (_) => sample(),
  );
  try {
    await task();
    sample();
    gaps.sort();
    print(
      'HF2 $label totalMs=${watch.elapsedMilliseconds} maxGapMs=${gaps.last} gapsOver100=${gaps.where((g) => g > 100).length} samples=${gaps.length}',
    );
  } finally {
    timer.cancel();
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const MaterialApp(
      home: Scaffold(body: Center(child: CircularProgressIndicator())),
    ),
  );
  try {
    print('HF2 DEV ${const String.fromEnvironment("CONTENT_RELEASE_V1_ROOT")}');
    final transport = await compute(generate, 4044);
    print(
      'HF2 4044 bytes=${transport.files.values.fold<int>(0, (n, b) => n + b.length)}',
    );
    for (final before in [true, false]) {
      final dir = await Directory.systemTemp.createTemp('probe');
      Hive.init(dir.path);
      if (before) {
        final store = old.ContentStore.instance..releaseV1Mode = true;
        await store.open(loadBundle: false);
        final client = previous.ContentReleaseV1Updater(transport: transport);
        await measure('before', () async {
          if ((await client.update()).status !=
              previous.ReleaseV1Status.installed)
            throw StateError('before');
        });
        print(
          'HF2 before days=${store.collection("days").keys.length} seq=${store.activeGeneration?["releaseSeq"]}',
        );
      } else {
        final store = ContentStore.instance..releaseV1Mode = true;
        await store.open(loadBundle: false);
        final client = ContentReleaseV1Updater(transport: transport);
        await measure('after', () async {
          if ((await client.update()).status != ReleaseV1Status.installed)
            throw StateError('after');
        });
        print(
          'HF2 after days=${store.collection("days").keys.length} seq=${store.activeGeneration?["releaseSeq"]}',
        );
        await Hive.close();
        Hive.init(dir.path);
        await store.open(loadBundle: false);
        if (store.collection('days').get('extra-4000') == null ||
            store.activeGeneration?['releaseSeq'] != 1)
          throw StateError('reopen');
        print('HF2 offline reopen passed');
      }
      await Hive.close();
      await dir.delete(recursive: true);
    }
    print('HF2 complete');
  } catch (e, st) {
    print('HF2 failed $e $st');
    rethrow;
  }
}
