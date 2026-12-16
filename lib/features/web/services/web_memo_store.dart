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

/// 화면 안내 한 건. 실패할 때마다 번호가 늘어 같은 실패도 다시 알린다.
enum WebNoticeKind { saveFailed, authExpired, readBlocked, conflict }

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
    this.notice,
  });

  final void Function(bool value)? readFailed;
  final void Function(bool value)? authExpired;
  final void Function(bool value)? saveFailed;
  final void Function(bool value)? holdLocal;
  final VoidCallback? loaded;
  final VoidCallback? conflict;
  final VoidCallback? listChanged;
  final void Function(WebMemoRewrite rewrite)? rewrite;
  final void Function(WebNoticeKind kind)? notice;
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

  /// 편집 한 건. 끝낼 때는 이 표만 푼다. 같은 메모의 다른 편집 기준은 남긴다.
  /// 연 글은 행이 있을 때만 기억한다. 행이 없으면 새 메모라 글은 null 이다.
  final Map<int, _Pin> _pins = {};
  int _nextPin = 0;

  /// 아직 서버에 안 간 변경. 메모 id 마다 최대 1개. 오래된 것부터 보낸다.
  /// 기준 `updatedAt` 과 기준 글은 이 변경을 처음 만들 때 값이다.
  /// 다시 읽기·편집 닫힘으로는 바꾸지 않는다. 200 으로 서버 글이 내가 보낸 글과 같을 때만 옮긴다.
  final Map<String, _Pending> _pending = {};

  /// 영구 삭제. id 마다 처음 기록만 유지한다.
  /// 지울 때 보인 메모와, 휴지통 표시가 아직 서버에 안 갔는지를 기억한다.
  final Map<String, _Removal> _pendingRemovals = {};

  /// saveMemos 가 본 순서. 보낼 목록을 만들 때만 쓰고, 성공하면 비운다.
  List<String>? _pendingOrder;
  int _nextSeq = 0;

  /// 읽기를 시작한 뒤 이 값이 늘면, 그 읽기 응답으로 기억한 행을 바꾸지 않는다.
  int _writeEpoch = 0;
  bool _everLoaded = false;
  bool _readLatched = false;
  Future<void> _queue = Future<void>.value();

  /// 마지막으로 기억한 서버 목록. 실패한 로컬 변경은 섞지 않는다.
  List<Memo> get cachedMemos => _sortedMemos();

  /// 화면이 그리는 목록. 서버 행 위에 아직 못 보낸 변경을 얹는다.
  List<Memo> get visible => _view();

  /// 화면이 읽기를 시작한 시각. 그 뒤 [noteWrite] 가 있으면 그 응답으로 목록을 갈지 않는다.
  int get writeGeneration => _writeEpoch;

  Uri get _root => _origin ?? Uri.base;

  Future<List<Memo>> loadMemos({bool throwOnError = false}) {
    final seen = _writeEpoch;
    return _enqueue(() => _load(throwOnError: throwOnError, seenWrite: seen));
  }

  Future<bool> saveMemos(List<Memo> memos) {
    noteWrite();
    _stageIncoming(memos);
    return _enqueue(_flushPending);
  }

  /// 최신 목록에 [changed] 만 얹어 저장한다. [removed] 는 목록에서 뺀다.
  /// [order] 가 있으면 그 id 순서를 쓰고, 내용은 이번 변경·실패분·최신 행만 쓴다.
  /// [flagsOnly] 면 글·사진·기준 시각은 최신 행(또는 아직 안 간 글)을 두고 표시만 얹는다.
  Future<bool> saveChanges({
    required List<Memo> changed,
    List<String> removed = const [],
    List<String>? order,
    bool flagsOnly = false,
  }) {
    noteWrite();
    if (order != null) _pendingOrder = List<String>.of(order);
    _stageChanges(
      changed: changed,
      removed: removed,
      flagsOnly: flagsOnly,
    );
    return _enqueue(_flushPending);
  }

  /// 이 화면이 메모를 고쳤다. 이미 떠나 있는 읽기는 행을 덮지 않는다.
  void noteWrite() {
    _writeEpoch++;
  }

  /// 편집 화면을 열 때 부른다. 돌려준 표만 [endEdit] 로 푼다.
  /// 연 글이 아직 안 간 변경과 같으면 그 기준을 쓴다. 서버에 없던 로컬 `updatedAt` 은 기준으로 쓰지 않는다.
  /// 최신 행과 내용이 같으면 그 행의 `updatedAt`, 행이 없으면 빈 기준(첫 저장 성공 때 응답으로 채운다).
  int beginEdit(Memo opened) {
    final token = ++_nextPin;
    final id = opened.id;
    final pending = _pending[id];
    final row = _rows[id];
    final String? base;
    if (pending != null &&
        pending.memo.content == opened.content &&
        listEquals(pending.memo.imageFiles, opened.imageFiles)) {
      base = pending.baseUpdatedAt;
    } else if (row == null) {
      base = null;
    } else if (opened.content == row.content &&
        listEquals(opened.imageFiles, Memo.fromJson(row.raw).imageFiles)) {
      base = row.updatedAt;
    } else {
      base = opened.updatedAt.toUtc().toIso8601String();
    }
    _pins[token] = _Pin(
      openedId: id,
      currentId: id,
      base: base,
      openedContent: row == null ? null : opened.content,
      openedImages: row == null ? null : List<String>.of(opened.imageFiles),
    );
    return token;
  }

  /// 이 [token] 의 편집만 푼다. 같은 메모를 연 다른 편집의 기준은 남긴다.
  void endEdit(int token) {
    _pins.remove(token);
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
        _notice(WebNoticeKind.authExpired);
        throw const _AuthSignal();
      }
      if (response.status != 200) {
        throw FormatException('Could not read existing memos (${response.status})');
      }
      // 첫 읽기 전에는 되돌릴 행이 없다. 그 사이 쓰기가 있어도 답을 받아들인다.
      // 한 번 읽은 뒤에는, 읽기를 보낸 뒤 고친 화면의 늦은 응답으로 행을 되돌리지 않는다.
      if (_everLoaded && seenWrite != _writeEpoch) return _view();
      final parsed = _parseList(response.body);
      _rows
        ..clear()
        ..addEntries(parsed.map((row) => MapEntry(row.id, row)));
      // 편집 중 기준과 연 글은 다시 읽기로 바꾸지 않는다.
      _everLoaded = true;
      // 첫 읽기가 한 번 실패해도, 다음 읽기에 성공하면 저장을 다시 보낸다.
      _readLatched = false;
      hooks.loaded?.call();
      hooks.authExpired?.call(false);
      hooks.readFailed?.call(false);
      if (_pending.isNotEmpty ||
          _pendingRemovals.isNotEmpty ||
          _pendingOrder != null) {
        await _flushPending();
      }
      return _view();
    } on _AuthSignal {
      if (throwOnError) {
        throw const FormatException('Could not read existing memos');
      }
      return _everLoaded ? _view() : const [];
    } catch (e) {
      debugPrint('[WebMemoStore.load] failed');
      if (!_everLoaded) {
        _latchReadFailure();
        _notice(WebNoticeKind.readBlocked);
      }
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

  void _stageChanges({
    required List<Memo> changed,
    required List<String> removed,
    required bool flagsOnly,
  }) {
    final before = _pending.length + _pendingRemovals.length;
    for (final id in removed) {
      _rememberRemoval(id);
    }
    for (final memo in changed) {
      if (_pendingRemovals.containsKey(memo.id)) continue;
      _stageMemo(memo, flagsOnly: flagsOnly);
    }
    if (_pending.length + _pendingRemovals.length != before || changed.isNotEmpty) {
      hooks.listChanged?.call();
    }
  }

  /// 부를 때의 보이는 목록과 비교해 바뀐 것만 적는다.
  /// 화면이 준 메모 전체를 보내기에 넘기지 않는다.
  void _stageIncoming(List<Memo> memos) {
    final visible = _view();
    final incomingIds = memos.map((memo) => memo.id).toSet();
    var dirty = false;
    for (final memo in visible) {
      if (incomingIds.contains(memo.id) || memo.deletedAt == null) continue;
      _rememberRemoval(memo.id);
      dirty = true;
    }
    final visibleById = {for (final memo in visible) memo.id: memo};
    for (final memo in memos) {
      if (_pendingRemovals.containsKey(memo.id)) continue;
      final basis = visibleById[memo.id];
      if (basis == null || _textDiffersMemo(memo, basis)) {
        _stageMemo(memo, flagsOnly: false);
        dirty = true;
      } else if (_flagsDiffer(memo, basis)) {
        _stageMemo(memo, flagsOnly: true);
        dirty = true;
      }
    }
    final visibleKept = [
      for (final memo in visible)
        if (incomingIds.contains(memo.id)) memo.id,
    ];
    final incomingOrder = [for (final memo in memos) memo.id];
    if (!listEquals(visibleKept, incomingOrder)) {
      _pendingOrder = incomingOrder;
      dirty = true;
    }
    if (dirty) hooks.listChanged?.call();
  }

  void _stageMemo(Memo incoming, {required bool flagsOnly}) {
    if (!flagsOnly) {
      final pin = _newestPin(incoming.id);
      // 사본으로 옮기는 것은, 충돌 전에 연 편집이 옛 id 로 늦게 낸 글뿐이다.
      if (pin != null &&
          pin.openedId == incoming.id &&
          pin.currentId != incoming.id) {
        _stageMemo(
          _retarget(
            incoming,
            pin.currentId,
            content: _conflictContent(incoming.content),
          ),
          flagsOnly: false,
        );
        return;
      }
    }
    final id = incoming.id;
    final row = _rows[id];
    final existing = _pending[id];
    if (flagsOnly) {
      final basis = existing?.memo ?? (row == null ? null : Memo.fromJson(row.raw));
      if (basis == null) {
        _stageMemo(incoming, flagsOnly: false);
        return;
      }
      final merged = _withFlags(basis, incoming);
      if (existing != null) {
        if (!_samePayload(existing.memo, merged)) {
          existing.memo = merged;
          existing.revision++;
        }
        _dropIfSettled(id);
        return;
      }
      _pending[id] = _newPending(
        merged,
        row: row,
        text: false,
        baseUpdatedAt: row?.updatedAt,
      );
      _dropIfSettled(id);
      return;
    }
    if (existing != null) {
      final merged = _withFlags(incoming, existing.memo);
      if (!_samePayload(existing.memo, merged)) {
        existing.memo = merged;
        if (row == null || _textDiffers(incoming, row)) existing.text = true;
        existing.revision++;
      }
      _dropIfSettled(id);
      return;
    }
    // 편집을 연 뒤 안 고치고 저장하면 옛 글을 사본으로 만들지 않는다.
    if (_unchangedOpen(incoming)) return;
    final pin = _newestPin(id);
    _pending[id] = _newPending(
      incoming,
      row: row,
      text: row == null || _textDiffers(incoming, row),
      baseUpdatedAt: pin != null ? pin.base : row?.updatedAt,
    );
    _dropIfSettled(id);
  }

  _Pending _newPending(
    Memo memo, {
    required _Row? row,
    required bool text,
    String? baseUpdatedAt,
  }) {
    return _Pending(
      memo: memo,
      baseUpdatedAt: baseUpdatedAt,
      text: text,
      revision: 1,
      seq: ++_nextSeq,
      baseline: _baseline(row),
    );
  }

  void _dropIfSettled(String id) {
    final pending = _pending[id];
    // 보내는 중이면 기준과 같아져도 지우지 않는다. 200·실패 뒤에 다시 본다.
    if (pending == null || pending.inflight) return;
    if (_sameAsRow(pending.memo) ||
        _sameAsBaseline(pending.baseline, pending.memo)) {
      _pending.remove(id);
    }
  }

  _Baseline _baseline(_Row? row) {
    if (row == null) {
      return const _Baseline(
        content: '',
        images: <String>[],
        favorite: false,
        deletedAt: null,
        doneAt: null,
        anchor: null,
      );
    }
    final memo = Memo.fromJson(row.raw);
    return _Baseline(
      content: memo.content,
      images: memo.imageFiles,
      favorite: memo.isFavorite,
      deletedAt: memo.deletedAt,
      doneAt: memo.doneAt,
      anchor: memo.favoriteAnchorId,
    );
  }

  bool _sameAsRow(Memo memo) {
    final row = _rows[memo.id];
    if (row == null) return false;
    return _samePayload(memo, Memo.fromJson(row.raw));
  }

  bool _sameAsBaseline(_Baseline baseline, Memo memo) {
    return memo.content == baseline.content &&
        listEquals(memo.imageFiles, baseline.images) &&
        memo.isFavorite == baseline.favorite &&
        memo.deletedAt == baseline.deletedAt &&
        memo.doneAt == baseline.doneAt &&
        memo.favoriteAnchorId == baseline.anchor;
  }

  /// 같은 id 는 처음 본 메모만 남긴다. 안 간 글 변경은 지우고 영구 삭제로 넘긴다.
  void _rememberRemoval(String id) {
    final pending = _pending.remove(id);
    if (_pendingRemovals.containsKey(id)) return;
    final row = _rows[id];
    final seen = pending?.memo ?? (row == null ? null : Memo.fromJson(row.raw));
    if (seen == null) return;
    _pendingRemovals[id] = _Removal(
      memo: seen,
      base: pending?.baseUpdatedAt,
      trashUnsent: seen.deletedAt != null && (row == null || !row.inTrash),
    );
  }

  /// 안 간 변경이 없고, 들어온 글·사진이 편집을 연 글과 같으면 적지 않는다.
  bool _unchangedOpen(Memo incoming) {
    final pin = _newestPin(incoming.id);
    if (pin == null || pin.currentId != incoming.id || pin.openedContent == null) {
      return false;
    }
    return incoming.content == pin.openedContent &&
        listEquals(incoming.imageFiles, pin.openedImages ?? const <String>[]);
  }

  void _notice(WebNoticeKind kind) {
    hooks.notice?.call(kind);
  }

  /// 보내는 순간의 행과 안 간 변경으로 목록을 만든다.
  Future<bool> _flushPending() async {
    final removals = List<String>.of(_pendingRemovals.keys);
    final orderAtStart = _pendingOrder == null
        ? null
        : List<String>.of(_pendingOrder!);
    final ok = await _save(_view());
    if (!ok) return false;
    for (final id in removals) {
      _pendingRemovals.remove(id);
    }
    if (orderAtStart != null && listEquals(orderAtStart, _pendingOrder)) {
      _pendingOrder = null;
    }
    return true;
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
    if (_pending.isEmpty && _pendingRemovals.isEmpty && _pendingOrder == null) {
      return _sortedMemos();
    }
    return _overlay(
      pending: {for (final entry in _pending.entries) entry.key: entry.value.memo},
      removed: _pendingRemovals.keys.toSet(),
      order: _pendingOrder,
    );
  }

  Future<bool> _save(List<Memo> incoming) async {
    if (_readLatched || !_everLoaded) {
      hooks.holdLocal?.call(true);
      _notice(WebNoticeKind.readBlocked);
      return false;
    }

    final incomingIds = incoming.map((m) => m.id).toSet();
    final sortOf = _assignSort(incoming);
    final puts = <_Put>[];
    var listChanged = false;
    var conflicts = 0;

    for (final memo in incoming) {
      final row = _rows[memo.id];
      final nextSort = sortOf[memo.id] ?? 1;
      final pending = _pending[memo.id];
      final flagsOnly = pending != null && !pending.text;
      final sending = flagsOnly ? pending.memo : memo;
      if (row == null) {
        puts.add(
          _Put(
            memo: sending,
            row: null,
            sortIndex: nextSort,
            keepUpdatedAt: false,
            baseUpdatedAt: pending?.baseUpdatedAt,
            usePendingBase: pending != null,
            flagsOnly: flagsOnly,
            revision: pending?.revision ?? 0,
            seq: pending?.seq,
          ),
        );
        continue;
      }
      final fieldsChanged = _fieldsDiffer(sending, row);
      final sortChanged = nextSort != row.sortIndex;
      if (!fieldsChanged && !sortChanged) continue;
      final displayOnly = flagsOnly || !fieldsChanged;
      puts.add(
        _Put(
          memo: sending,
          row: row,
          sortIndex: nextSort,
          keepUpdatedAt: displayOnly,
          baseUpdatedAt: pending?.baseUpdatedAt,
          usePendingBase: pending != null,
          flagsOnly: displayOnly,
          revision: pending?.revision ?? 0,
          seq: pending?.seq,
        ),
      );
    }

    final ordered = _oldestFirst(puts);
    for (final put in ordered) {
      _pending[put.memo.id]?.inflight = true;
    }
    var soft = false;
    var stopped = false;
    final started = <String>{};
    try {
      for (final put in ordered) {
        if (stopped) break;
        started.add(put.memo.id);
        final outcome = await _put(put);
        if (outcome.status == _Status.auth) {
          hooks.authExpired?.call(true);
          hooks.holdLocal?.call(true);
          _notice(WebNoticeKind.authExpired);
          stopped = true;
          break;
        }
        if (outcome.status == _Status.failed) {
          hooks.saveFailed?.call(true);
          hooks.holdLocal?.call(true);
          _notice(WebNoticeKind.saveFailed);
          stopped = true;
          break;
        }
        if (outcome.status == _Status.rejected) {
          soft = true;
          continue;
        }
        if (outcome.status == _Status.conflict) {
          if (outcome.discarded) {
            soft = true;
            listChanged = true;
            continue;
          }
          if (!outcome.forkSaved) {
            soft = true;
            continue;
          }
          conflicts += 1;
          listChanged = true;
        }
      }
      if (!stopped) {
        for (final row in _rows.values) {
          if (incomingIds.contains(row.id)) continue;
          if (_pendingRemovals.containsKey(row.id)) continue;
          listChanged = true;
        }
        final removalIds = List<String>.of(_pendingRemovals.keys);
        for (final id in removalIds) {
          if (stopped) break;
          final outcome = await _applyRemoval(id);
          if (outcome == _RemovalOutcome.auth) {
            hooks.authExpired?.call(true);
            hooks.holdLocal?.call(true);
            _notice(WebNoticeKind.authExpired);
            stopped = true;
            break;
          }
          if (outcome == _RemovalOutcome.failed) {
            hooks.saveFailed?.call(true);
            hooks.holdLocal?.call(true);
            _notice(WebNoticeKind.saveFailed);
            stopped = true;
            break;
          }
          if (outcome == _RemovalOutcome.done ||
              outcome == _RemovalOutcome.abandoned ||
              outcome == _RemovalOutcome.leave) {
            listChanged = true;
          }
        }
      }
    } catch (e) {
      debugPrint('[WebMemoStore.save] failed');
      for (final put in ordered) {
        _failInflight(put);
      }
      hooks.saveFailed?.call(true);
      hooks.holdLocal?.call(true);
      _notice(WebNoticeKind.saveFailed);
      return false;
    }
    if (stopped) {
      for (final put in ordered) {
        if (started.contains(put.memo.id)) continue;
        _failInflight(put);
      }
      return false;
    }
    if (soft) {
      hooks.saveFailed?.call(true);
      hooks.holdLocal?.call(true);
      _notice(WebNoticeKind.saveFailed);
      if (conflicts > 0) {
        hooks.conflict?.call();
        _notice(WebNoticeKind.conflict);
      }
      if (listChanged) hooks.listChanged?.call();
      return false;
    }

    hooks.saveFailed?.call(false);
    hooks.authExpired?.call(false);
    hooks.holdLocal?.call(false);
    if (conflicts > 0) {
      hooks.conflict?.call();
      _notice(WebNoticeKind.conflict);
    }
    if (listChanged) hooks.listChanged?.call();
    return true;
  }

  List<_Put> _oldestFirst(List<_Put> puts) {
    final indexed = [for (var i = 0; i < puts.length; i++) i];
    indexed.sort((a, b) {
      final as = puts[a].seq;
      final bs = puts[b].seq;
      if (as == null && bs == null) return a.compareTo(b);
      if (as == null) return 1;
      if (bs == null) return -1;
      final bySeq = as.compareTo(bs);
      return bySeq != 0 ? bySeq : a.compareTo(b);
    });
    return [for (final index in indexed) puts[index]];
  }

  Future<_Outcome> _put(_Put put) async {
    final outcome = await _sendPut(put);
    if (outcome.status != _Status.ok && outcome.status != _Status.conflict) {
      _failInflight(put);
    }
    return outcome;
  }

  Future<_Outcome> _sendPut(_Put put) async {
    final memoJson = _merge(put);
    final response = await _send(
      'PUT',
      '/api/memos/${put.memo.id}',
      body: {
        'memo': memoJson,
        'sortIndex': put.sortIndex,
        'baseUpdatedAt': put.usePendingBase
            ? put.baseUpdatedAt
            : put.row?.updatedAt,
      },
    );
    if (_isAuth(response.status)) return const _Outcome(_Status.auth);
    if (response.status == 200) {
      _rememberResponse(response.body, fallback: memoJson, sortIndex: put.sortIndex);
      final sentBase = put.usePendingBase ? put.baseUpdatedAt : put.row?.updatedAt;
      _settlePut(put, sentBase);
      return const _Outcome(_Status.ok);
    }
    if (response.status == 409) {
      final server = _rememberConflict(response.body);
      if (server == null) {
        _rows.remove(put.memo.id);
        if (put.flagsOnly) {
          _clearPendingIfCurrent(put);
          return const _Outcome(
            _Status.conflict,
            forkSaved: true,
            discarded: true,
          );
        }
        final forkId = await _saveFork(put.memo, null);
        if (forkId != null) {
          _relocateAfterFork(put, forkId);
        } else {
          _pending[put.memo.id]?.inflight = false;
        }
        return _Outcome(_Status.conflict, forkSaved: forkId != null);
      }
      if (put.flagsOnly) return _retryFlags(put, server);
      final forkId = await _saveFork(put.memo, server);
      if (forkId != null) {
        _relocateAfterFork(put, forkId);
      } else {
        _pending[put.memo.id]?.inflight = false;
      }
      return _Outcome(_Status.conflict, forkSaved: forkId != null);
    }
    if (response.status == 400 || response.status == 413) {
      return const _Outcome(_Status.rejected);
    }
    return const _Outcome(_Status.failed);
  }

  /// 표시만 바꾼 PUT 이 409 면 사본을 만들지 않고, 서버 글에 표시만 얹어 한 번 더 보낸다.
  Future<_Outcome> _retryFlags(_Put put, _Row? server) async {
    if (server == null) return const _Outcome(_Status.failed);
    final overlaid = _withFlags(Memo.fromJson(server.raw), put.memo);
    final memoJson = _merge(
      _Put(
        memo: overlaid,
        row: server,
        sortIndex: put.sortIndex,
        keepUpdatedAt: true,
        baseUpdatedAt: server.updatedAt,
        usePendingBase: true,
        flagsOnly: false,
        revision: put.revision,
      ),
    );
    final response = await _send(
      'PUT',
      '/api/memos/${overlaid.id}',
      body: {
        'memo': memoJson,
        'sortIndex': put.sortIndex,
        'baseUpdatedAt': server.updatedAt,
      },
    );
    if (_isAuth(response.status)) return const _Outcome(_Status.auth);
    if (response.status == 200) {
      _rememberResponse(response.body, fallback: memoJson, sortIndex: put.sortIndex);
      _settlePut(put, server.updatedAt);
      return const _Outcome(_Status.ok);
    }
    if (_isAuth(response.status)) return const _Outcome(_Status.auth);
    if (response.status == 409) _rememberConflict(response.body);
    if (response.status == 400 || response.status == 413 || response.status == 409) {
      return const _Outcome(_Status.rejected);
    }
    return const _Outcome(_Status.failed);
  }

  void _settlePut(_Put put, String? sentBase) {
    final id = put.memo.id;
    final pending = _pending[id];
    if (pending != null) pending.inflight = false;
    final row = _rows[id];
    // 서버 글이 이번에 보낸 글이고, 보낸 기준이 편집 기준과 같을 때만 옮긴다.
    // 순서만 바꾼 200 이 옛 글을 연 편집의 기준을 새 시각으로 밀지 않는다.
    final echoed = row != null && !_textDiffers(put.memo, row);
    if (echoed) _noteEditSaved(id, sentBase);
    if (pending == null || row == null) return;
    final current = pending.revision == put.revision;
    if (current && (echoed || put.flagsOnly)) {
      _pending.remove(id);
      return;
    }
    if (!echoed || pending.baseUpdatedAt != sentBase) return;
    pending.baseUpdatedAt = row.updatedAt;
    pending.baseline = _baseline(row);
    if (_sameAsRow(pending.memo) ||
        _sameAsBaseline(pending.baseline, pending.memo)) {
      _pending.remove(id);
    }
  }

  void _failInflight(_Put put) {
    final pending = _pending[put.memo.id];
    if (pending == null) return;
    pending.inflight = false;
    if (_sameAsBaseline(pending.baseline, pending.memo)) {
      _pending.remove(put.memo.id);
    }
  }

  void _clearPendingIfCurrent(_Put put) {
    final pending = _pending[put.memo.id];
    if (pending == null) return;
    pending.inflight = false;
    if (pending.revision == put.revision || !pending.text) {
      _pending.remove(put.memo.id);
    }
  }

  /// 충돌 저장이 오가는 동안 더 고친 글을 이번 사본 id 의 안 간 변경으로 옮긴다.
  void _relocateAfterFork(_Put put, String forkId) {
    final pending = _pending[put.memo.id];
    if (pending == null) return;
    pending.inflight = false;
    if (pending.revision == put.revision) {
      _pending.remove(put.memo.id);
      return;
    }
    _pending.remove(put.memo.id);
    final row = _rows[forkId];
    _pending[forkId] = _Pending(
      memo: _retarget(
        pending.memo,
        forkId,
        content: _conflictContent(pending.memo.content),
      ),
      baseUpdatedAt: row?.updatedAt,
      text: true,
      revision: pending.revision,
      seq: pending.seq,
      baseline: _baseline(row),
    );
  }

  Memo _retarget(Memo memo, String id, {String? content}) {
    return Memo(
      id: id,
      content: content ?? memo.content,
      isFavorite: memo.isFavorite,
      createdAt: memo.createdAt,
      updatedAt: memo.updatedAt,
      deletedAt: memo.deletedAt,
      semanticEmbedding: memo.semanticEmbedding,
      semanticEmbeddingModel: memo.semanticEmbeddingModel,
      semanticEmbeddingSource: memo.semanticEmbeddingSource,
      imageFiles: memo.imageFiles,
      favoriteAnchorId: memo.favoriteAnchorId,
      doneAt: memo.doneAt,
    );
  }

  /// 409 마다 새 사본을 저장한다. 실패하면 null.
  Future<String?> _saveFork(Memo mine, _Row? server) async {
    final anchor = server?.id ?? mine.id;
    final fork = _forkMemo(mine, null, null);
    final sortIndex = server == null
        ? _sortAtEnd()
        : _sortJustAfter(server.sortIndex);
    final memoJson = fork.toJson();
    final response = await _send(
      'PUT',
      '/api/memos/${fork.id}',
      body: {'memo': memoJson, 'sortIndex': sortIndex, 'baseUpdatedAt': null},
    );
    if (response.status != 200) return null;
    _rememberResponse(response.body, fallback: memoJson, sortIndex: sortIndex);
    _moveEditPin(anchor, fork.id);
    hooks.rewrite?.call(WebMemoRewrite(fromId: mine.id, memo: fork));
    return fork.id;
  }

  double _sortAtEnd() {
    var maxIndex = 0.0;
    var any = false;
    for (final row in _rows.values) {
      any = true;
      if (row.sortIndex > maxIndex) maxIndex = row.sortIndex;
    }
    if (!any) return 1;
    return maxIndex + 1;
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
      final server = _rememberConflict(response.body);
      if (server == null) {
        _rows.remove(row.id);
        return _Status.ok;
      }
      return _Status.conflict;
    }
    return _Status.failed;
  }

  /// 영구 삭제 한 건.
  /// 글이 같고 행이 휴지통이면 DELETE.
  /// 글이 같고 휴지통 표시가 안 갔으면 그 표시를 얹은 뒤 DELETE.
  /// 글이 다르거나 409 에 메모가 있으면 그 메모를 둔다.
  /// 행이 없거나 메모 없는 409 면 된 것으로 본다.
  /// deletedAt 이 없는 메모는 지우지 않는다.
  Future<_RemovalOutcome> _applyRemoval(String id) async {
    final removal = _pendingRemovals[id];
    if (removal == null) return _RemovalOutcome.done;
    if (removal.memo.deletedAt == null) return _RemovalOutcome.leave;
    final row = _rows[id];
    if (row == null) {
      _pendingRemovals.remove(id);
      return _RemovalOutcome.done;
    }
    if (!_removalMatches(removal, row)) {
      _pendingRemovals.remove(id);
      return _RemovalOutcome.abandoned;
    }
    if (row.inTrash) return _finishDelete(row);
    if (!removal.trashUnsent) {
      _pendingRemovals.remove(id);
      return _RemovalOutcome.abandoned;
    }
    final flagged = await _putTrashFlag(removal, row);
    switch (flagged) {
      case _FlagPut.gone:
        _pendingRemovals.remove(id);
        return _RemovalOutcome.done;
      case _FlagPut.abandon:
        _pendingRemovals.remove(id);
        return _RemovalOutcome.abandoned;
      case _FlagPut.auth:
        return _RemovalOutcome.auth;
      case _FlagPut.failed:
        return _RemovalOutcome.failed;
      case _FlagPut.ok:
        break;
    }
    final updated = _rows[id];
    if (updated == null) {
      _pendingRemovals.remove(id);
      return _RemovalOutcome.done;
    }
    if (!updated.inTrash || !_removalMatches(removal, updated)) {
      _pendingRemovals.remove(id);
      return _RemovalOutcome.abandoned;
    }
    return _finishDelete(updated);
  }

  /// 행의 글이 지울 때 본 글이거나, 행이 안 간 내 글의 기준 그대로면 지워도 된다.
  bool _removalMatches(_Removal removal, _Row row) {
    if (!_textDiffersMemo(removal.memo, Memo.fromJson(row.raw))) return true;
    return removal.base != null && removal.base == row.updatedAt;
  }

  /// 행의 글은 그대로 두고 휴지통 표시만 얹는다. 409 면 다시 보내지 않는다.
  Future<_FlagPut> _putTrashFlag(_Removal removal, _Row row) async {
    final flagged = Memo.fromJson(row.raw).copyWith(
      deletedAt: removal.memo.deletedAt,
    );
    final put = _Put(
      memo: flagged,
      row: row,
      sortIndex: row.sortIndex,
      keepUpdatedAt: true,
      baseUpdatedAt: row.updatedAt,
      usePendingBase: true,
      flagsOnly: true,
    );
    final memoJson = _merge(put);
    final response = await _send(
      'PUT',
      '/api/memos/${row.id}',
      body: {
        'memo': memoJson,
        'sortIndex': row.sortIndex,
        'baseUpdatedAt': row.updatedAt,
      },
    );
    if (_isAuth(response.status)) return _FlagPut.auth;
    if (response.status == 200) {
      _rememberResponse(response.body, fallback: memoJson, sortIndex: row.sortIndex);
      return _FlagPut.ok;
    }
    if (response.status == 409) {
      final server = _rememberConflict(response.body);
      if (server == null) {
        _rows.remove(row.id);
        return _FlagPut.gone;
      }
      return _FlagPut.abandon;
    }
    return _FlagPut.failed;
  }

  Future<_RemovalOutcome> _finishDelete(_Row row) async {
    final status = await _delete(row);
    switch (status) {
      case _Status.ok:
        _pendingRemovals.remove(row.id);
        return _RemovalOutcome.done;
      case _Status.conflict:
        _pendingRemovals.remove(row.id);
        return _RemovalOutcome.abandoned;
      case _Status.auth:
        return _RemovalOutcome.auth;
      case _Status.failed:
      case _Status.rejected:
        return _RemovalOutcome.failed;
    }
  }

  void _noteEditSaved(String id, String? sentBase) {
    final row = _rows[id];
    if (row == null) return;
    final images = List<String>.of(Memo.fromJson(row.raw).imageFiles);
    for (final pin in _pins.values) {
      if (pin.currentId != id || pin.base != sentBase) continue;
      pin.base = row.updatedAt;
      pin.openedContent = row.content;
      pin.openedImages = images;
    }
  }

  _Pin? _newestPin(String id) {
    _Pin? found;
    var best = -1;
    for (final entry in _pins.entries) {
      final pin = entry.value;
      if (pin.currentId != id && pin.openedId != id) continue;
      if (entry.key >= best) {
        best = entry.key;
        found = pin;
      }
    }
    return found;
  }

  void _moveEditPin(String fromId, String toId) {
    final row = _rows[toId];
    final images = row == null
        ? null
        : List<String>.of(Memo.fromJson(row.raw).imageFiles);
    for (final pin in _pins.values) {
      if (pin.currentId != fromId && pin.openedId != fromId) continue;
      pin.currentId = toId;
      if (row == null) continue;
      pin.base = row.updatedAt;
      pin.openedContent = row.content;
      pin.openedImages = images;
    }
  }

  Memo _withFlags(Memo basis, Memo flags) {
    return basis.copyWith(
      isFavorite: flags.isFavorite,
      deletedAt: flags.deletedAt,
      doneAt: flags.doneAt,
      favoriteAnchorId: flags.favoriteAnchorId,
    );
  }

  bool _textDiffers(Memo memo, _Row row) {
    final stored = Memo.fromJson(row.raw);
    return memo.content != stored.content ||
        !listEquals(memo.imageFiles, stored.imageFiles);
  }

  bool _textDiffersMemo(Memo memo, Memo basis) {
    return memo.content != basis.content ||
        !listEquals(memo.imageFiles, basis.imageFiles);
  }

  bool _flagsDiffer(Memo a, Memo b) {
    return a.isFavorite != b.isFavorite ||
        a.deletedAt != b.deletedAt ||
        a.doneAt != b.doneAt ||
        a.favoriteAnchorId != b.favoriteAnchorId;
  }

  bool _samePayload(Memo a, Memo b) {
    return !_textDiffersMemo(a, b) && !_flagsDiffer(a, b);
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

  _Row? _rememberConflict(String body) {
    final decoded = _tryDecode(body);
    if (decoded is Map && decoded['memo'] is Map) {
      final row = _rowFrom(decoded['memo'], decoded['sortIndex']);
      if (row != null) {
        _rows[row.id] = row;
        return row;
      }
    }
    return null;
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
    this.baseUpdatedAt,
    this.usePendingBase = false,
    this.flagsOnly = false,
    this.revision = 0,
    this.seq,
  });

  final Memo memo;
  final _Row? row;
  final double sortIndex;
  final bool keepUpdatedAt;
  final String? baseUpdatedAt;
  final bool usePendingBase;
  final bool flagsOnly;
  final int revision;
  final int? seq;
}

class _Pin {
  _Pin({
    required this.openedId,
    required this.currentId,
    required this.base,
    required this.openedContent,
    required this.openedImages,
  });

  final String openedId;
  String currentId;
  String? base;

  /// 편집을 열 때 본 글. 행이 없으면 null. 기준을 옮길 때 새 행의 글로 바꾼다.
  String? openedContent;
  List<String>? openedImages;
}

class _Removal {
  const _Removal({required this.memo, required this.trashUnsent, this.base});

  final Memo memo;

  /// 안 간 변경이 있던 메모를 지웠으면 그 변경의 기준 updatedAt.
  final String? base;
  final bool trashUnsent;
}

enum _RemovalOutcome { done, leave, abandoned, auth, failed }

enum _FlagPut { ok, gone, abandon, auth, failed }

class _Baseline {
  const _Baseline({
    required this.content,
    required this.images,
    required this.favorite,
    required this.deletedAt,
    required this.doneAt,
    required this.anchor,
  });

  final String content;
  final List<String> images;
  final bool favorite;
  final DateTime? deletedAt;
  final DateTime? doneAt;
  final String? anchor;
}

class _Pending {
  _Pending({
    required this.memo,
    required this.baseUpdatedAt,
    required this.text,
    required this.revision,
    required this.seq,
    required this.baseline,
  });

  Memo memo;
  String? baseUpdatedAt;
  bool text;
  int revision;
  final int seq;
  _Baseline baseline;
  bool inflight = false;
}

enum _Status { ok, auth, conflict, failed, rejected }

class _Outcome {
  const _Outcome(this.status, {this.forkSaved = false, this.discarded = false});

  final _Status status;
  final bool forkSaved;
  final bool discarded;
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
