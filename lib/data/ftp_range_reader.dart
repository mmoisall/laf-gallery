import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// FTP 파일의 앞부분만 받아 오는 최소 구현.
///
/// `ftpconnect` 패키지가 부분 읽기(REST)를 노출하지 않아, 헤더 확인용으로만
/// 쓰는 짧은 연결을 직접 만든다. 실패하면 null을 돌려주고 호출자는 기존
/// 방식(전체 다운로드)으로 되돌아간다.
class FtpRangeReader {
  FtpRangeReader._();

  /// 쉬는 제어 연결(같은 서버·계정이면 다시 로그인하지 않는다).
  static final Map<String, _Idle> _idle = <String, _Idle>{};

  /// 쉬는 연결 유지 시간.
  static const Duration _keepAlive = Duration(seconds: 20);

  static String _keyOf(String host, int? port, String user) =>
      '$host:${(port == null || port == 0) ? 21 : port}|$user';

  /// 풀을 비운다(테스트/서버 전환).
  static Future<void> reset() async {
    for (final _Idle i in _idle.values) {
      await i.close();
    }
    _idle.clear();
  }

  /// 쉬는 연결을 꺼낸다(만료됐으면 버린다).
  static _Idle? _takeIdle(String key) {
    final _Idle? i = _idle.remove(key);
    if (i == null) return null;
    if (DateTime.now().difference(i.usedAt) > _keepAlive) {
      unawaited(i.close());
      return null;
    }
    return i;
  }

  static void _putIdle(String key, _Idle i) {
    final _Idle? old = _idle.remove(key);
    if (old != null && !identical(old, i)) unawaited(old.close());
    i.usedAt = DateTime.now();
    _idle[key] = i;
  }

  /// [host]:[port]에서 [path]의 [offset]부터 [length]바이트를 읽는다.
  static Future<Uint8List?> read({
    required String host,
    required String user,
    required String pass,
    int? port,
    required String path,
    int offset = 0,
    required int length,
    Duration timeout = const Duration(seconds: 6),
  }) async {
    if (path.isEmpty || length <= 0) return null;
    final String poolKey = _keyOf(host, port, user);
    Socket? ctrl;
    Socket? data;
    final List<int> out = <int>[];
    bool reuse = false;
    _FtpLines? used;
    try {
      // 쉬는 연결이 있으면 로그인을 건너뛴다(헤더 요청이 많을 때 비용 절감).
      final _Idle? idle = _takeIdle(poolKey);
      late final _FtpLines lines;
      if (idle != null) {
        ctrl = idle.socket;
        lines = idle.lines;
        reuse = true;
      } else {
        ctrl = await Socket.connect(
          host,
          (port == null || port == 0) ? 21 : port,
          timeout: timeout,
        );
      }
      final Socket control = ctrl;
      if (!reuse) {
        lines = _FtpLines(control);
      }
      used = lines;
      if (!reuse) {
        await lines.expect(220);
        await _cmd(lines, control, 'USER $user', const <int>[230, 331]);
        await _cmd(lines, control, 'PASS $pass', const <int>[230, 202]);
        await _cmd(lines, control, 'TYPE I', const <int>[200]);
      }

      final String pasv = await _cmd(lines, control, 'PASV', const <int>[227]);
      final (InternetAddress, int)? addr = _pasvAddress(pasv);
      if (addr == null) return null;

      if (offset > 0) {
        await _cmd(lines, control, 'REST $offset', const <int>[350]);
      }

      // RETR은 응답(150/125) 뒤에 데이터 소켓이 열린다.
      control.write('RETR $path\r\n');
      await control.flush();
      final String reply = await lines.next(timeout: timeout);
      final int code = int.tryParse(reply.length >= 3 ? reply.substring(0, 3) : '') ?? 0;
      if (code != 150 && code != 125) return null;

      data = await Socket.connect(
        addr.$1.address,
        addr.$2,
        timeout: timeout,
      );
      await for (final List<int> chunk in data.timeout(timeout)) {
        out.addAll(chunk);
        if (out.length >= length) break;
      }
      if (out.isEmpty) return null;
      // 전송 완료(226)까지 읽어 두어야 다음 요청이 응답을 헷갈리지 않는다.
      try {
        await lines.expect(226, timeout: const Duration(seconds: 2));
      } catch (_) {}
      return Uint8List.fromList(
        out.length > length ? out.sublist(0, length) : out,
      );
    } catch (_) {
      return null;
    } finally {
      try {
        await data?.close();
      } catch (_) {}
      final Socket? c = ctrl;
      if (c != null) {
        // 성공했으면 다음 요청을 위해 남겨 두고, 실패했으면 닫는다.
        if (out.isNotEmpty) {
          // 이번 요청에 쓴 라인 리더를 그대로 넘겨야 한다(한 소켓에 하나만).
          final _FtpLines? l = used;
          if (l != null) {
            _putIdle(poolKey, _Idle.withLines(c, l));
          } else {
            try {
              await c.close();
            } catch (_) {}
          }
        } else {
          try {
            c.write('QUIT\r\n');
            await c.flush();
          } catch (_) {}
          try {
            await c.close();
          } catch (_) {}
        }
      }
    }
  }

  /// PASV 응답(`227 ... (h1,h2,h3,h4,p1,p2)`)에서 주소/포트를 뽑는다.
  static (InternetAddress, int)? _pasvAddress(String reply) {
    final RegExpMatch? m = RegExp(r'\((\d+),(\d+),(\d+),(\d+),(\d+),(\d+)\)')
        .firstMatch(reply);
    if (m == null) {
      // 괄호 없이 숫자만 오는 서버도 있다.
      final RegExpMatch? loose =
          RegExp(r'(\d+),(\d+),(\d+),(\d+),(\d+),(\d+)').firstMatch(reply);
      if (loose == null) return null;
      return _addrOf(loose);
    }
    return _addrOf(m);
  }

  static (InternetAddress, int)? _addrOf(RegExpMatch m) {
    final String ip = '${m[1]}.${m[2]}.${m[3]}.${m[4]}';
    final int p1 = int.tryParse(m[5] ?? '') ?? 0;
    final int p2 = int.tryParse(m[6] ?? '') ?? 0;
    final int port = p1 * 256 + p2;
    if (port <= 0) return null;
    final InternetAddress? addr = InternetAddress.tryParse(ip);
    if (addr == null) return null;
    return (addr, port);
  }

  static Future<String> _cmd(
    _FtpLines lines,
    Socket socket,
    String command,
    List<int> ok,
  ) async {
    socket.write('$command\r\n');
    await socket.flush();
    return lines.expect(ok.first, also: ok);
  }
}

/// 쉬는 FTP 제어 연결(읽기 버퍼까지 함께 재사용한다).
class _Idle {
  _Idle(this.socket) : lines = _FtpLines(socket);

  _Idle.withLines(this.socket, this.lines);

  final Socket socket;
  final _FtpLines lines;
  DateTime usedAt = DateTime.now();

  Future<void> close() async {
    try {
      socket.write('QUIT\r\n');
      await socket.flush();
    } catch (_) {}
    try {
      await socket.close();
    } catch (_) {}
  }
}

/// 소켓에서 한 줄씩 응답 코드를 읽어 준다.
class _FtpLines {
  _FtpLines(Socket socket) {
    socket.listen(
      (List<int> chunk) {
        _pending.addAll(chunk);
        _drain();
      },
      onDone: () {
        _done = true;
        _drain();
      },
      onError: (Object _) {
        _done = true;
        _drain();
      },
    );
  }

  final List<int> _pending = <int>[];
  final List<String> _replies = <String>[];
  final List<Completer<String>> _waiters = <Completer<String>>[];
  bool _done = false;

  void _drain() {
    // 줄 단위로 잘라 응답(3자리 숫자 + 공백 또는 '-')을 모은다.
    while (true) {
      final int nl = _pending.indexOf(10);
      if (nl < 0) break;
      final String line = String.fromCharCodes(_pending.sublist(0, nl))
          .replaceAll('\r', '')
          .trim();
      _pending.removeRange(0, nl + 1);
      if (line.isEmpty) continue;
      // 멀티라인 응답(예: 220-... )은 마지막 줄(220 공백)까지 이어 붙인다.
      if (_multi != null) {
        _multi = '$_multi\n$line';
        if (line.length >= 4 && line[3] == ' ') {
          final String done = _multi!;
          _multi = null;
          _push(done);
        }
        continue;
      }
      if (line.length >= 4 && line[3] == '-') {
        _multi = line;
        continue;
      }
      _push(line);
    }
    if (_done) {
      for (final Completer<String> w in _waiters) {
        if (!w.isCompleted) w.completeError(const SocketException('closed'));
      }
      _waiters.clear();
    }
  }

  String? _multi;

  void _push(String reply) {
    if (_waiters.isNotEmpty) {
      final Completer<String> w = _waiters.removeAt(0);
      if (!w.isCompleted) w.complete(reply);
      return;
    }
    _replies.add(reply);
  }

  Future<String> next({Duration? timeout}) {
    if (_replies.isNotEmpty) {
      return Future<String>.value(_replies.removeAt(0));
    }
    final Completer<String> c = Completer<String>();
    _waiters.add(c);
    if (timeout != null) {
      return c.future.timeout(
        timeout,
        onTimeout: () => throw const SocketException('ftp timeout'),
      );
    }
    return c.future;
  }

  /// [code]로 시작하는 응답을 기다린다([also]가 있으면 그 중 하나).
  Future<String> expect(int code, {List<int>? also, Duration? timeout}) async {
    while (true) {
      final String reply = await next(timeout: timeout);
      final int got =
          int.tryParse(reply.length >= 3 ? reply.substring(0, 3) : '') ?? 0;
      final List<int> ok = also ?? <int>[code];
      if (ok.contains(got)) return reply;
      // 1xx(예: 150)는 다음 응답을 계속 기다린다.
      if (got >= 100 && got < 200) continue;
      throw SocketException('ftp unexpected: $reply');
    }
  }
}
