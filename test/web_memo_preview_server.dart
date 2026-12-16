// 웹 빌드를 같은 출처의 흉내 서버와 함께 연다.
//
//   /opt/homebrew/bin/flutter build web --release
//   dart run test/web_memo_preview_server.dart
//
// 기본 주소는 http://127.0.0.1:4173 이다. 메모는 이 프로세스 안에만 있다.
import 'dart:convert';
import 'dart:io';

Future<void> main(List<String> args) async {
  final port = args.isEmpty ? 4173 : int.parse(args.first);
  final root = Directory('build/web');
  if (!root.existsSync()) {
    stderr.writeln('build/web 가 없다. 먼저 flutter build web --release 를 실행한다.');
    exitCode = 1;
    return;
  }

  final memos = <String, Map<String, Object?>>{};
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
  stdout.writeln('web memo preview http://127.0.0.1:$port');

  await for (final request in server) {
    try {
      if (request.uri.path.startsWith('/api/')) {
        await _api(request, memos);
      } else {
        await _file(request, root);
      }
    } catch (error) {
      stderr.writeln('preview ${request.method} ${request.uri.path} failed');
      request.response.statusCode = HttpStatus.internalServerError;
      await request.response.close();
    }
  }
}

Future<void> _api(
  HttpRequest request,
  Map<String, Map<String, Object?>> memos,
) async {
  request.response.headers.contentType = ContentType.json;
  request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
  final parts = request.uri.pathSegments;
  if (request.method == 'GET' && request.uri.path == '/api/memos') {
    final listed = memos.values.toList()
      ..sort((a, b) {
        final bySort = (a['sortIndex']! as num).compareTo(b['sortIndex']! as num);
        if (bySort != 0) return bySort;
        final aId = ((a['memo']! as Map)['id'] ?? '') as String;
        final bId = ((b['memo']! as Map)['id'] ?? '') as String;
        return aId.compareTo(bId);
      });
    request.response.write(jsonEncode({'memos': listed}));
    await request.response.close();
    return;
  }
  if (parts.length == 3 && parts[0] == 'api' && parts[1] == 'memos') {
    final id = parts[2];
    if (request.method == 'PUT') {
      final body = jsonDecode(await utf8.decoder.bind(request).join());
      if (body is! Map || body['memo'] is! Map || body['sortIndex'] is! num) {
        request.response.statusCode = HttpStatus.badRequest;
        await request.response.close();
        return;
      }
      final memo = (body['memo'] as Map).map(
        (key, value) => MapEntry(key.toString(), value),
      );
      final base = body['baseUpdatedAt'];
      final current = memos[id];
      final currentUpdated = current == null
          ? null
          : (current['memo']! as Map)['updatedAt'];
      final created = base == null && current == null;
      final matches = base is String && base == currentUpdated;
      if (!created && !matches) {
        request.response.statusCode = HttpStatus.conflict;
        if (current != null) request.response.write(jsonEncode(current));
        await request.response.close();
        return;
      }
      final stored = {'memo': memo, 'sortIndex': body['sortIndex']};
      memos[id] = stored;
      request.response.write(jsonEncode(stored));
      await request.response.close();
      return;
    }
    if (request.method == 'DELETE') {
      final base = request.uri.queryParameters['baseUpdatedAt'];
      final current = memos[id];
      final memo = current?['memo'];
      final updated = memo is Map ? memo['updatedAt'] : null;
      final deletedAt = memo is Map ? memo['deletedAt'] : null;
      if (current != null && deletedAt is String && base == updated) {
        memos.remove(id);
        request.response.write(jsonEncode({'ok': true}));
      } else {
        request.response.statusCode = HttpStatus.conflict;
        if (current != null) request.response.write(jsonEncode(current));
      }
      await request.response.close();
      return;
    }
  }
  request.response.statusCode = HttpStatus.notFound;
  await request.response.close();
}

ContentType _contentType(String name) {
  if (name.endsWith('.html')) return ContentType.html;
  if (name.endsWith('.js')) {
    return ContentType('text', 'javascript', charset: 'utf-8');
  }
  if (name.endsWith('.css')) return ContentType('text', 'css', charset: 'utf-8');
  if (name.endsWith('.json')) return ContentType.json;
  if (name.endsWith('.wasm')) return ContentType('application', 'wasm');
  if (name.endsWith('.png')) return ContentType('image', 'png');
  if (name.endsWith('.svg')) return ContentType('image', 'svg+xml');
  return ContentType.binary;
}

Future<void> _file(HttpRequest request, Directory root) async {
  var relative = request.uri.path;
  if (relative == '/') relative = '/index.html';
  final rootPath = root.absolute.path;
  final file = File('$rootPath$relative').absolute;
  final inside =
      file.path == rootPath ||
      file.path.startsWith('$rootPath${Platform.pathSeparator}');
  if (!inside || !file.existsSync()) {
    final fallback = File('$rootPath${Platform.pathSeparator}index.html');
    request.response.headers.contentType = ContentType.html;
    request.response.write(await fallback.readAsString());
    await request.response.close();
    return;
  }
  request.response.headers.contentType = _contentType(file.path);
  await request.response.addStream(file.openRead());
  await request.response.close();
}
