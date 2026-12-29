import 'dart:convert';
import 'dart:io';

import 'package:pnote_relay/relay.dart';
import 'package:pnote_relay/src/connect_page.dart';
import 'package:test/test.dart';

Future<(int, String)> _req(
  RelayServer s,
  String method,
  String path, {
  Object? json,
  Map<String, String> headers = const {},
}) async {
  final c = HttpClient();
  try {
    final r = await c.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${s.port}$path'),
    );
    r.followRedirects = false;
    headers.forEach(r.headers.set);
    if (json != null) r.write(jsonEncode(json));
    final res = await r.close();
    return (res.statusCode, await utf8.decoder.bind(res).join());
  } finally {
    c.close();
  }
}

void main() {
  test('el contenido del QR lleva la dirección y, si hay, el código', () {
    final p = serverLinkPayload('wss://x.it/relay', adminCode: 'abc');
    expect(p, startsWith('NVS1:'));
    final j = jsonDecode(utf8.decode(base64Url.decode(p.substring(5))));
    expect(j, {'r': 'wss://x.it/relay', 'c': 'abc'});
    final open = jsonDecode(
      utf8.decode(
        base64Url.decode(serverLinkPayload('wss://x.it/relay').substring(5)),
      ),
    );
    expect(open, {'r': 'wss://x.it/relay'});
    expect(qrSvg(p), startsWith('<svg'));
  });

  test('servidor abierto: la página y el QR sin código', () async {
    final s = await RelayServer.start(
      port: 0,
      address: InternetAddress.loopbackIPv4,
    );
    final page = await _req(
      s,
      'GET',
      '/connetti',
      headers: {
        'x-forwarded-proto': 'https',
        'x-forwarded-host': 'note.example.it',
      },
    );
    expect(page.$1, 200);
    expect(page.$2, contains('wss://note.example.it/relay'));
    final qr = await _req(s, 'POST', '/connetti/qr', json: {'code': ''});
    expect(qr.$1, 200);
    expect(qr.$2, startsWith('<svg'));
    // Sin app web, la raíz lleva a la página.
    final root = await _req(s, 'GET', '/');
    expect(root.$1, HttpStatus.found);
    await s.close();
  });

  test(
    'con ADMIN_CODE: pide el código y frena a quien prueba muchos',
    () async {
      final s = await RelayServer.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        adminCode: 'secreto-largo',
        publicUrl: 'https://mio.example.it',
      );
      final page = await _req(s, 'GET', '/connetti');
      expect(page.$2, contains('wss://mio.example.it/relay'));
      expect(page.$2, isNot(contains('secreto-largo')));
      expect(
        (await _req(s, 'POST', '/connetti/qr', json: {'code': ''})).$1,
        401,
      );
      expect(
        (await _req(s, 'POST', '/connetti/qr', json: {'code': 'no'})).$1,
        401,
      );
      expect((await _req(s, 'GET', '/connetti/qr')).$1, 405);
      final ok = await _req(
        s,
        'POST',
        '/connetti/qr',
        json: {'code': 'secreto-largo'},
      );
      expect(ok.$1, 200);
      for (var i = 0; i < 40; i++) {
        await _req(s, 'POST', '/connetti/qr', json: {'code': 'x$i'});
      }
      expect(
        (await _req(
          s,
          'POST',
          '/connetti/qr',
          json: {'code': 'secreto-largo'},
        )).$1,
        429,
      );
      await s.close();
    },
  );
}
