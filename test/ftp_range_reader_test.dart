import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:laf_gallery/data/ftp_range_reader.dart';

/// 최소 FTP 서버 흉내(PASV + REST + RETR).
///
/// 실제 소켓으로 명령/응답을 주고받아 부분 읽기 흐름을 검증한다.
class _FakeFtpServer {
  _FakeFtpServer(this.file);

  final Uint8List file;
  ServerSocket? _server;
  Socket? _data;
  final List<String> commands = <String>[];
  int restOffset = 0;

  int get port => _server!.port;

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server!.listen(_onClient);
  }

  Future<void> stop() async {
    _closed = true;
    try {
      await _data?.close();
    } catch (_) {}
    try {
      await _server?.close();
    } catch (_) {}
  }

  bool _closed = false;

  /// 닫힌 소켓에 쓰다 터지지 않게 감싼다(테스트가 끝난 뒤 늦게 도착하는 쓰기).
  Future<void> _send(Socket s, String text) async {
    if (_closed) return;
    try {
      s.write(text);
      await s.flush();
    } catch (_) {}
  }

  Future<void> _onClient(Socket socket) async {
    await _send(socket, '220 fake ready\r\n');
    String pending = '';
    socket.listen((List<int> chunk) async {
      pending += String.fromCharCodes(chunk);
      while (true) {
        final int nl = pending.indexOf('\n');
        if (nl < 0) break;
        final String line = pending.substring(0, nl).replaceAll('\r', '').trim();
        pending = pending.substring(nl + 1);
        if (line.isEmpty) continue;
        commands.add(line.split(' ').first);
        final String upper = line.toUpperCase();
        if (upper.startsWith('USER')) {
          await _send(socket, '331 need pass\r\n');
        } else if (upper.startsWith('PASS')) {
          await _send(socket, '230 ok\r\n');
        } else if (upper.startsWith('TYPE')) {
          await _send(socket, '200 type ok\r\n');
        } else if (upper.startsWith('PASV')) {
          // 데이터 소켓을 미리 열고 주소를 알려 준다.
          final ServerSocket dataServer = await ServerSocket.bind(
            InternetAddress.loopbackIPv4,
            0,
          );
          dataServer.listen((Socket s) {
            _data = s;
            final int from = restOffset.clamp(0, file.length);
            s.add(file.sublist(from));
            s.flush().then((_) => s.close());
          });
          final int p = dataServer.port;
          await _send(
            socket,
            '227 Entering Passive Mode (127,0,0,1,${p ~/ 256},${p % 256})\r\n',
          );
        } else if (upper.startsWith('REST')) {
          restOffset = int.tryParse(line.split(' ').last) ?? 0;
          await _send(socket, '350 rest ok\r\n');
        } else if (upper.startsWith('RETR')) {
          await _send(socket, '150 opening\r\n');
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await _send(socket, '226 done\r\n');
        } else if (upper.startsWith('QUIT')) {
          await _send(socket, '221 bye\r\n');
          _closed = true;
          try {
            await socket.close();
          } catch (_) {}
        } else {
          await _send(socket, '500 unknown\r\n');
        }
      }
    });
  }
}

void main() {
  test('FTP에서 앞부분만 받아 온다(REST/RETR)', () async {
    final Uint8List file = Uint8List.fromList(
      List<int>.generate(5000, (int i) => i % 251),
    );
    final _FakeFtpServer server = _FakeFtpServer(file);
    await server.start();
    addTearDown(server.stop);

    final Uint8List? head = await FtpRangeReader.read(
      host: '127.0.0.1',
      user: 'u',
      pass: 'p',
      port: server.port,
      path: '/a.png',
      length: 256,
    );

    expect(head, isNotNull);
    expect(head!.length, 256, reason: '요청한 길이만 받아야 한다');
    expect(head, equals(file.sublist(0, 256)));
    expect(server.commands, containsAll(<String>['USER', 'PASS', 'TYPE', 'PASV', 'RETR']));
    expect(server.commands, isNot(contains('REST')), reason: 'offset 0이면 REST를 쓰지 않는다');
  });

  test('offset을 주면 REST로 건너뛴 뒤 그 위치부터 받는다', () async {
    final Uint8List file = Uint8List.fromList(
      List<int>.generate(3000, (int i) => (i * 7) % 253),
    );
    final _FakeFtpServer server = _FakeFtpServer(file);
    await server.start();
    addTearDown(server.stop);

    final Uint8List? part = await FtpRangeReader.read(
      host: '127.0.0.1',
      user: 'u',
      pass: 'p',
      port: server.port,
      path: '/b.png',
      offset: 100,
      length: 64,
    );

    expect(part, isNotNull);
    expect(part!.length, 64);
    expect(part, equals(file.sublist(100, 164)));
    expect(server.commands, contains('REST'));
    expect(server.restOffset, 100);
  });

  test('같은 서버는 연결을 재사용한다(로그인 1회)', () async {
    await FtpRangeReader.reset();
    final Uint8List file = Uint8List.fromList(
      List<int>.generate(1000, (int i) => i % 251),
    );
    final _FakeFtpServer server = _FakeFtpServer(file);
    await server.start();
    addTearDown(() async {
      await FtpRangeReader.reset();
      await server.stop();
    });

    final Uint8List? a = await FtpRangeReader.read(
      host: '127.0.0.1',
      user: 'u',
      pass: 'p',
      port: server.port,
      path: '/a.png',
      length: 128,
    );
    final Uint8List? b = await FtpRangeReader.read(
      host: '127.0.0.1',
      user: 'u',
      pass: 'p',
      port: server.port,
      path: '/b.png',
      length: 128,
    );

    expect(a, isNotNull);
    expect(b, isNotNull);
    expect(
      server.commands.where((String c) => c == 'USER').length,
      1,
      reason: '두 번째 요청은 쉬는 연결을 다시 쓴다',
    );
    expect(
      server.commands.where((String c) => c == 'RETR').length,
      2,
      reason: '다운로드는 매번 새로 한다',
    );
  });

  test('연결 실패/빈 경로면 null(호출자가 폴백)', () async {
    expect(
      await FtpRangeReader.read(
        host: '127.0.0.1',
        user: 'u',
        pass: 'p',
        port: 1,
        path: '/x.png',
        length: 64,
      ),
      isNull,
    );
    expect(
      await FtpRangeReader.read(
        host: '127.0.0.1',
        user: 'u',
        pass: 'p',
        path: '',
        length: 64,
      ),
      isNull,
    );
  });
}
