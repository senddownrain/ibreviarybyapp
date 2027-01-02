part of 'firebase_priest_access.dart';

const _exclusiveRoot = 'accessExclusiveV2/catalog/';
final _exclusiveId = RegExp(r'^sx-[a-f0-9]{32}$');
final _exclusiveSet = RegExp(r'^sx-[a-f0-9]{32}-[1-9][0-9]*$');

// The callable recomputes ordinary membership at each check. Only the
// exclusive part has a stored projection and a live revision listener.
@visibleForTesting
AccessEntitlements mergeUniversalProjection(
  AccessEntitlements projection,
  Object? sets,
) {
  if (sets is! List ||
      !sets.every((id) => id is String && accessSetId.hasMatch(id))) {
    throw const PriestAccessException('SERVICE_UNAVAILABLE');
  }
  return AccessEntitlements(projection.profileId, {
    ...projection.allowedSets,
    ...sets.cast<String>(),
  }, projection.revision);
}

@visibleForTesting
AccessIndexPage exclusiveIndexPage(
  Map<String, dynamic>? index,
  String setId,
  AccessContentKind kind,
  int pageSize,
  String? after,
) {
  final ids = index?[kind.name];
  if (!_exclusiveSet.hasMatch(setId) ||
      index?['allowedSets'] is! List ||
      !(index!['allowedSets'] as List).contains(setId) ||
      ids is! List ||
      !ids.every((id) => id is String && _exclusiveId.hasMatch(id))) {
    throw const PriestAccessException('ACCESS_REQUIRED');
  }
  final page = ids
      .cast<String>()
      .where((id) => after == null || id.compareTo(after) > 0)
      .take(pageSize)
      .toList(growable: false);
  return (ids: page, cursor: page.length == pageSize ? page.last : null);
}

/// Reads what a disabled profile denies. Firestore reports a failed App Check
/// with the same `permission-denied`, so the denial counts as lost rights only
/// if the device can still read its own grant right after it. Otherwise
/// [readGrant] throws, and the saved prayers stay until the next check.
@visibleForTesting
Future<T?> readUnlessRightsDenied<T>(
  Future<T> Function() read,
  Future<AccessV2Grant?> Function() readGrant,
) async {
  try {
    return await read();
  } on FirebaseException catch (error) {
    if (error.code != 'permission-denied') rethrow;
    await readGrant();
    return null;
  }
}

/// Uses the same named Auth and disposable Firestore memory delegate as legacy.
class _FirebaseAccessSetsV2
    implements AccessSetsV2Gateway, AccessCatalogFingerprints {
  _FirebaseAccessSetsV2(this._owner);

  final FirebasePriestAccess _owner;
  static const _timeout = FirebasePriestAccess._timeout;
  bool _s1Confirmed = false;
  String? _exclusiveUid;
  String? _exclusiveProfile;
  bool _universal = false;
  bool get _enabled =>
      _owner._app?.options.projectId == 'malitounik-dev' &&
      !const bool.fromEnvironment('PRIEST_USE_EMULATORS');

  // Use the named device credentials for the existing V2 callable. Neither
  // a proof nor a decrypted response enters the Firestore persistence layer.
  Future<Map<String, dynamic>> _call(Map<String, dynamic> data) async {
    final app = _owner._app!;
    final user = _owner._auth?.currentUser;
    if (!_enabled || user == null || !user.isAnonymous) {
      throw const PriestAccessException('ACCESS_REQUIRED');
    }
    final token = await user.getIdToken();
    final check = await FirebaseAppCheckPlatform.instanceFor(
      app: app,
    ).getToken(false);
    if (token == null || check == null || check.isEmpty) {
      throw const PriestAccessException('SERVICE_UNAVAILABLE');
    }
    _owner._own(user.uid);
    final http.Response response;
    try {
      response = await _owner._catalogHttp
          .post(
            Uri.https(
              'europe-west1-${app.options.projectId}.cloudfunctions.net',
              '/accessCodesV2Admin',
            ),
            headers: {
              'Authorization': 'Bearer $token',
              'X-Firebase-AppCheck': check,
              'Content-Type': 'application/json',
            },
            body: jsonEncode({
              'data': {...data, 'scope': 'superadmin_only'},
            }),
          )
          .timeout(_timeout);
    } on http.ClientException {
      throw const PriestAccessException('OFFLINE');
    }
    _owner._own(user.uid);
    if (response.statusCode == 403) {
      throw const PriestAccessException('ACCESS_REQUIRED');
    }
    if (response.statusCode == 429) {
      throw const PriestAccessException('QUOTA_EXHAUSTED');
    }
    if (response.statusCode != 200) {
      throw const PriestAccessException('SERVICE_UNAVAILABLE');
    }
    final result = jsonDecode(utf8.decode(response.bodyBytes))['result'];
    if (result is! Map<String, dynamic>) {
      throw const PriestAccessException('SERVICE_UNAVAILABLE');
    }
    return result;
  }

  platform.FirebaseFirestorePlatform get _db => _owner._privateDb!;
  platform.DocumentReferencePlatform get _mode =>
      _db.doc('priestContentControl/accessSetsV2');
  platform.DocumentReferencePlatform _grant(String uid, {bool? exclusive}) {
    final root = (exclusive ?? (_exclusiveUid == uid)) ? _exclusiveRoot : '';
    return _db.doc('${root}accessDeviceGrantsV2/$uid');
  }

  platform.DocumentReferencePlatform _entitlements(String profileId) => _db.doc(
    '${_exclusiveId.hasMatch(profileId) ? _exclusiveRoot : ''}accessProfilesV2/$profileId/client/entitlements',
  );

  Map<String, dynamic>? _data(platform.DocumentSnapshotPlatform snapshot) {
    if (snapshot.metadata.isFromCache || snapshot.metadata.hasPendingWrites) {
      throw const PriestAccessException('OFFLINE');
    }
    final data = snapshot.data();
    return data == null ? null : Map<String, dynamic>.from(data);
  }

  AccessSetsMode _modeData(Map<String, dynamic>? data) {
    if (data == null) return AccessSetsMode.legacy;
    return switch (data['mode']) {
      'legacy' => AccessSetsMode.legacy,
      'canonical' => AccessSetsMode.canonical,
      _ => AccessSetsMode.suspended,
    };
  }

  AccessV2Grant? _grantData(Map<String, dynamic>? data, String uid) {
    if (data == null) return null;
    if (data
        case {
          'uid': String owner,
          'codeId': String codeId,
          'status': String status,
        }
        when owner == uid &&
            RegExp('^$_symbolsForId{16}\$').hasMatch(codeId) &&
            (status == 'active' || status == 'revoked')) {
      return (codeId: codeId, active: status == 'active');
    }
    throw const PriestAccessException('GRANT_UNREADABLE');
  }

  static const _symbolsForId = '[ABCDEFGHJKLMNPQRSTUVWXYZ2-9]';

  AccessEntitlements _entitlementData(
    Map<String, dynamic>? data,
    String profileId,
  ) {
    if (data case {'allowedSets': List sets, 'revision': int revision}
        when revision >= 1 &&
            sets.every((id) => id is String && accessSetId.hasMatch(id))) {
      return AccessEntitlements(profileId, sets.cast<String>(), revision);
    }
    throw const PriestAccessException('SERVICE_UNAVAILABLE');
  }

  @override
  Future<AccessSetsMode?> readMode(String uid) => _owner._run(() async {
    _owner._own(uid);
    try {
      final mode = _modeData(_data(await _owner._get('auth.mode', _mode)));
      _s1Confirmed = true;
      return mode;
    } on FirebaseException catch (error) {
      if (error.code != 'permission-denied' || _s1Confirmed) rethrow;
      // Both owner-readable paths are denied by the pre-S1 rules. Preserve
      // legacy reads while those rules remain deployed.
      try {
        await _owner._get('auth.v2Grant', _grant(uid));
      } on FirebaseException catch (grantError) {
        if (grantError.code == 'permission-denied') return null;
        rethrow;
      }
      rethrow;
    }
  });

  @override
  Future<AccessV2Grant?> readGrant(String uid) => _owner._run(() async {
    _owner._own(uid);
    var data = _data(
      await _owner._get('auth.v2Grant', _grant(uid, exclusive: false)),
    );
    var exclusive = false;
    if (_enabled && data?['status'] != 'active') {
      final private = _data(
        await _owner._get('auth.v2Grant', _grant(uid, exclusive: true)),
      );
      exclusive = private != null;
      data = private ?? data;
    }
    _universal = exclusive && data?['universal'] == true;
    _owner._own(uid);
    final grant = _grantData(data, uid);
    _exclusiveUid = exclusive && grant != null ? uid : null;
    _exclusiveProfile = _exclusiveUid == uid
        ? (data?['profileId'] as String?)
        : null;
    return grant;
  }, readingGrant: true);

  @override
  Future<AccessEntitlements?> readEntitlements(
    String uid,
    AccessV2Grant grant,
  ) => _owner._run(() async {
    _owner._own(uid);
    if (!grant.active) return null;
    // Legacy entitlement is verified independently and can remain available.
    return readUnlessRightsDenied(() async {
      if (_exclusiveUid == uid) {
        final id = _exclusiveProfile;
        if (id == null || !_exclusiveId.hasMatch(id)) {
          throw const PriestAccessException('GRANT_UNREADABLE');
        }
        final projection = _entitlementData(
          _data(await _owner._get('auth.entitlements', _entitlements(id))),
          id,
        );
        if (!_universal) return projection;
        final catalog = await _call({
          'action': 'catalogSets',
          'codeId': grant.codeId,
        });
        return mergeUniversalProjection(projection, catalog['sets']);
      }
      final code = _data(
        await _owner._get(
          'auth.codeProfile',
          _db.doc('accessCodesV2/${grant.codeId}/client/profile'),
        ),
      );
      final profile = code?['profileId'];
      if (profile is! String || !accessSetId.hasMatch(profile)) {
        throw const PriestAccessException('SERVICE_UNAVAILABLE');
      }
      return _entitlementData(
        _data(await _owner._get('auth.entitlements', _entitlements(profile))),
        profile,
      );
    }, () => readGrant(uid));
  });

  @override
  Future<void> activate(
    String uid,
    AccessSetsV2Code code,
    String deviceName,
  ) => _owner._run(
    () async {
      _owner._own(uid);
      final previous = await readGrant(uid);
      final universal = _enabled && code.canonical.startsWith('UNIVERSAL-');
      if (previous != null && (!universal || previous.codeId == code.codeId)) {
        _confirm(previous, code.codeId);
        return;
      }
      if (universal || (_enabled && code.canonical.startsWith('EXCLUSIVE-'))) {
        try {
          await _call({
            'action': 'activate',
            if (previous != null) 'replaceCodeId': previous.codeId,
            'codeId': code.codeId,
            'activationProof': accessSetsV2CodeProof(code.canonical),
            'deviceName': deviceName.isEmpty ? 'Flutter' : deviceName,
            'client': 'Flutter',
            'platform': kIsWeb ? 'Web' : defaultTargetPlatform.name,
          });
          _confirm(await readGrant(uid), code.codeId);
          return;
        } on PriestAccessException catch (error) {
          final confirmed = await readGrant(uid);
          if (confirmed != null) {
            _confirm(confirmed, code.codeId);
            return;
          }
          // Older ordinary codes can have the same prefix.
          if (error.code != 'ACCESS_REQUIRED') rethrow;
        }
      }
      Object? commitError;
      try {
        final batch = _db.batch();
        batch.set('accessActivationClaimsV2/$uid', {
          'uid': uid,
          'codeId': code.codeId,
          'activationProof': accessSetsV2CodeProof(code.canonical),
          'createdAt': FieldValue.serverTimestamp(),
        });
        batch.set(_grant(uid).path, {
          'uid': uid,
          'codeId': code.codeId,
          'status': 'active',
          'deviceName': deviceName.isEmpty ? 'Flutter' : deviceName,
          'client': 'Flutter',
          'platform': kIsWeb ? 'Web' : defaultTargetPlatform.name,
          'label': '',
          'activatedAt': FieldValue.serverTimestamp(),
          'lastActiveAt': FieldValue.serverTimestamp(),
          'revokedAt': null,
        });
        await batch.commit().timeout(_timeout);
      } catch (error) {
        commitError = error;
      } finally {
        await _owner.clearProtectedMemory();
      }
      // A timed-out or rejected commit can still have raced a successful grant
      // for this UID. Read back from a fresh delegate before interpreting it.
      final confirmed = await readGrant(uid);
      if (confirmed == null && commitError != null) throw commitError;
      _confirm(confirmed, code.codeId);
    },
    activation: true,
    timeoutTask: false,
  );

  void _confirm(AccessV2Grant? grant, String codeId) {
    if (grant == null) throw const PriestAccessException('SERVICE_UNAVAILABLE');
    if (!grant.active) throw const PriestAccessException('REVOKED');
    if (grant.codeId != codeId) {
      throw const PriestAccessException('INVALID_CODE');
    }
  }

  @override
  Future<void> revokeOwn(String uid) => _owner._run(
    () async {
      final grant = await readGrant(uid);
      if (grant?.active != true) return;
      try {
        await _grant(uid)
            .update({
              FieldPath(['status']): 'revoked',
              FieldPath(['revokedAt']): FieldValue.serverTimestamp(),
            })
            .timeout(_timeout);
      } on FirebaseException {
        if ((await readGrant(uid))?.active == false) return;
        rethrow;
      }
      if ((await readGrant(uid))?.active != false) {
        throw const PriestAccessException('SERVICE_UNAVAILABLE');
      }
    },
    readingGrant: true,
    timeoutTask: false,
  );

  @override
  Future<AccessIndexPage> listIds(
    AccessContentKind kind,
    String setId, {
    int pageSize = 50,
    String? after,
  }) => _owner._run(() async {
    if (!accessSetId.hasMatch(setId) || pageSize < 1 || pageSize > 100) {
      throw const PriestAccessException('SERVICE_UNAVAILABLE');
    }
    if (_enabled && _exclusiveSet.hasMatch(setId)) {
      final index = _data(
        await _owner._get(
          'index.${kind.name}',
          _entitlements(setId.substring(0, 35)),
        ),
      );
      return exclusiveIndexPage(index, setId, kind, pageSize, after);
    }
    var query = _db
        .collection('accessSetsV2/$setId/${kind.name}')
        .orderBy([
          [FieldPath.documentId, false],
        ])
        .limit(pageSize);
    if (after != null) query = query.startAfter([after]);
    final page = await _owner._query('index.${kind.name}', query);
    if (page.metadata.isFromCache || page.metadata.hasPendingWrites) {
      throw const PriestAccessException('OFFLINE');
    }
    final ids = page.docs.map((doc) => doc.id).toList(growable: false);
    return (ids: ids, cursor: ids.length == pageSize ? ids.last : null);
  });

  @override
  Future<Map<String, dynamic>?> readContent(
    AccessContentKind kind,
    String id,
  ) => _owner._run(() async {
    if (id.isEmpty || id.contains('/')) return null;
    if (_enabled && _exclusiveId.hasMatch(id)) {
      if (_exclusiveUid == null) return null;
      try {
        final row = await _call({
          'action': 'read',
          'kind': kind.name,
          'id': id,
        });
        return {...row, 'effectivePriestOnly': true};
      } on PriestAccessException catch (error) {
        if (error.code == 'ACCESS_REQUIRED') return null;
        rethrow;
      }
    }
    try {
      final data = _data(
        await _owner._get(
          'payload.${kind.name}',
          _db.collection(kind.collection).doc(id),
        ),
      );
      return data == null
          ? null
          : firestoreToStorable({
              ...data,
              'id': id,
              'effectivePriestOnly': true,
            });
    } on FirebaseException catch (error) {
      // An index entry never authorizes its payload. A missing or
      // conflicting document is omitted; the provider rechecks entitlements.
      if (error.code == 'permission-denied') return null;
      rethrow;
    }
  });

  // The existing ID-only indexes have no revision and the global writer
  // version is admin-only. Masked gets use the same owner token and per-doc
  // Rules, without transferring an unchanged prayer's text.
  @override
  Future<AccessContentFingerprint?> readFingerprint(
    AccessContentKind kind,
    String id,
  ) => _owner._run(() async {
    if (_exclusiveId.hasMatch(id) ||
        const bool.fromEnvironment('PRIEST_USE_EMULATORS')) {
      return null;
    }
    final user = _owner._auth?.currentUser;
    if (user == null) throw const PriestAccessException('ACCESS_REQUIRED');
    final token = await user.getIdToken();
    if (token == null) throw const PriestAccessException('SERVICE_UNAVAILABLE');
    _owner._own(user.uid);
    final project = _owner._app!.options.projectId;
    final uri = Uri(
      scheme: 'https',
      host: 'firestore.googleapis.com',
      pathSegments: [
        'v1',
        'projects',
        project,
        'databases',
        '(default)',
        'documents',
        kind.collection,
        id,
      ],
      queryParameters: {
        'mask.fieldPaths': ['contentHash', 'accessSets', 'effectiveAccessSets'],
      },
    );
    final http.Response response;
    try {
      response = await _owner._catalogHttp.get(
        uri,
        headers: {'Authorization': 'Bearer $token'},
      );
    } on http.ClientException {
      throw const PriestAccessException('OFFLINE');
    }
    _owner._own(user.uid);
    if (response.statusCode == 429) {
      throw const PriestAccessException('QUOTA_EXHAUSTED');
    }
    // Projects enforcing attestation can deny REST. In that case the
    // existing SDK remains the authority and no cached hash is trusted.
    if ([401, 403, 404].contains(response.statusCode)) return null;
    if (response.statusCode != 200) {
      throw const PriestAccessException('SERVICE_UNAVAILABLE');
    }
    final fields = (jsonDecode(response.body) as Map)['fields'] as Map?;
    final hash = (fields?['contentHash'] as Map?)?['stringValue'];
    Set<String> sets(String key) {
      final array = (fields?[key] as Map?)?['arrayValue'] as Map?;
      final values = (array?['values'] as List?) ?? const [];
      return values
          .map((value) => (value as Map)['stringValue'] as String)
          .toSet();
    }

    if (hash is! String) return null;
    return (
      hash: hash,
      ownSets: sets('accessSets'),
      effectiveSets: sets('effectiveAccessSets'),
    );
  });

  @override
  Stream<void> watch(
    String uid, {
    required AccessSetsMode mode,
    required AccessV2Grant? grant,
    required AccessEntitlements? entitlements,
  }) {
    _owner._own(uid);
    final subscriptions = <StreamSubscription<dynamic>>[];
    late final StreamController<void> events;
    void failure(Object error, StackTrace trace) {
      final code = error is FirebaseException ? error.code : '';
      events.addError(
        PriestAccessException(switch (code) {
          'permission-denied' => 'ACCESS_REQUIRED',
          'resource-exhausted' => 'QUOTA_EXHAUSTED',
          _ => 'OFFLINE',
        }),
        trace,
      );
    }

    void listen(
      String operation,
      platform.DocumentReferencePlatform reference,
      bool Function(Map<String, dynamic>?) matches,
    ) {
      var serverSeen = false;
      subscriptions.add(
        reference
            .snapshots(
              includeMetadataChanges: true,
              listenSource: ListenSource.defaultSource,
            )
            .listen((snapshot) {
              if (snapshot.metadata.isFromCache && !serverSeen) return;
              try {
                final data = _data(snapshot);
                _owner._audit(operation, snapshot.exists ? 1 : 0);
                if (!matches(data)) events.add(null);
                serverSeen = true;
              } catch (error, trace) {
                failure(error, trace);
              }
            }, onError: failure),
      );
    }

    events = StreamController<void>(
      onListen: () {
        listen('watch.mode', _mode, (data) => _modeData(data) == mode);
        listen(
          'watch.v2Grant',
          _grant(uid),
          (data) => _grantData(data, uid) == grant,
        );
        if (entitlements != null) {
          final profileId = entitlements.profileId;
          final universal = _universal;
          listen('watch.entitlements', _entitlements(profileId), (data) {
            final latest = _entitlementData(data, profileId);
            return universal
                ? latest.revision == entitlements.revision
                : entitlements.matches(latest);
          });
        }
        subscriptions.add(
          _owner._auth!.idTokenChanges().listen((user) {
            if (user?.uid != uid) events.add(null);
          }, onError: failure),
        );
      },
      onCancel: () async {
        await Future.wait(
          subscriptions.map((subscription) => subscription.cancel()),
        );
      },
    );
    return events.stream;
  }
}
