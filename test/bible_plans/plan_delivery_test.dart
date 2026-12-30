// BIBLE-04N: published plans over a fake CDN and a real Hive box.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mybrev_flutter/bible_plans/asset/bundled_catalog.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_cache.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_delivery.dart';
import 'package:mybrev_flutter/bible_plans/delivery/plan_transport.dart';
import 'package:mybrev_flutter/bible_plans/plan_app.dart';
import 'package:mybrev_flutter/bible_plans/ui/journey/journey_hooks.dart';
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/jcs.dart';
import 'package:mybrev_flutter/providers/content_updates_provider.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';

const _root = 'https://malitounik-dev.web.app/bible-plans/v1/';
const _annual = 'bible-365-malitounik';

class _Cdn implements BiblePlanTransport {
  final files = <String, Uint8List>{};
  final requests = <String>[];
  Completer<void>? hold;
  bool offline = false;

  Future<Uint8List> _get(String path) async {
    requests.add(path);
    if (offline) throw const ReleaseV1Error('transport', 'offline');
    final bytes = files[path];
    if (bytes == null) throw const ReleaseV1Error('transport', 'HTTP 404');
    return bytes;
  }

  @override
  Future<Uint8List> pointer() => _get('current.json');

  @override
  Future<Uint8List> object(String path, int length) async {
    await hold?.future;
    return _get(path);
  }

  /// Returns the path of the published object.
  String publish(
    int seq,
    Map<String, dynamic> catalog, {
    Map<String, Object?> pointer = const {},
  }) {
    final bytes = jcsBytes(catalog);
    final sha = sha256Hex(bytes);
    files['objects/$sha.json'] = bytes;
    files['current.json'] = jcsBytes({
      'transportVersion': 1,
      'schemaVersion': 2,
      'releaseSeq': seq,
      'minReader': 1,
      'corpusSha256': bundledBiblePlanCorpusSha256,
      'bytes': bytes.length,
      'sha256': sha,
      'allowEmpty': (catalog['plans'] as List).isEmpty,
      ...pointer,
    });
    return 'objects/$sha.json';
  }
}

class _IdleContent extends ContentUpdatesNotifier {
  @override
  ContentUpdateState build() => const ContentUpdateState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final plans = BundledBiblePlans();
  late Directory directory;
  late _Cdn cdn;
  late DateTime now;
  late String packed;

  Map<String, dynamic> catalog({int? revision, String? title}) {
    final value = jsonDecode(packed) as Map<String, dynamic>;
    final plan = (value['plans'] as List)
        .cast<Map<String, dynamic>>()
        .singleWhere((plan) => plan['id'] == _annual);
    if (revision != null) plan['revision'] = revision;
    if (title != null) plan['title'] = title;
    return value;
  }

  BiblePlanDelivery open() => BiblePlanDelivery(
    transport: cdn,
    cache: HiveBiblePlanCache(),
    corpus: plans.corpus,
    bundled: plans.catalog,
    now: () => now,
  );
  Future<BiblePlanDelivery> reopen() async {
    await Hive.close();
    return open();
  }

  Future<String?> title(BiblePlanDelivery delivery) async =>
      (await delivery.saved())?.plansById[_annual]?.plan.title;
  Matcher rejects(String code) =>
      throwsA(isA<ReleaseV1Error>().having((e) => e.code, 'code', code));

  setUpAll(() async {
    packed = utf8.decode((await plans.catalog()).canonicalBytes);
  });
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('plan-delivery-');
    Hive.init(directory.path);
    cdn = _Cdn();
    now = DateTime.utc(2027);
  });
  tearDown(() async {
    await Hive.close();
    await directory.delete(recursive: true);
  });

  test(
    'a new revision replaces the packed plans and survives a restart',
    () async {
      var delivery = open();
      expect(await delivery.saved(), isNull);
      cdn.publish(1, catalog(revision: 4, title: 'Новая назва'));
      expect(await delivery.update(), isTrue);
      delivery = await reopen();
      expect(await title(delivery), 'Новая назва');
      cdn.requests.clear();
      expect(await delivery.update(), isFalse);
      expect(cdn.requests, ['current.json']);
    },
  );

  test('damage, conflicts and older releases keep the current plans', () async {
    final delivery = open();
    cdn.publish(5, catalog(revision: 4, title: 'Пятая'));
    await delivery.update();

    cdn.publish(4, catalog(revision: 5, title: 'Чацвёртая'));
    expect(await delivery.update(), isFalse);
    cdn.publish(5, catalog(revision: 5, title: 'Іншая пятая'));
    await expectLater(delivery.update(), rejects('conflict'));
    cdn.publish(6, catalog(revision: 4, title: 'Без рэвізіі'));
    await expectLater(delivery.update(), rejects('conflict'));
    cdn.publish(6, catalog(title: 'Пакет без рэвізіі'));
    await expectLater(delivery.update(), rejects('conflict'));

    final name = cdn.publish(6, catalog(revision: 5));
    final whole = cdn.files[name]!;
    cdn.files[name] = Uint8List.fromList(whole)..[whole.length ~/ 2] ^= 1;
    await expectLater(delivery.update(), rejects('sha'));
    cdn.files[name] = Uint8List.sublistView(whole, 0, whole.length - 1);
    await expectLater(delivery.update(), rejects('bytes'));

    final broken = catalog(revision: 5);
    ((broken['plans'] as List).last as Map)['days'] = <Object>[];
    cdn.publish(6, broken);
    await expectLater(delivery.update(), rejects('schema'));
    cdn.files['current.json'] = Uint8List.fromList(
      utf8.encode('<!DOCTYPE html>'),
    );
    await expectLater(delivery.update(), rejects('json'));
    expect(await title(delivery), 'Пятая');
  });

  test('a catalog for a newer app or another Bible is not accepted', () async {
    final delivery = open();
    for (final pointer in <Map<String, Object?>>[
      {'transportVersion': 2},
      {'schemaVersion': 3},
      {'minReader': 2},
      {'corpusSha256': 'a' * 64},
    ]) {
      cdn.publish(9, catalog(revision: 4), pointer: pointer);
      cdn.requests.clear();
      await expectLater(delivery.update(), rejects('incompatible'));
      expect(cdn.requests, ['current.json']);
    }
    cdn.publish(9, catalog(revision: 4), pointer: {'extra': 1});
    await expectLater(delivery.update(), rejects('schema'));
    // None of them raised the accepted sequence.
    cdn.publish(1, catalog(revision: 4, title: 'Першая'));
    expect(await delivery.update(), isTrue);
  });

  test('a damaged slot falls back and is downloaded again', () async {
    var delivery = open();
    cdn.publish(1, catalog(revision: 4, title: 'Першая'));
    await delivery.update();
    cdn.publish(2, catalog(revision: 5, title: 'Другая'));
    await delivery.update();
    final state = (await HiveBiblePlanCache().state())!;
    await Hive.lazyBox(
      HiveBiblePlanCache.boxName,
    ).put('slot-${state.slot}', Uint8List(3));
    delivery = await reopen();
    expect(await title(delivery), 'Першая');
    expect(await delivery.update(), isTrue);
    expect(await title(delivery), 'Другая');
  });

  test('an interrupted or cancelled download changes nothing', () async {
    final delivery = open();
    cdn.publish(1, catalog(revision: 4, title: 'Першая'));
    await delivery.update();
    cdn.publish(2, catalog(revision: 5, title: 'Другая'));
    cdn.hold = Completer<void>();
    final running = delivery.update();
    expect(delivery.update(), same(running));
    delivery.close();
    final cancelled = expectLater(running, rejects('transport'));
    cdn.hold!.complete();
    await cancelled;
    expect(await title(await reopen()), 'Першая');
  });

  test(
    'an earlier revision and an approved empty catalog are releases',
    () async {
      final delivery = open();
      cdn.publish(1, catalog(revision: 4, title: 'Трэцяя'));
      await delivery.update();
      cdn.publish(2, catalog());
      expect(await delivery.update(), isTrue);
      expect((await delivery.saved())!.plansById[_annual]!.plan.revision, 3);
      final empty = catalog()..['plans'] = <Object>[];
      cdn.publish(3, empty, pointer: {'allowEmpty': false});
      await expectLater(delivery.update(), rejects('schema'));
      cdn.publish(3, empty);
      expect(await delivery.update(), isTrue);
      expect((await delivery.saved())!.plans, isEmpty);
    },
  );

  test('checks are rare and failures back off', () async {
    final delivery = open();
    cdn.offline = true;
    expect(await delivery.updateIfDue(), isFalse);
    expect(await delivery.updateIfDue(), isFalse);
    expect(cdn.requests, hasLength(1));
    now = now.add(const Duration(minutes: 1));
    await delivery.updateIfDue();
    now = now.add(const Duration(minutes: 1));
    await delivery.updateIfDue();
    expect(cdn.requests, hasLength(2));
    cdn
      ..offline = false
      ..publish(1, catalog(revision: 4));
    now = now.add(const Duration(minutes: 1));
    expect(await delivery.updateIfDue(), isTrue);
    cdn.requests.clear();
    now = now.add(const Duration(minutes: 59));
    await delivery.updateIfDue();
    expect(cdn.requests, isEmpty);
  });

  test(
    'the root is fixed and answers other than its own JSON are refused',
    () async {
      // Only MyBrev Test has an address.
      expect(kBiblePlanDeliveryRoot, devMobile ? _root : isNull);
      for (final root in [
        'http://malitounik-dev.web.app/bible-plans/v1/',
        'https://malitounik-dev.web.app/content-release/v1/',
        'https://user@malitounik-dev.web.app/bible-plans/v1/',
        '$_root?x=1',
      ]) {
        expect(
          () => HttpBiblePlanTransport(root),
          throwsA(isA<ReleaseV1Error>()),
        );
      }
      http.Response next = http.Response('{}', 200);
      final seen = <http.BaseRequest>[];
      final transport = HttpBiblePlanTransport(
        _root,
        client: MockClient((request) async {
          seen.add(request);
          return next;
        }),
      );
      const json = {'content-type': 'application/json'};
      next = http.Response(
        '<html>',
        200,
        headers: {'content-type': 'text/html'},
      );
      await expectLater(transport.pointer(), rejects('transport'));
      next = http.Response(
        '',
        302,
        headers: {'location': 'https://example.org'},
      );
      await expectLater(transport.pointer(), rejects('transport'));
      next = http.Response('x' * 4097, 200, headers: json);
      await expectLater(transport.pointer(), rejects('limit'));
      next = http.Response('{}', 200, headers: json);
      expect(await transport.pointer(), [123, 125]);
      expect(seen.map((r) => '${r.url}').toSet(), {'${_root}current.json'});
      expect(
        seen.every((r) => !r.followRedirects && r.url.query.isEmpty),
        isTrue,
      );
      expect(
        () => transport.object('../x.json', 5),
        throwsA(isA<ReleaseV1Error>()),
      );
    },
  );

  test('the open list gets the new plans, and only it asks', () async {
    cdn.publish(1, catalog(revision: 4, title: 'З сеткі'));
    final container = ProviderContainer(
      overrides: [
        ...biblePlanAppOverrides(supported: true),
        biblePlanTransportProvider.overrideWithValue(cdn),
        contentUpdatesProvider.overrideWith(_IdleContent.new),
      ],
    );
    addTearDown(container.dispose);
    Future<String> shown() async => (await container.read(
      biblePlanCatalogProvider.future,
    )).plansById[_annual]!.plan.title;
    expect(await shown(), isNot('З сеткі'));
    expect(cdn.requests, isEmpty);
    final list = container.listen(biblePlanCatalogCheckProvider, (_, _) {});
    for (var i = 0; i < 200 && await shown() != 'З сеткі'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(await shown(), 'З сеткі');
    list.close();
    expect(cdn.requests, hasLength(2));
  });
}
