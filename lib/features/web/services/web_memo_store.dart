import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../../l10n/app_strings.dart';
import '../../../models/memo.dart';
import '../../../services/settings_service.dart';

/// 최신 목록에서 [updated] 와 같은 id 만 바꾼다.
/// 그 id 가 없으면 끝에 더한다. 사본 id 도 이렇게 서버로 보낸다.
List<Memo> replaceMemoInList(List<Memo> latest, Memo updated) {
  var found = false;
  final next = <Memo>[];
  for (final memo in latest) {
    if (memo.id == updated.id) {
      next.add(updated);
      found = true;
    } else {
      next.add(memo);
    }
  }
  if (!found) next.add(updated);
  return next;
}

/// 409 로 서버 글을 그대로 둔 뒤, 쓰던 글을 옮긴 새 메모.
class WebMemoRewrite {
  const WebMemoRewrite({required this.fromId, required this.memo});

  final String fromId;
  final Memo memo;
}

/// 화면이 듣는 저장 상태. 저장 부품은 화면을 직접 부르지 않는다.
class WebMemoHooks {
  const WebMemoHooks({
    this.readFailed,
    this.authExpired,
    this.saveFailed,
    this.holdLocal,
    this.loaded,
    this.conflict,
    this.listChanged,
    this.rewrite,
  });

  final void Function(bool value)? readFailed;
  final void Function(bool value)? authExpired;
  final void Function(bool value)? saveFailed;
  final void Function(bool value)? holdLocal;
  final VoidCallback? loaded;
  final VoidCallback? conflict;
  final VoidCallback? listChanged;
  final void Function(WebMemoRewrite rewrite)? rewrite;
}

/// 브라우저 메모 저장. 주소는 같은 출처의 `/api/…`.
///
/// 화면은 목록 전체를 넘긴다. 여기가 마지막 읽기와 비교해 바뀐 메모만 PUT 한다.
/// 읽기에 한 번도 성공하지 않았으면 저장하지 않는다.
class WebMemoStore {
  WebMemoStore({
    http.Client? client,
    Uri? origin,
    this.hooks = const WebMemoHooks(),
  }) : _client = client ?? http.Client(),
       _origin = origin;

  static String get conflictMarker => AppStrings.fromCode(
    SettingsService.instance.languageCode.value,
  ).webConflictMarker;

  final http.Client _client;
  final Uri? _origin;
  final WebMemoHooks hooks;

  final Map<String, _Row> _rows = {};
  final Map<String, String> _forkOf = {};

  /// 편집 중인 id 의 PUT 기준 `updatedAt`. 목록을 다시 읽어도 바꾸지 않는다.
  final Map<String, String> _editBase = {};

  /// 편집을 연 id → 지금 기준을 둔 id. 409 사본이 되면 사본 id 로 옮긴다.
  final Map<String, String> _editOpened = {};

  /// 저장이 실패한 변경. 다시 읽은 최신 목록 위에 이 메모만 얹어 보여 주고, 다음 저장도 이것만 보낸다.
  final Map<String, Memo> _failed = {};
  final Set<String> _failedRemovals = {};

  /// 읽기를 시작한 뒤 이 값이 늘면, 그 읽기 응답으로 기억한 행을 바꾸지 않는다.
  int _writeEpoch = 0;
  bool _everLoaded = false;
  bool _readLatched = false;
  Future<void> _queue = Future<void>.value();

  /// 마지막으로 기억한 서버 목록. 실패한 로컬 변경은 섞지 않는다.
  List<Memo> get cachedMemos => _sortedMemos();

  /// 화면이 읽기를 시작한 시각. 그 뒤 [noteWrite] 가 있으면 그 응답으로 목록을 갈지 않는다.
  int get writeGeneration => _writeEpoch;

  Uri get _root => _origin ?? Uri.base;

  Future<List<Memo>> loadMemos({bool throwOnError = false}) {
    final seen = _writeEpoch;
    return _enqueue(() => _load(throwOnError: throwOnError, seenWrite: seen));
  }

  Future<bool> saveMemos(List<Memo> memos) {
    noteWrite();
    return _enqueue(() => _save(memos));
  }

  /// 최신 목록에 [changed] 만 얹어 저장한다. [removed] 는 목록에서 뺀다.
  /// [order] 가 있으면 그 id 순서를 쓰고, 내용은 이번 변경·실패분·최신 행만 쓴다.
  Future<bool> saveChanges({
    required List<Memo> changed,
    List<String> removed = const [],
    List<String>? order,
  }) {
    noteWrite();
    return _enqueue(
      () => _saveChanges(changed: changed, removed: removed, order: order),
    );
  }

  /// 이 화면이 메모를 고쳤다. 이미 떠나 있는 읽기는 행을 덮지 않는다.
  void noteWrite() {
    _writeEpoch++;
  }

  /// 편집 화면을 열 때 부른다. 기준은 화면이 연 [opened] 에 고정한다.
  /// 최신 행과 내용이 같으면 그 행의 `updatedAt`, 다르면 [opened] 의 `updatedAt`.
  /// 행이 아직 없으면 열림만 기록하고, 첫 저장 성공 때 응답의 `updatedAt` 을 기준으로 둔다.
  void beginEdit(Memo opened) {
    final id = opened.id;
    _editOpened[id] = id;
    final row = _rows[id];
    if (row == null) return;
    if (opened.content == row.content) {
      _editBase[id] = row.updatedAt;
    } else {
      _editBase[id] = opened.updatedAt.toUtc().toIso8601String();
    }
  }

  /// 화면을 닫고 마지막 저장이 끝난 뒤 부른다. 고정 기준을 푼다.
  void endEdit(String openedId) {
    final current = _editOpened.remove(openedId);
    if (current == null) return;
    _editBase.remove(current);
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    final result = _queue.then((_) => action());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  Future<List<Memo>> _load({
    required bool throwOnError,
    required int seenWrite,
  }) async {
    try {
      final response = await _send('GET', '/api/memos');
      if (_isAuth(response.status)) {
        hooks.authExpired?.call(true);
        throw const _AuthSignal();
      }
      if (response.status != 200) {
        throw FormatException('Could not read existing memos (${response.status})');
      }
      // 이 읽기를 보낸 뒤 화면이 메모를 고쳤으면, 늦은 응답으로 행을 되돌리지 않는다.
      if (seenWrite != _writeEpoch) return _view();
      final parsed = _parseList(response.body);
      _rows
        ..clear()
        ..addEntries(parsed.map((row) => MapEntry(row.id, row)));
      _forkOf.clear();
      // 편집 중 기준(_editBase)은 다시 읽기로 바꾸지 않는다.
      _everLoaded = true;
      hooks.loaded?.call();
      hooks.authExpired?.call(false);
      if (!_readLatched) hooks.readFailed?.call(false);
      return _view();
    } on _AuthSignal {
      if (throwOnError) {
        throw const FormatException('Could not read existing memos');
      }
      return _everLoaded ? _view() : const [];
    } catch (e) {
      debugPrint('[WebMemoStore.load] failed');
      if (!_everLoaded) _latchReadFailure();
      if (throwOnError) {
        if (e is FormatException) rethrow;
        throw const FormatException('Could not read existing memos');
      }
      return _everLoaded ? _view() : const [];
    }
  }

  void _latchReadFailure() {
    _readLatched = true;
    hooks.readFailed?.call(true);
  }

  Future<bool> _saveChanges({
    required List<Memo> changed,
    required List<String> removed,
    required List<String>? order,
  }) async {
    final pending = Map<String, Memo>.of(_failed);
    final removals = {..._failedRemovals, ...removed};
    for (final id in removals) {
      pending.remove(id);
    }
    for (final memo in changed) {
      if (removals.contains(memo.id)) continue;
      pending[memo.id] = memo;
    }
    final next = _overlay(pending: pending, removed: removals, order: order);
    final ok = await _save(next);
    if (ok) {
      for (final id in pending.keys) {
        _failed.remove(id);
      }
      _failedRemovals.removeAll(removals);
    } else {
      _failed
        ..clear()
        ..addAll(pending);
      _failedRemovals
        ..clear()
        ..addAll(removals);
    }
    return ok;
  }

  /// 서버가 기억한 목록 위에, 이번 변경과 이전에 실패한 변경만 얹는다.
  List<Memo> _overlay({
    required Map<String, Memo> pending,
    required Set<String> removed,
    required List<String>? order,
  }) {
    final latest = _sortedMemos();
    final byId = <String, Memo>{};
    for (final memo in latest) {
      if (removed.contains(memo.id)) continue;
      byId[memo.id] = pending[memo.id] ?? memo;
    }
    for (final memo in pending.values) {
      if (removed.contains(memo.id)) continue;
      byId.putIfAbsent(memo.id, () => memo);
    }
    final next = <Memo>[];
    final seen = <String>{};
    if (order != null) {
      for (final id in order) {
        final item = byId[id];
        if (item == null || !seen.add(id)) continue;
        next.add(item);
      }
    }
    for (final memo in latest) {
      final item = byId[memo.id];
      if (item == null || !seen.add(memo.id)) continue;
      next.add(item);
    }
    for (final memo in byId.values) {
      if (seen.add(memo.id)) next.add(memo);
    }
    return next;
  }

  /// 화면에 돌려줄 목록. 서버 행 위에 아직 못 저장한 변경만 얹는다.
  List<Memo> _view() {
    if (_failed.isEmpty && _failedRemovals.isEmpty) return _sortedMemos();
    return _overlay(pending: _failed, removed: _failedRemovals, order: null);
  }

  Future<bool> _save(List<Memo> incoming) async {
    if (_readLatched || !_everLoaded) {
      hooks.holdLocal?.call(true);
      return false;
    }

    final incomingIds = incoming.map((m) => m.id).toSet();
    final sortOf = _assignSort(incoming);
    final puts = <_Put>[];
    var listChanged = false;
    var conflicts = 0;

    for (final memo in incoming) {
      final forkId = _forkOf[memo.id];
      if (forkId != null) {
        final server = _rows[memo.id];
        if (server != null && _fieldsDiffer(memo, server)) {
          final forkRow = _rows[forkId];
          final forked = _forkMemo(memo, forkId, forkRow);
          final forkSort = forkRow?.sortIndex ?? _sortJustAfter(server.sortIndex);
          if (forkRow == null ||
              _fieldsDiffer(forked, forkRow) ||
              forkSort != forkRow.sortIndex) {
            puts.add(
              _Put(
                memo: forked,
                row: forkRow,
                sortIndex: forkSort,
                keepUpdatedAt: false,
              ),
            );
          }
          listChanged = true;
          continue;
        }
        _forkOf.remove(memo.id);
      }

      final row = _rows[memo.id];
      final nextSort = sortOf[memo.id] ?? 1;
      if (row == null) {
        puts.add(
          _Put(memo: memo, row: null, sortIndex: nextSort, keepUpdatedAt: false),
        );
        continue;
      }
      final fieldsChanged = _fieldsDiffer(memo, row);
      final sortChanged = nextSort != row.sortIndex;
      if (!fieldsChanged && !sortChanged) continue;
      puts.add(
        _Put(
          memo: memo,
          row: row,
          sortIndex: nextSort,
          keepUpdatedAt: !fieldsChanged,
        ),
      );
    }

    final deletes = <_Row>[];
    for (final row in _rows.values.toList()) {
      if (incomingIds.contains(row.id)) continue;
      if (_forkOf.containsValue(row.id)) {
        listChanged = true;
        continue;
      }
      if (row.inTrash) {
        deletes.add(row);
      } else {
        listChanged = true;
      }
    }

    try {
      for (final put in puts) {
        final outcome = await _put(put);
        if (outcome.status == _Status.auth) {
          hooks.authExpired?.call(true);
          hooks.holdLocal?.call(true);
          return false;
        }
        if (outcome.status == _Status.failed) {
          hooks.saveFailed?.call(true);
          hooks.holdLocal?.call(true);
          return false;
        }
        if (outcome.status == _Status.conflict) {
          if (!outcome.forkSaved) {
            hooks.saveFailed?.call(true);
            hooks.holdLocal?.call(true);
            return false;
          }
          conflicts += 1;
          listChanged = true;
        }
      }
      for (final row in deletes) {
        final outcome = await _delete(row);
        if (outcome == _Status.auth) {
          hooks.authExpired?.call(true);
          hooks.holdLocal?.call(true);
          return false;
        }
        if (outcome == _Status.failed) {
          hooks.saveFailed?.call(true);
          hooks.holdLocal?.call(true);
          return false;
        }
        if (outcome == _Status.conflict) listChanged = true;
      }
    } catch (e) {
      debugPrint('[WebMemoStore.save] failed');
      hooks.saveFailed?.call(true);
      hooks.holdLocal?.call(true);
      return false;
    }

    hooks.saveFailed?.call(false);
    hooks.authExpired?.call(false);
    hooks.holdLocal?.call(false);
    if (conflicts > 0) hooks.conflict?.call();
    if (listChanged) hooks.listChanged?.call();
    return true;
  }

  Future<_Outcome> _put(_Put put) async {
    final memoJson = _merge(put);
    final response = await _send(
      'PUT',
      '/api/memos/${put.memo.id}',
      body: {
        'memo': memoJson,
        'sortIndex': put.sortIndex,
        'baseUpdatedAt': _editBase[put.memo.id] ?? put.row?.updatedAt,
      },
    );
    if (_isAuth(response.status)) return const _Outcome(_Status.auth);
    if (response.status == 200) {
      _rememberResponse(response.body, fallback: memoJson, sortIndex: put.sortIndex);
      _noteEditSaved(put.memo.id);
      return const _Outcome(_Status.ok);
    }
    if (response.status == 409) {
      final server = _rememberConflict(response.body, put);
      final forkSaved = await _saveFork(put.memo, server);
      return _Outcome(_Status.conflict, forkSaved: forkSaved);
    }
    return const _Outcome(_Status.failed);
  }

  Future<bool> _saveFork(Memo mine, _Row? server) async {
    if (server == null) return false;
    if (_forkOf.containsKey(server.id)) return true;
    final fork = _forkMemo(mine, null, null);
    final sortIndex = _sortJustAfter(server.sortIndex);
    final memoJson = fork.toJson();
    final response = await _send(
      'PUT',
      '/api/memos/${fork.id}',
      body: {'memo': memoJson, 'sortIndex': sortIndex, 'baseUpdatedAt': null},
    );
    if (response.status != 200) return false;
    _rememberResponse(response.body, fallback: memoJson, sortIndex: sortIndex);
    _forkOf[server.id] = fork.id;
    _moveEditPin(server.id, fork.id);
    hooks.rewrite?.call(WebMemoRewrite(fromId: server.id, memo: fork));
    return true;
  }

  Future<_Status> _delete(_Row row) async {
    final response = await _send(
      'DELETE',
      '/api/memos/${row.id}',
      query: {'baseUpdatedAt': row.updatedAt},
    );
    if (_isAuth(response.status)) return _Status.auth;
    if (response.status == 200) {
      _rows.remove(row.id);
      return _Status.ok;
    }
    if (response.status == 409) {
      _rememberConflict(response.body, null);
      return _Status.conflict;
    }
    return _Status.failed;
  }

  void _noteEditSaved(String id) {
    if (!_editing(id)) return;
    final row = _rows[id];
    if (row == null) return;
    _editBase[id] = row.updatedAt;
  }

  bool _editing(String id) {
    if (_editBase.containsKey(id)) return true;
    for (final current in _editOpened.values) {
      if (current == id) return true;
    }
    return false;
  }

  void _moveEditPin(String fromId, String toId) {
    if (!_editBase.containsKey(fromId)) return;
    _editBase.remove(fromId);
    final row = _rows[toId];
    if (row != null) _editBase[toId] = row.updatedAt;
    for (final opened in _editOpened.keys.toList()) {
      if (_editOpened[opened] == fromId) _editOpened[opened] = toId;
    }
  }

  List<_Row> _parseList(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map) {
      throw const FormatException('Could not read existing memos');
    }
    final rawList = decoded['memos'];
    if (rawList is! List) {
      throw const FormatException('Could not read existing memos');
    }
    final rows = <_Row>[];
    for (final entry in rawList) {
      if (entry is! Map) {
        throw const FormatException('Could not read existing memos');
      }
      final row = _rowFrom(entry['memo'], entry['sortIndex']);
      if (row == null) {
        throw const FormatException('Could not read existing memos');
      }
      rows.add(row);
    }
    return rows;
  }

  void _rememberResponse(
    String body, {
    required Map<String, dynamic> fallback,
    required double sortIndex,
  }) {
    final decoded = _tryDecode(body);
    if (decoded is Map && decoded['memo'] is Map) {
      final row = _rowFrom(decoded['memo'], decoded['sortIndex'] ?? sortIndex);
      if (row != null) {
        _rows[row.id] = row;
        return;
      }
    }
    final row = _rowFrom(fallback, sortIndex);
    if (row != null) _rows[row.id] = row;
  }

  _Row? _rememberConflict(String body, _Put? put) {
    final decoded = _tryDecode(body);
    if (decoded is Map) {
      final row = _rowFrom(decoded['memo'], decoded['sortIndex']);
      if (row != null) {
        _rows[row.id] = row;
        return row;
      }
    }
    return put?.row;
  }

  Map<String, dynamic> _merge(_Put put) {
    final overlay = put.memo.toJson();
    final raw = put.row?.raw;
    if (raw == null) return overlay;
    final json = <String, dynamic>{...raw, ...overlay};
    const optional = [
      'deletedAt',
      'semanticEmbedding',
      'semanticEmbeddingModel',
      'semanticEmbeddingSource',
      'images',
      'favoriteAnchorId',
      'doneAt',
    ];
    for (final key in optional) {
      if (!overlay.containsKey(key)) json.remove(key);
    }
    if (_imagesHeld(put.memo, raw) && raw.containsKey('images')) {
      json['images'] = raw['images'];
    }
    _restoreInstant(json, raw, 'createdAt');
    _restoreInstant(json, raw, 'deletedAt');
    _restoreInstant(json, raw, 'doneAt');
    if (put.keepUpdatedAt && raw['updatedAt'] is String) {
      json['updatedAt'] = raw['updatedAt'];
    }
    return json;
  }

  bool _imagesHeld(Memo memo, Map<String, dynamic> raw) {
    final parsed = Memo.fromJson(raw).imageFiles;
    return listEquals(memo.imageFiles, parsed);
  }

  void _restoreInstant(Map<String, dynamic> json, Map<String, dynamic> raw, String key) {
    if (!json.containsKey(key)) return;
    final original = raw[key];
    final current = json[key];
    if (original is! String || current is! String) return;
    final a = DateTime.tryParse(original);
    final b = DateTime.tryParse(current);
    if (a != null && a == b) json[key] = original;
  }

  bool _fieldsDiffer(Memo memo, _Row row) {
    final stored = Memo.fromJson(row.raw);
    return memo.content != row.content ||
        memo.isFavorite != stored.isFavorite ||
        memo.deletedAt != stored.deletedAt ||
        memo.doneAt != stored.doneAt ||
        memo.favoriteAnchorId != stored.favoriteAnchorId ||
        memo.semanticEmbeddingModel != stored.semanticEmbeddingModel ||
        memo.semanticEmbeddingSource != stored.semanticEmbeddingSource ||
        !_sameDoubles(memo.semanticEmbedding, stored.semanticEmbedding) ||
        !listEquals(memo.imageFiles, stored.imageFiles);
  }

  bool _sameDoubles(List<double>? a, List<double>? b) {
    if (identical(a, b)) return true;
    if (a == null || b == null) return a == null && b == null;
    return listEquals(a, b);
  }

  Memo _forkMemo(Memo mine, String? id, _Row? existing) {
    final content = _conflictContent(mine.content);
    if (existing != null && id != null) {
      return Memo.fromJson(existing.raw).copyWith(
        content: content,
        updatedAt: DateTime.now(),
        imageFiles: mine.imageFiles,
        isFavorite: mine.isFavorite,
      );
    }
    return Memo.create(
      content: content,
      imageFiles: mine.imageFiles,
    ).copyWith(isFavorite: mine.isFavorite);
  }

  String _conflictContent(String content) {
    if (content == conflictMarker || content.startsWith('$conflictMarker\n')) {
      return content;
    }
    return '$conflictMarker\n$content';
  }

  double _sortJustAfter(double anchor) {
    double? next;
    for (final row in _rows.values) {
      if (row.sortIndex > anchor && (next == null || row.sortIndex < next)) {
        next = row.sortIndex;
      }
    }
    if (next == null) return anchor + 1;
    return (anchor + next) / 2;
  }

  Map<String, double> _assignSort(List<Memo> list) {
    final stable = _stablePositions(list);
    final assigned = List<double?>.filled(list.length, null);
    for (final index in stable) {
      assigned[index] = _rows[list[index].id]!.sortIndex;
    }
    var cursor = -1;
    while (cursor < list.length) {
      var end = cursor + 1;
      while (end < list.length && assigned[end] == null) {
        end++;
      }
      _fillSort(assigned, cursor, end);
      cursor = end;
    }
    return {
      for (var i = 0; i < list.length; i++) list[i].id: assigned[i]!,
    };
  }

  List<int> _stablePositions(List<Memo> list) {
    final indexes = <int>[];
    final values = <double>[];
    for (var i = 0; i < list.length; i++) {
      final row = _rows[list[i].id];
      if (row == null) continue;
      indexes.add(i);
      values.add(row.sortIndex);
    }
    return [for (final pick in _longestIncreasing(values)) indexes[pick]];
  }

  /// 기존 sortIndex 가 오름차순으로 이어지는 가장 긴 줄은 그대로 둔다.
  List<int> _longestIncreasing(List<double> values) {
    final tails = <int>[];
    final previous = List<int>.filled(values.length, -1);
    for (var i = 0; i < values.length; i++) {
      var lo = 0;
      var hi = tails.length;
      while (lo < hi) {
        final mid = (lo + hi) >> 1;
        if (values[tails[mid]] < values[i]) {
          lo = mid + 1;
        } else {
          hi = mid;
        }
      }
      if (lo > 0) previous[i] = tails[lo - 1];
      if (lo == tails.length) {
        tails.add(i);
      } else {
        tails[lo] = i;
      }
    }
    final chain = <int>[];
    for (var i = tails.isEmpty ? -1 : tails.last; i >= 0; i = previous[i]) {
      chain.add(i);
    }
    return chain.reversed.toList();
  }

  void _fillSort(List<double?> assigned, int start, int end) {
    final count = end - start - 1;
    if (count <= 0) return;
    final lo = start >= 0 ? assigned[start] : null;
    final hi = end < assigned.length ? assigned[end] : null;
    for (var k = 1; k <= count; k++) {
      final at = start + k;
      if (lo != null && hi != null && hi > lo) {
        assigned[at] = lo + (hi - lo) * k / (count + 1);
      } else if (lo != null) {
        assigned[at] = lo + k;
      } else if (hi != null) {
        assigned[at] = hi - (count - k + 1);
      } else {
        assigned[at] = k.toDouble();
      }
    }
  }

  List<Memo> _sortedMemos() {
    final rows = _rows.values.toList()
      ..sort((a, b) {
        final bySort = a.sortIndex.compareTo(b.sortIndex);
        if (bySort != 0) return bySort;
        return a.id.compareTo(b.id);
      });
    return [for (final row in rows) Memo.fromJson(row.raw)];
  }

  Future<_Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
  }) async {
    final uri = _root.replace(path: path, queryParameters: query);
    final headers = {'Accept': 'application/json'};
    final http.Response response;
    if (method == 'GET') {
      response = await _client.get(uri, headers: headers);
    } else if (method == 'PUT') {
      headers['Content-Type'] = 'application/json; charset=utf-8';
      response = await _client.put(
        uri,
        headers: headers,
        body: jsonEncode(body),
      );
    } else if (method == 'DELETE') {
      response = await _client.delete(uri, headers: headers);
    } else {
      throw StateError(method);
    }
    return _Response(response.statusCode, utf8.decode(response.bodyBytes));
  }

  bool _isAuth(int status) => status == 401 || status == 403;

  Object? _tryDecode(String body) {
    if (body.isEmpty) return null;
    try {
      return jsonDecode(body);
    } catch (_) {
      return null;
    }
  }
}

class _Row {
  const _Row({
    required this.id,
    required this.updatedAt,
    required this.content,
    required this.sortIndex,
    required this.raw,
  });

  final String id;
  final String updatedAt;
  final String content;
  final double sortIndex;
  final Map<String, dynamic> raw;

  bool get inTrash {
    final value = raw['deletedAt'];
    return value is String && value.isNotEmpty;
  }
}

class _Put {
  const _Put({
    required this.memo,
    required this.row,
    required this.sortIndex,
    required this.keepUpdatedAt,
  });

  final Memo memo;
  final _Row? row;
  final double sortIndex;
  final bool keepUpdatedAt;
}

enum _Status { ok, auth, conflict, failed }

class _Outcome {
  const _Outcome(this.status, {this.forkSaved = false});

  final _Status status;
  final bool forkSaved;
}

class _Response {
  const _Response(this.status, this.body);

  final int status;
  final String body;
}

class _AuthSignal implements Exception {
  const _AuthSignal();
}

_Row? _rowFrom(Object? memoRaw, Object? sortRaw) {
  if (memoRaw is! Map || sortRaw is! num || !sortRaw.isFinite) return null;
  final memo = memoRaw.map((key, value) => MapEntry(key.toString(), value));
  final id = memo['id'];
  final updatedAt = memo['updatedAt'];
  final content = memo['content'];
  if (id is! String || id.isEmpty) return null;
  if (updatedAt is! String || content is! String) return null;
  return _Row(
    id: id,
    updatedAt: updatedAt,
    content: content,
    sortIndex: sortRaw.toDouble(),
    raw: memo,
  );
}
