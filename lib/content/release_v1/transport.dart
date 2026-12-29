import 'dart:async';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:mybrev_flutter/content/release_v1/errors.dart';
import 'package:mybrev_flutter/content/release_v1/format.dart';

/// Reads the exact decompressed bytes of one artifact below the trusted
/// V1 root. Implementations must never follow a redirect, never accept
/// anything but HTTP 200 + JSON, and stop at [maxBytes].
abstract class ReleaseV1Transport {
  /// [path] matches [kReleaseV1PathPattern]. [revalidate]: the mutable
  /// pointer (`no-cache`); immutable artifacts may come from any HTTP cache.
  Future<Uint8List> fetch(
    String path, {
    required int maxBytes,
    bool revalidate = false,
  });
}

/// Default trusted root of the public CDN (Hosting, same origin as the Web).
const kReleaseV1DefaultRoot = 'https://malitounik.by/content-release/v1/';

/// The trusted root: HTTPS (plain HTTP only for a loopback test server),
/// no credentials, query or fragment, path ending in `/content-release/v1/`.
Uri trustedReleaseRoot(String root) {
  final uri = Uri.parse(root);
  final loopback = uri.host == 'localhost' || uri.host == '127.0.0.1';
  if (!(uri.scheme == 'https' || (uri.scheme == 'http' && loopback)) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment ||
      !uri.path.endsWith('/content-release/v1/')) {
    throw ReleaseV1Error('origin', 'Untrusted Content Release root $root');
  }
  return uri;
}

class HttpReleaseV1Transport implements ReleaseV1Transport {
  HttpReleaseV1Transport({
    String root = kReleaseV1DefaultRoot,
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
  }) : root = trustedReleaseRoot(root),
       _client = client ?? http.Client();

  final Uri root;
  final http.Client _client;
  final Duration timeout;

  @override
  Future<Uint8List> fetch(
    String path, {
    required int maxBytes,
    bool revalidate = false,
  }) async {
    if (!kReleaseV1PathPattern.hasMatch(path)) {
      throw ReleaseV1Error('origin', 'Path outside the V1 contract: $path');
    }
    return fetchTrustedArtifact(
      _client,
      root,
      path,
      maxBytes: maxBytes,
      revalidate: revalidate,
      timeout: timeout,
    );
  }

  void close() => _client.close();
}

/// One exact JSON artifact below a trusted [root]: no redirect, only HTTP 200,
/// decoded bytes bounded while they stream. The caller has checked [path].
Future<Uint8List> fetchTrustedArtifact(
  http.Client client,
  Uri root,
  String path, {
  required int maxBytes,
  required bool revalidate,
  required Duration timeout,
}) async {
  final url = root.resolve(path);
  if (url.origin != root.origin || !url.path.startsWith(root.path)) {
    throw const ReleaseV1Error('origin', 'Derived URL left the trusted root');
  }
  final request = http.Request('GET', url)
    ..followRedirects = false
    ..maxRedirects = 0
    // gzip/identity: dart:io asks for gzip and decodes it; a browser
    // decodes on its own. The checks below see decoded bytes only.
    ..headers['Accept'] = 'application/json';
  if (revalidate) request.headers['Cache-Control'] = 'no-cache';
  try {
    final response = await client.send(request).timeout(timeout);
    if (response is http.BaseResponseWithUrl) {
      final finalUrl = (response as http.BaseResponseWithUrl).url;
      if (finalUrl.origin != root.origin || finalUrl.path != url.path) {
        throw const ReleaseV1Error('origin', 'Redirect outside the V1 root');
      }
    }
    if (response.statusCode != 200) {
      throw ReleaseV1Error('transport', 'HTTP ${response.statusCode}');
    }
    final type = (response.headers['content-type'] ?? '')
        .split(';')
        .first
        .trim()
        .toLowerCase();
    if (type != 'application/json') {
      throw ReleaseV1Error('transport', 'Unexpected content type $type');
    }
    final declared = response.contentLength;
    final encoding = response.headers['content-encoding'];
    if (declared != null &&
        (encoding == null || encoding == 'identity') &&
        declared > maxBytes) {
      throw const ReleaseV1Error('limit', 'Artifact exceeds its limit');
    }
    final builder = BytesBuilder(copy: false);
    await for (final chunk in response.stream.timeout(timeout)) {
      builder.add(chunk);
      if (builder.length > maxBytes) {
        throw const ReleaseV1Error('limit', 'Artifact exceeds its limit');
      }
    }
    return builder.takeBytes();
  } on ReleaseV1Error {
    rethrow;
  } on TimeoutException {
    throw const ReleaseV1Error('transport', 'Timed out');
  } on http.ClientException catch (error) {
    throw ReleaseV1Error('transport', error.message);
  }
}
