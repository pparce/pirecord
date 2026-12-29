import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/sync/server_link.dart';

String _qr(Map<String, Object?> j) =>
    'NVS1:${base64Url.encode(utf8.encode(jsonEncode(j)))}';

void main() {
  test('lee el QR de /connetti, con y sin código de administrador', () {
    final a = ServerLink.tryParse(
      _qr({'r': 'wss://note.x.it/relay', 'c': 'abc'}),
    )!;
    expect(a.relayUrl, 'wss://note.x.it/relay');
    expect(a.adminCode, 'abc');
    expect(a.host, 'note.x.it');
    final b = ServerLink.tryParse(_qr({'r': 'wss://note.x.it/relay'}))!;
    expect(b.adminCode, isNull);
  });

  test('rechaza lo que no es el QR de un servidor', () {
    expect(ServerLink.tryParse('NV1:xxx'), isNull);
    expect(ServerLink.tryParse('NVS1:%%%'), isNull);
    expect(ServerLink.tryParse(_qr({'r': 'https://note.x.it/relay'})), isNull);
    expect(ServerLink.tryParse(_qr({'r': ''})), isNull);
  });

  test('la dirección escrita a mano se vuelve wss://…/relay', () {
    expect(normalizeRelayUrl('note.x.it'), 'wss://note.x.it/relay');
    expect(normalizeRelayUrl('https://note.x.it/'), 'wss://note.x.it/relay');
    expect(
      normalizeRelayUrl('https://note.x.it/connetti'),
      'wss://note.x.it/relay',
    );
    expect(normalizeRelayUrl('wss://note.x.it/relay'), 'wss://note.x.it/relay');
    expect(
      normalizeRelayUrl('http://192.168.1.5:8080'),
      'ws://192.168.1.5:8080/relay',
    );
    expect(normalizeRelayUrl(''), isNull);
    expect(normalizeRelayUrl('ftp://x'), isNull);
  });
}
