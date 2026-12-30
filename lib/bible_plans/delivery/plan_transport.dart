import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/transport.dart';
import 'package:mybrev_flutter/services/mobile_environment.dart';

import 'plan_pointer.dart';

/// Where this build reads published plans; null keeps the packed ones only.
/// Only MyBrev Test has an address. Production needs a decision of the owner.
const String? kBiblePlanDeliveryRoot = devMobile
    ? 'https://malitounik-dev.web.app/bible-plans/v1/'
    : null;

final _object = RegExp(r'^objects/[a-f0-9]{64}\.json$');

/// Exact decoded bytes below the fixed root. Requests carry nothing about the
/// reader or the chosen plan.
abstract interface class BiblePlanTransport {
  Future<Uint8List> pointer();
  Future<Uint8List> object(String path, int length);
}

final class HttpBiblePlanTransport implements BiblePlanTransport {
  HttpBiblePlanTransport(
    String root, {
    http.Client? client,
    this.timeout = const Duration(seconds: 20),
  }) : root = _trusted(root),
       _client = client ?? http.Client();

  final Uri root;
  final Duration timeout;
  final http.Client _client;

  static Uri _trusted(String root) {
    final uri = Uri.parse(root);
    if (uri.scheme != 'https' ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasQuery ||
        uri.hasFragment ||
        uri.path != '/bible-plans/v1/') {
      throw const ReleaseV1Error('origin', 'Untrusted Bible plan root');
    }
    return uri;
  }

  @override
  Future<Uint8List> pointer() => fetchTrustedArtifact(
    _client,
    root,
    kBiblePlanPointerPath,
    maxBytes: kBiblePlanPointerMaxBytes,
    revalidate: true,
    timeout: timeout,
  );

  @override
  Future<Uint8List> object(String path, int length) {
    if (!_object.hasMatch(path) || length > kBiblePlanCatalogMaxBytes) {
      throw const ReleaseV1Error('origin', 'Path outside the plan contract');
    }
    return fetchTrustedArtifact(
      _client,
      root,
      path,
      maxBytes: length,
      revalidate: false,
      timeout: timeout,
    );
  }

  /// Also cancels a running download.
  void close() => _client.close();
}
