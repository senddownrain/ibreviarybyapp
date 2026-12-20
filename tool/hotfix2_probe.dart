import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hive/hive.dart';
import 'package:mybrev_flutter/content/content_store.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/content/release_v1/release_v1_updater.dart';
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

String peakRss() {
  try {
    final status = File('/proc/self/status').readAsStringSync();
    return RegExp(
          r'^VmHWM:[ \t]+(\d+) kB',
          multiLine: true,
        ).firstMatch(status)?.group(1) ??
        'unavailable';
  } on FileSystemException {
    return 'unavailable';
  }
}

class OfflineTransport implements ReleaseV1Transport {
  @override
  Future<Uint8List> fetch(
    String path, {
    required int maxBytes,
    bool revalidate = false,
  }) async {
    throw const ReleaseV1Error('transport', 'Offline probe');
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
    final dir = Directory('${Directory.systemTemp.path}/hotfix2-after');
    await dir.create(recursive: true);
    final marker = File('${dir.path}/activated');
    final store = ContentStore.instance..releaseV1Mode = true;
    final reopening = await marker.exists();
    final transport = reopening ? null : await compute(generate, 4044);
    if (transport != null) {
      print(
        'HF2 4044 bytes=${transport.files.values.fold<int>(0, (n, b) => n + b.length)}',
      );
    }
    Hive.init(dir.path);
    await store.open(loadBundle: false);
    final client = ContentReleaseV1Updater(
      transport: transport ?? OfflineTransport(),
    );
    if (transport != null) {
      await measure('after', () async {
        if ((await client.update()).status != ReleaseV1Status.installed) {
          throw StateError('Expected installation');
        }
      });
      print('HF2 after peakRssKiB=${peakRss()}');
    } else {
      try {
        await client.update();
        throw StateError('Expected offline update to fail');
      } on ReleaseV1Error catch (error) {
        if (error.code != 'transport') rethrow;
      }
    }
    final sha = store.activeGeneration?['manifestSha'];
    final days = store.collection('days');
    final count = kReleaseV1Collections.fold<int>(
      0,
      (n, name) => n + store.collection(name).keys.length,
    );
    final row = days.get('extra-4000') as Map?;
    if (count != 4044 ||
        days.keys.length != 4033 ||
        row?['laudesAnt1'] != '4000 ${"Хвала Богу. " * 90}' ||
        store.activeGeneration?['releaseSeq'] != 1 ||
        sha is! String) {
      throw StateError('Invalid active generation, docs=$count');
    }
    await Hive.close();
    if (reopening) {
      if (sha != await marker.readAsString()) {
        throw StateError('Reopened a different generation');
      }
      print('HF2 offline restart passed pid=$pid docs=$count seq=1');
    } else {
      await marker.writeAsString(sha, flush: true);
      print('HF2 activated pid=$pid docs=$count seq=1');
    }
  } catch (e, st) {
    print('HF2 failed $e $st');
    rethrow;
  }
}
