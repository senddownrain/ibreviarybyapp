import 'dart:io';
import 'dart:typed_data';

import 'package:mybrev_flutter/content/release_v1/transport.dart';

const fixtureBasePath = '/content-release/v1/';

class _VmHttpOverrides extends HttpOverrides {}

class FixtureServer {
  FixtureServer(this.server, this.hosting, this.pointer) {
    server.listen(_serve);
  }

  final HttpServer server;
  final List<String> hosting;
  String pointer;
  final Set<String> removed = {};
  final List<String> requests = [];
  final Set<String> badRequests = {};
  String? fault;

  HttpReleaseV1Transport transport() => HttpOverrides.runWithHttpOverrides(
    () => HttpReleaseV1Transport(
      root: 'http://127.0.0.1:${server.port}$fixtureBasePath',
    ),
    _VmHttpOverrides(),
  );

  Future<void> _serve(HttpRequest request) async {
    final path = request.uri.path;
    requests.add(path);
    final response = request.response;
    if (request.method != 'GET' ||
        request.headers.value(HttpHeaders.acceptHeader) != 'application/json' ||
        !path.startsWith(fixtureBasePath) ||
        (path.endsWith('/current.json') &&
            request.headers.value(HttpHeaders.cacheControlHeader) !=
                'no-cache')) {
      badRequests.add(path);
      response.statusCode = HttpStatus.badRequest;
      await response.close();
      return;
    }
    final name = path.substring(fixtureBasePath.length);
    final files = name == 'current.json'
        ? [File(pointer)]
        : [for (final directory in hosting) File('$directory$path')];
    final file = files.where((file) => file.existsSync()).firstOrNull;
    if (file == null || removed.contains(path.substring(1))) {
      response.statusCode = HttpStatus.notFound;
      await response.close();
      return;
    }
    response.headers.contentType = ContentType.json;
    var bytes = file.readAsBytesSync();
    if (name.startsWith('objects/')) {
      switch (fault) {
        case 'redirect':
          response.statusCode = HttpStatus.found;
          response.headers.set(
            HttpHeaders.locationHeader,
            '$fixtureBasePath'
            'redirected',
          );
          await response.close();
          return;
        case 'html':
          response.headers.contentType = ContentType.html;
        case 'oversize':
          response.contentLength = 2 * 1024 * 1024 + 1;
          response.add(Uint8List(2 * 1024 * 1024 + 1));
          await response.close();
          return;
        case 'truncate':
          bytes = Uint8List.sublistView(bytes, 0, bytes.length - 1);
      }
    }
    // IOClient sees decompressed bytes, just as on Hosting.
    response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
    response.add(gzip.encode(bytes));
    await response.close();
  }

  int get objects =>
      requests.where((p) => p.startsWith('${fixtureBasePath}objects/')).length;
}
