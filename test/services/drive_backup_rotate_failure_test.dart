import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:mocktail/mocktail.dart';
import 'package:simple_memo_app/services/drive_backup_service.dart';

class _MockDriveApi extends Mock implements drive.DriveApi {}

class _MockFilesResource extends Mock implements drive.FilesResource {}

// T-261206-019: 새 백업 올리기가 성공했으면 오래된 백업 정리(7개 유지)가
// 실패해도 결과는 성공이다. 정리는 다음 백업 때 다시 돈다.

const _folderId = 'memoyoFolderId';
const _folderUrl = 'https://drive.google.com/drive/folders/$_folderId';
const _filename = 'memoyo-export-2026-12-06T04-00-00.zip';
const _bytes = [1, 2, 3];

/// 폴더는 이미 있다. 올리기·정리 목록·삭제 응답은 시험마다 정한다.
({_MockDriveApi api, _MockFilesResource files}) _fakeDrive() {
  final api = _MockDriveApi();
  final files = _MockFilesResource();
  when(() => api.files).thenReturn(files);
  when(
    () => files.list(
      q: any(named: 'q', that: contains("name = 'Memoyo'")),
      spaces: any(named: 'spaces'),
      $fields: any(named: r'$fields'),
    ),
  ).thenAnswer(
    (_) async => drive.FileList(files: [drive.File()..id = _folderId]),
  );
  return (api: api, files: files);
}

void _uploadSucceeds(_MockFilesResource files) {
  when(
    () => files.create(
      any(),
      uploadMedia: any(named: 'uploadMedia'),
      $fields: any(named: r'$fields'),
    ),
  ).thenAnswer((_) async => drive.File()..id = 'uploaded-new');
}

void _uploadThrows(_MockFilesResource files, Object error) {
  when(
    () => files.create(
      any(),
      uploadMedia: any(named: 'uploadMedia'),
      $fields: any(named: r'$fields'),
    ),
  ).thenThrow(error);
}

/// 정리 단계의 백업 목록(오래된 순). 8개면 가장 오래된 f0 하나를 지운다.
void _rotateListReturns(_MockFilesResource files, int count) {
  when(
    () => files.list(
      q: any(named: 'q', that: contains('in parents')),
      spaces: any(named: 'spaces'),
      orderBy: any(named: 'orderBy'),
      $fields: any(named: r'$fields'),
    ),
  ).thenAnswer(
    (_) async => drive.FileList(
      files: [for (int i = 0; i < count; i++) drive.File()..id = 'f$i'],
    ),
  );
}

void _verifyUploadedOnce(_MockFilesResource files) {
  verify(
    () => files.create(
      any(),
      uploadMedia: any(named: 'uploadMedia'),
      $fields: any(named: r'$fields'),
    ),
  ).called(1);
}

void _verifyRotateNeverListed(_MockFilesResource files) {
  verifyNever(
    () => files.list(
      q: any(named: 'q', that: contains('in parents')),
      spaces: any(named: 'spaces'),
      orderBy: any(named: 'orderBy'),
      $fields: any(named: r'$fields'),
    ),
  );
}

Future<DriveBackupResult> _run(_MockDriveApi api) {
  return DriveBackupService.uploadAndRotateForTest(
    api,
    filename: _filename,
    bytes: _bytes,
  );
}

void main() {
  setUpAll(() {
    registerFallbackValue(drive.File());
  });

  group('Drive 백업 — 올리기 성공 뒤 정리 실패는 성공 결과 (T-261206-019)', () {
    test('올리기 성공 + 정리 중 삭제가 던짐 → DriveBackupSuccess(폴더 주소)', () async {
      final d = _fakeDrive();
      _uploadSucceeds(d.files);
      _rotateListReturns(d.files, 8);
      when(() => d.files.delete(any())).thenThrow(
        drive.DetailedApiRequestError(500, 'backendError'),
      );

      final result = await _run(d.api);

      expect(result, isA<DriveBackupSuccess>());
      expect((result as DriveBackupSuccess).folderUrl, _folderUrl);
      _verifyUploadedOnce(d.files);
      verify(() => d.files.delete('f0')).called(1);
    });

    test('올리기 성공 + 정리 목록 읽기가 던짐 → DriveBackupSuccess, 삭제 0', () async {
      final d = _fakeDrive();
      _uploadSucceeds(d.files);
      when(
        () => d.files.list(
          q: any(named: 'q', that: contains('in parents')),
          spaces: any(named: 'spaces'),
          orderBy: any(named: 'orderBy'),
          $fields: any(named: r'$fields'),
        ),
      ).thenThrow(const SocketException('connection reset'));

      final result = await _run(d.api);

      expect(result, isA<DriveBackupSuccess>());
      expect((result as DriveBackupSuccess).folderUrl, _folderUrl);
      _verifyUploadedOnce(d.files);
      verifyNever(() => d.files.delete(any()));
    });

    test('올리기 성공 + 정리 성공 → DriveBackupSuccess, 가장 오래된 1개만 지워 7개 유지', () async {
      final d = _fakeDrive();
      _uploadSucceeds(d.files);
      _rotateListReturns(d.files, 8);
      when(() => d.files.delete(any())).thenAnswer((_) async {});

      final result = await _run(d.api);

      expect(result, isA<DriveBackupSuccess>());
      expect((result as DriveBackupSuccess).folderUrl, _folderUrl);
      verify(() => d.files.delete('f0')).called(1);
      for (int i = 1; i < 8; i++) {
        verifyNever(() => d.files.delete('f$i'));
      }
    });
  });

  group('Drive 백업 — 올리기 전·올리기 실패는 지금과 같은 실패 결과', () {
    test('올리기가 용량 초과로 던짐 → DriveBackupQuotaExceeded, 정리 안 함', () async {
      final d = _fakeDrive();
      _uploadThrows(
        d.files,
        drive.DetailedApiRequestError(403, 'storageQuotaExceeded'),
      );

      final result = await _run(d.api);

      expect(result, isA<DriveBackupQuotaExceeded>());
      _verifyRotateNeverListed(d.files);
      verifyNever(() => d.files.delete(any()));
    });

    test('올리기가 네트워크 오류로 던짐 → DriveBackupNetworkError, 정리 안 함', () async {
      final d = _fakeDrive();
      _uploadThrows(d.files, const SocketException('no network'));

      final result = await _run(d.api);

      expect(result, isA<DriveBackupNetworkError>());
      _verifyRotateNeverListed(d.files);
      verifyNever(() => d.files.delete(any()));
    });

    test('폴더 찾기가 권한 오류로 던짐 → DriveBackupPermissionDenied, 올리기 안 함', () async {
      final api = _MockDriveApi();
      final files = _MockFilesResource();
      when(() => api.files).thenReturn(files);
      when(
        () => files.list(
          q: any(named: 'q'),
          spaces: any(named: 'spaces'),
          $fields: any(named: r'$fields'),
        ),
      ).thenThrow(drive.DetailedApiRequestError(401, 'unauthorized'));

      final result = await _run(api);

      expect(result, isA<DriveBackupPermissionDenied>());
      verifyNever(
        () => files.create(
          any(),
          uploadMedia: any(named: 'uploadMedia'),
          $fields: any(named: r'$fields'),
        ),
      );
    });
  });
}
