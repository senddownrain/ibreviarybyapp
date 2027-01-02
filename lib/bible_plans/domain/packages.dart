part of 'catalog.dart';

typedef PackageRead = Future<Uint8List?> Function(String sha, int limit);
typedef PackageWrite = Future<void> Function(String sha, Uint8List bytes);

void _require(bool ok) {
  if (!ok) throw const FormatException('Invalid Bible plan package');
}

Future<Uint8List> _fetch(PackageRead read, String sha, int limit) async {
  _require(RegExp(r'^[a-f0-9]{64}$').hasMatch(sha));
  final bytes = await read(sha, limit);
  _require(bytes != null && bytes.length <= limit && sha256Hex(bytes) == sha);
  return bytes!;
}

Object? _decode(Uint8List bytes) {
  final raw = decodeBiblePlanJson(bytes);
  _require(biblePlanBytesEqual(bytes, jcsBytes(raw)));
  return raw;
}

class BiblePackageIndex {
  BiblePackageIndex._(this.entries, this.corpus);
  final Map<String, JsonObject> entries;
  final BiblePlanCorpusIndex corpus;

  static Future<BiblePackageIndex> open(
    String trustedRoot,
    PackageRead read,
    BiblePlanCorpusIndex corpus,
  ) async {
    final raw = planObject(_decode(await _fetch(read, trustedRoot, 65536)), '');
    planFields(raw, '', {'format', 'corpus', 'plans'});
    _require(raw['format'] == 2 && raw['corpus'] == corpus.corpusSha256);
    final entries = <String, JsonObject>{};
    for (final item in planList(raw['plans'], '', 64, 'PLANS')) {
      final row = planObject(item, '');
      planFields(row, '', {'id', 'title', 'revision', 'manifest'});
      final id = planId(row['id'], '');
      _require(
        !entries.containsKey(id) &&
            row['revision'] is int &&
            (row['revision'] as int) > 0 &&
            row['title'] is String &&
            row['manifest'] is String,
      );
      entries[id] = Map.unmodifiable(row);
    }
    return BiblePackageIndex._(Map.unmodifiable(entries), corpus);
  }

  Future<ValidatedBiblePlan> load(String id, PackageRead read) async {
    final entry = entries[id]!;
    final result = await readPlanPackage(
      entry['manifest'] as String,
      read,
      corpus,
    );
    _require(
      result.plan.id == id &&
          result.plan.title == entry['title'] &&
          result.plan.revision == entry['revision'],
    );
    return result;
  }
}

// Each row can contribute text only. Position, ID and the entire schedule
// come from the normal snapshot validator, never from downloaded copy.
Future<ValidatedBiblePlan> readPlanPackage(
  String root,
  PackageRead read,
  BiblePlanCorpusIndex corpus,
) async {
  final manifest = await _fetch(read, root, 8192);
  final raw = planObject(_decode(manifest), '');
  planFields(raw, '', {
    'format',
    'id',
    'revision',
    'schedule',
    'parts',
    'corpus',
  });
  _require(raw['format'] == 2 && raw['corpus'] == corpus.corpusSha256);
  final sha = raw['schedule'] as String;
  final schedule = await _fetch(read, sha, 524288);
  final checked = await restoreBiblePlanSnapshot(
    schedule,
    expectedPlanSha256: sha,
    corpus: corpus,
    expectedCorpusSha256: corpus.corpusSha256,
  );
  final original = checked.catalog?.plans.single.plan;
  _require(
    original != null &&
        original.id == raw['id'] &&
        original.revision == raw['revision'],
  );
  final source = (planObject(_decode(schedule), '')['days'] as List)
      .cast<JsonObject>();
  final days = <BiblePlanDay>[];
  final blobs = <String, Uint8List>{sha: schedule};
  const fields = {'title', 'before', 'after', 'question', 'prayer'};
  for (final key in planList(raw['parts'], '', 32, 'PARTS')) {
    final part = await _fetch(read, key as String, 65536);
    _require(!blobs.containsKey(key));
    blobs[key] = part;
    for (final value in planList(_decode(part), '', 1500, 'ROWS')) {
      final row = planObject(value, '');
      planFields(row, '', {'id'}, fields);
      final i = days.length;
      _require(
        i < source.length &&
            source[i]['id'] == row['id'] &&
            !source[i].keys.any(fields.contains),
      );
      final day = {...source[i], ...row};
      _require(jcsBytes(day).length <= 32768);
      days.add(
        readBiblePlanDay(
          day,
          '',
          row['id'] as String,
          original!.days[i].readings,
        ),
      );
    }
  }
  _require(days.length == source.length);
  final plan = BiblePlan(
    id: original!.id,
    revision: original.revision,
    kind: original.kind,
    title: original.title,
    description: original.description,
    days: days,
  );
  return ValidatedBiblePlan._(
    plan,
    manifest,
    corpus,
    schedule: schedule,
    objects: blobs,
  );
}

/// Immutable blobs precede the single durable pointer update. Only this
/// installer writes a plan's pointer. A failed stage never changes it.
class BiblePackageStore {
  BiblePackageStore(
    this.read,
    this.write,
    this.pointer,
    this.activate,
    this.corpus,
  );
  final PackageRead read;
  final PackageWrite write;
  final Future<List<String>> Function(String id) pointer;
  final Future<void> Function(String id, List<String> roots) activate;
  final BiblePlanCorpusIndex corpus;
  Future<void> _tail = Future.value();

  Future<void> maintenance(Future<void> Function() task) {
    final next = _tail.then((_) => task());
    _tail = next.catchError((Object _) {});
    return next;
  }

  Future<void> rollback(String id) => maintenance(() async {
    final roots = await pointer(id);
    _require(roots.length == 2);
    final prior = await readPlanPackage(roots.last, read, corpus);
    _require(prior.plan.id == id);
    await activate(id, roots.reversed.toList());
  });

  Future<ValidatedBiblePlan?> saved(String id) async {
    for (final root in (await pointer(id)).take(2)) {
      try {
        final plan = await readPlanPackage(root, read, corpus);
        if (plan.plan.id == id) return plan;
      } catch (_) {
        /* Try the previous verified revision. */
      }
    }
    return null;
  }

  Future<ValidatedBiblePlan> install(
    BiblePackageIndex index,
    String id,
    PackageRead download, {
    bool rollback = false,
    bool requireComplete = false,
  }) {
    final next = _tail.then((_) async {
      _require(index.corpus.corpusSha256 == corpus.corpusSha256);
      final prior = await saved(id);
      final entry = index.entries[id]!;
      if (prior?.planSha256 == entry['manifest']) return prior!;
      if (prior != null && !rollback) {
        _require((entry['revision'] as int) > prior.plan.revision);
      }
      final loaded = await index.load(id, download);
      if (requireComplete) {
        _require(
          loaded.plan.days.every(
            (day) => [
              day.title,
              day.before,
              day.after,
              day.question,
              day.prayer,
            ].every((v) => v != null && v.trim().isNotEmpty),
          ),
        );
      }
      for (final blob in loaded.objects.entries) {
        await write(blob.key, blob.value);
      }
      await write(loaded.planSha256, loaded.canonicalBytes);
      final verified = await index.load(id, read);
      await activate(id, [
        verified.planSha256,
        if (prior != null) prior.planSha256,
      ]);
      return verified;
    });
    _tail = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }
}
