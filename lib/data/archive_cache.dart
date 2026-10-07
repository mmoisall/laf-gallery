import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 고를 수 있는 보관 기간(일). 0은 캐시 사용 안 함.
const List<int> kArchiveCacheTtlChoices = <int>[0, 1, 7, 30, 365];

/// 저장된 값이 없을 때의 기본 보관 기간(일).
const int kArchiveCacheDefaultTtlDays = 7;

/// 디스크 I/O 동시 실행 상한.
const int kArchiveCacheMaxConcurrentOps = 4;

/// 중단된 tmp 파일을 정리하는 나이 기준.
const Duration kArchiveCacheTmpMaxAge = Duration(hours: 1);

/// 책파일 페이지 바이트를 디스크에 캐시한다(보관 기간 설정).
///
/// 압축파일(zip/cbz, rar/cbr, 7z/cb7)과 pdf를 갤러리/리딩 모드로 열 때 다시
/// 풀지 않도록 페이지 바이트를 그대로 저장한다.
///
/// - 항목 이름: `FNV-1a 64`(hex 16자리) + `.pg`. 해시 대상 문자열은
///   `<bookPath>\0<mtimeMs>\0<sizeBytes>\0<page>`이므로 책 파일을 고치면
///   (mtime/size 변화) 새 항목이 되고 옛 항목은 TTL로 정리된다.
/// - 쓰기는 `<key>.pg.tmp`에 쓴 뒤 rename(원자적)한다. 어떤 실패도 예외로
///   새지 않는다(읽기 실패/없음은 `null`).
/// - 항목의 마지막 사용 시각은 파일 mtime이다. 읽기/쓰기마다 mtime을
///   갱신하므로 자주 보는 페이지는 [purgeExpired]에서 살아남는다.
/// - [init] 전에는 [readPage]는 `null`, [writePage]는 무시다(크래시 없음).
/// - 동시성: 같은 키의 진행 중 쓰기는 하나의 Future를 공유하고, 디스크
///   작업은 [kArchiveCacheMaxConcurrentOps]개로 제한한다.
class ArchiveCache {
  ArchiveCache._();

  static final ArchiveCache instance = ArchiveCache._();

  /// 보관 기간 저장 키.
  static const String kTtlKey = 'archiveCacheTtlDays';

  static const String _entrySuffix = '.pg';
  static const String _tmpSuffix = '.pg.tmp';

  static Directory? _dir;
  static int _ttlDays = kArchiveCacheDefaultTtlDays;

  /// 같은 키의 진행 중 쓰기. 중복 쓰기를 막고 하나의 Future를 공유한다.
  final Map<String, Future<void>> _inflightWrites = <String, Future<void>>{};

  final _Semaphore _io = _Semaphore(kArchiveCacheMaxConcurrentOps);

  /// 캐시 폴더를 지정하고 보관 기간을 복원한 뒤 TTL 지난 항목을 정리한다.
  ///
  /// [dir]이 없으면 만든다. 보관 기간은 SharedPreferences [kTtlKey]에서 읽고,
  /// 저장된 값이 없으면 [kArchiveCacheDefaultTtlDays]를 쓴다. 설정 복원이나
  /// 정리가 실패해도 예외를 던지지 않는다.
  static Future<void> init(Directory dir) async {
    final ArchiveCache cache = instance;
    try {
      await dir.create(recursive: true);
    } catch (e, st) {
      _log('캐시 폴더 생성 실패: ${dir.path}', e, st);
    }
    _dir = dir;
    await cache._loadTtl();
    await cache.purgeExpired();
  }

  /// 보관 기간(일). 0이면 캐시하지 않는다. 저장 키 [kTtlKey]에서 복원한다.
  int get ttlDays => _ttlDays;

  /// 보관 기간을 [kArchiveCacheTtlChoices] 중 하나로 맞춰 저장한다.
  ///
  /// 값이 줄면(예: 0으로 끄면) 바로 [purgeExpired]를 돌려 정리한다.
  Future<void> setTtlDays(int days) async {
    final int next = clampTtlDays(days);
    final int previous = _ttlDays;
    _ttlDays = next;
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      await prefs.setInt(kTtlKey, next);
    } catch (e, st) {
      _log('보관 기간 저장 실패', e, st);
    }
    if (next < previous) await purgeExpired();
  }

  /// 캐시된 페이지(없거나 사용 안 함이면 `null`).
  ///
  /// 키는 `bookPath + mtimeMs + sizeBytes + page`다. 히트하면 항목 mtime을
  /// 갱신해 TTL 정리에서 살아남게 한다. 만료 여부는 [purgeExpired]가 판단하며
  /// 읽기는 만료된 항목도(아직 지워지지 않았다면) 돌려준다.
  Future<Uint8List?> readPage(
    String bookPath,
    int page, {
    required int mtimeMs,
    required int sizeBytes,
  }) async {
    final Directory? dir = _dir;
    if (dir == null || _ttlDays <= 0) return null;
    final String key = cacheKey(bookPath, page, mtimeMs: mtimeMs, sizeBytes: sizeBytes);
    final File file = File(_entryPath(dir, key));
    return _io.run<Uint8List?>(() async {
      try {
        if (!await file.exists()) return null;
        if (await file.length() == 0) {
          // 쓰다 만/깨진 항목: 지우고 미스로 본다.
          await file.delete();
          return null;
        }
        final Uint8List bytes = await file.readAsBytes();
        try {
          await file.setLastModified(DateTime.now());
        } catch (e, st) {
          _log('항목 mtime 갱신 실패: ${file.path}', e, st);
        }
        return bytes;
      } catch (e, st) {
        _log('캐시 읽기 실패: ${file.path}', e, st);
        return null;
      }
    });
  }

  /// 페이지를 캐시에 쓴다. [ttlDays]가 0이거나 [init] 전이면 아무 것도 하지
  /// 않는다. 빈 바이트는 저장하지 않는다. 실패는 조용히 무시한다.
  Future<void> writePage(
    String bookPath,
    int page,
    Uint8List bytes, {
    required int mtimeMs,
    required int sizeBytes,
  }) async {
    final Directory? dir = _dir;
    if (dir == null || _ttlDays <= 0 || bytes.isEmpty) return;
    final String key = cacheKey(bookPath, page, mtimeMs: mtimeMs, sizeBytes: sizeBytes);
    final Future<void>? running = _inflightWrites[key];
    if (running != null) {
      await running;
      return;
    }
    // NOTE: 반드시 블록 본문이어야 한다. Future를 반환하면 `whenComplete`가
    // 자기 자신을 기다려 교착한다.
    final Future<void> future = _writeEntry(dir, key, bytes).whenComplete(() {
      _inflightWrites.remove(key);
    });
    _inflightWrites[key] = future;
    await future;
  }

  /// 책 페이지 바이트를 디스크 캐시를 거쳐 가져온다.
  ///
  /// 캐시에 있으면 그대로, 없으면 [loader]로 만들고(렌더/압축 해제) 저장한다.
  /// pdf는 이 경로가 특히 중요하다(페이지마다 렌더+PNG 인코딩이 비싸다).
  Future<Uint8List> pageBytesCached(
    String bookPath,
    int page,
    Future<Uint8List> Function() loader,
  ) async {
    FileStat stat;
    try {
      stat = await File(bookPath).stat();
    } catch (_) {
      return loader();
    }
    final Uint8List? cached = await readPage(
      bookPath,
      page,
      mtimeMs: stat.modified.millisecondsSinceEpoch,
      sizeBytes: stat.size,
    );
    if (cached != null) return cached;
    final Uint8List bytes = await loader();
    await writePage(
      bookPath,
      page,
      bytes,
      mtimeMs: stat.modified.millisecondsSinceEpoch,
      sizeBytes: stat.size,
    );
    return bytes;
  }

  /// 만료된 항목(마지막 사용이 [ttlDays]보다 오래된 파일)을 지운다.
  ///
  /// [init]에서도 호출된다. 중단된 tmp 파일은 [kArchiveCacheTmpMaxAge]보다
  /// 오래된 것만 지운다(진행 중인 쓰기를 건드리지 않기 위해). [ttlDays]가
  /// 0이면 모든 항목을 지운다.
  Future<void> purgeExpired() async {
    final Directory? dir = _dir;
    if (dir == null) return;
    final int ttl = _ttlDays;
    final int nowMs = DateTime.now().millisecondsSinceEpoch;
    final int cutoffMs = ttl <= 0 ? nowMs + 1 : nowMs - Duration(days: ttl).inMilliseconds;
    final int tmpCutoffMs = nowMs - kArchiveCacheTmpMaxAge.inMilliseconds;
    await _io.run<void>(() async {
      try {
        if (!await dir.exists()) return;
        await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final String path = entity.path;
          final bool isTmp = path.endsWith(_tmpSuffix);
          if (!isTmp && !path.endsWith(_entrySuffix)) continue;
          try {
            final int mtimeMs = (await entity.stat()).modified.millisecondsSinceEpoch;
            if (isTmp) {
              if (mtimeMs < tmpCutoffMs) await entity.delete();
            } else if (mtimeMs < cutoffMs) {
              await entity.delete();
            }
          } catch (e, st) {
            _log('만료 항목 삭제 실패: $path', e, st);
          }
        }
      } catch (e, st) {
        _log('캐시 정리 실패', e, st);
      }
    });
  }

  /// 캐시 항목을 전부 지운다(중단된 tmp 포함).
  Future<void> clear() async {
    final Directory? dir = _dir;
    if (dir == null) return;
    await _io.run<void>(() async {
      try {
        if (!await dir.exists()) return;
        await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final String path = entity.path;
          if (!path.endsWith(_entrySuffix) && !path.endsWith(_tmpSuffix)) continue;
          try {
            await entity.delete();
          } catch (e, st) {
            _log('캐시 삭제 실패: $path', e, st);
          }
        }
      } catch (e, st) {
        _log('캐시 비우기 실패', e, st);
      }
    });
  }

  /// 현재 캐시 폴더 사용량(바이트). 캐시 파일(`.pg`, `*.pg.tmp`)만 센다.
  Future<int> sizeBytes() async {
    final Directory? dir = _dir;
    if (dir == null) return 0;
    return _io.run<int>(() async {
      int total = 0;
      try {
        if (!await dir.exists()) return 0;
        await for (final FileSystemEntity entity in dir.list(followLinks: false)) {
          if (entity is! File) continue;
          final String path = entity.path;
          if (!path.endsWith(_entrySuffix) && !path.endsWith(_tmpSuffix)) continue;
          try {
            total += await entity.length();
          } catch (e, st) {
            _log('항목 크기 확인 실패: $path', e, st);
          }
        }
      } catch (e, st) {
        _log('캐시 사용량 계산 실패', e, st);
      }
      return total;
    });
  }

  /// 안정적인(암호화 불필요) 캐시 키: `<bookPath>\0<mtimeMs>\0<sizeBytes>\0<page>`
  /// 의 UTF-8에 대한 FNV-1a 64비트를 hex 16자리로 적는다.
  @visibleForTesting
  static String cacheKey(
    String bookPath,
    int page, {
    required int mtimeMs,
    required int sizeBytes,
  }) {
    final List<int> bytes =
        utf8.encode('$bookPath\u0000$mtimeMs\u0000$sizeBytes\u0000$page');
    final BigInt mask = (BigInt.one << 64) - BigInt.one;
    final BigInt prime = BigInt.parse('100000001b3', radix: 16);
    BigInt hash = BigInt.parse('cbf29ce484222325', radix: 16);
    for (final int byte in bytes) {
      hash = (hash ^ BigInt.from(byte)) & mask;
      hash = (hash * prime) & mask;
    }
    return hash.toRadixString(16).padLeft(16, '0');
  }

  /// [days]를 [kArchiveCacheTtlChoices] 중 가장 가까운 값으로 맞춘다.
  /// 같은 거리면 더 작은 값을 고른다.
  @visibleForTesting
  static int clampTtlDays(int days) {
    if (kArchiveCacheTtlChoices.contains(days)) return days;
    if (days <= 0) return 0;
    int best = 0;
    int bestDistance = days.abs();
    for (final int value in kArchiveCacheTtlChoices) {
      final int distance = (days - value).abs();
      if (distance < bestDistance) {
        best = value;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// 테스트 전용: [init] 전 상태로 되돌린다.
  @visibleForTesting
  static void resetForTest() {
    _dir = null;
    _ttlDays = kArchiveCacheDefaultTtlDays;
    instance._inflightWrites.clear();
  }

  Future<void> _loadTtl() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final int? stored = prefs.getInt(kTtlKey);
      _ttlDays = stored == null ? kArchiveCacheDefaultTtlDays : clampTtlDays(stored);
    } catch (e, st) {
      _log('보관 기간 불러오기 실패', e, st);
    }
  }

  Future<void> _writeEntry(Directory dir, String key, Uint8List bytes) {
    return _io.run<void>(() async {
      final File out = File(_entryPath(dir, key));
      try {
        if (!out.parent.existsSync()) {
          await out.parent.create(recursive: true);
        }
        final File tmp = File('${out.path}$_tmpSuffix');
        await tmp.writeAsBytes(bytes, flush: true);
        try {
          await tmp.rename(out.path);
        } catch (e) {
          // 동시 쓰기가 먼저 이겼거나(Windows rename) rename이 거부된 경우다.
          // 유효한 항목이 있으면 tmp만 치우고 넘어간다.
          if (await out.exists() && await out.length() > 0) {
            try {
              await tmp.delete();
            } catch (_) {}
          } else {
            rethrow;
          }
        }
      } catch (e, st) {
        _log('캐시 쓰기 실패: ${out.path}', e, st);
      }
    });
  }

  static String _entryPath(Directory dir, String key) =>
      '${dir.path}${Platform.pathSeparator}$key$_entrySuffix';

  static void _log(String message, [Object? error, StackTrace? stack]) {
    if (kDebugMode) {
      debugPrint(error == null ? '[ArchiveCache] $message' : '[ArchiveCache] $message ($error)');
    }
  }
}

/// 최대 [max]개까지 동시에 실행시키는 간단한 세마포어.
class _Semaphore {
  _Semaphore(this.max);

  final int max;
  int _active = 0;
  final Queue<Completer<void>> _waiting = Queue<Completer<void>>();

  Future<T> run<T>(Future<T> Function() action) async {
    await _acquire();
    try {
      return await action();
    } finally {
      _release();
    }
  }

  Future<void> _acquire() {
    if (_active < max) {
      _active++;
      return Future<void>.value();
    }
    final Completer<void> waiter = Completer<void>();
    _waiting.add(waiter);
    return waiter.future;
  }

  void _release() {
    if (_waiting.isNotEmpty) {
      // 자리를 그대로 넘긴다(_active는 변하지 않음).
      _waiting.removeFirst().complete();
    } else {
      _active--;
    }
  }
}
