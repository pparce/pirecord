import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:pnote_relay/relay.dart';
import 'package:test/test.dart';

class Probe {
  Probe._(this.ws) {
    ws.listen((m) {
      if (m is String) messages.add((jsonDecode(m) as Map).cast<String, Object?>());
    });
  }
  final WebSocket ws;
  final messages = <Map<String, Object?>>[];

  static Future<Probe> connect(int port, String token, {String expect = 'ready'}) async {
    final p = Probe._(await WebSocket.connect('ws://127.0.0.1:$port/relay'));
    p.ws.add(jsonEncode({'t': 'hello', 'token': token}));
    await p.waitFor(expect);
    return p;
  }

  Future<Map<String, Object?>> waitFor(String t) async {
    for (var i = 0; i < 100; i++) {
      final hit = messages.where((m) => m['t'] == t);
      if (hit.isNotEmpty) {
        final m = hit.first;
        messages.remove(m);
        return m;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    throw TimeoutException('sin $t');
  }

  void send(Map<String, Object?> m) => ws.add(jsonEncode(m));
}

String inboxOf(String token) => sha256.convert(utf8.encode(token)).toString();

void main() {
  test('el buzón sobrevive a un reinicio y solo lo recibe quien tiene el token', () async {
    final dir = await Directory.systemTemp.createTemp('relay');
    addTearDown(() => dir.delete(recursive: true));
    final tokenA = 'a' * 64, tokenB = 'b' * 64, tokenC = 'c' * 64;

    var server = await RelayServer.start(port: 0, dataDir: dir.path);
    final a = await Probe.connect(server.port, tokenA);
    a.send({'t': 'post', 'to': inboxOf(tokenB), 'id': '0123456789abcdef', 'data': 'c2lnaWxsYXRv'});
    await a.waitFor('posted');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    await server.close();

    server = await RelayServer.start(port: 0, dataDir: dir.path);
    addTearDown(server.close);
    final c = await Probe.connect(server.port, tokenC);
    final b = await Probe.connect(server.port, tokenB);
    final mail = await b.waitFor('mail');
    expect(mail['data'], 'c2lnaWxsYXRv');
    expect(mail['from'], inboxOf(tokenA));
    expect(c.messages.where((m) => m['t'] == 'mail'), isEmpty);

    // Tras el acuse, no vuelve a entregarse.
    b.send({'t': 'ack', 'id': '0123456789abcdef'});
    await Future<void>.delayed(const Duration(milliseconds: 200));
    final b2 = await Probe.connect(server.port, tokenB);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(b2.messages.where((m) => m['t'] == 'mail'), isEmpty);
  });

  test('llamar a un buzón desconectado se rechaza', () async {
    final server = await RelayServer.start(port: 0);
    addTearDown(server.close);
    final a = await Probe.connect(server.port, 'd' * 64);
    a.send({'t': 'dial', 'to': inboxOf('e' * 64), 'cid': '00000000000000aa'});
    final closed = await a.waitFor('closed');
    expect(closed['why'], 'offline');
  });

  group('solo con invitación', () {
    late RelayServer server;
    late Directory dir;
    final tok = {
      for (final n in ['admin', 'mac', 'ana', 'anaMac', 'x'])
        n: n.padRight(32, '0').codeUnits.map((c) => (c % 16).toRadixString(16)).join(),
    };

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('relay-access');
      server = await RelayServer.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        dataDir: dir.path,
        adminCode: 'secreto-del-admin',
      );
    });
    tearDown(() async {
      await server.close();
      await dir.delete(recursive: true);
    });

    test('quien no está autorizado espera y no puede dejar mensajes ni llamar', () async {
      final x = await Probe.connect(server.port, tok['x']!, expect: 'pending');
      x.send({'t': 'post', 'to': inboxOf(tok['admin']!), 'id': '0011223344556677', 'data': 'aGk='});
      expect((await x.waitFor('rejected'))['why'], 'denied');
      x.send({'t': 'dial', 'to': inboxOf(tok['admin']!), 'cid': '0011223344556677'});
      expect((await x.waitFor('closed'))['why'], 'denied');
      x.send({'t': 'claim', 'code': 'otro'});
      expect((await x.waitFor('denied'))['why'], 'code');
      x.send({'t': 'redeem', 'code': 'inventado'});
      expect((await x.waitFor('denied'))['why'], 'invite');
      await x.ws.close();
    });

    test('administrador, sus dispositivos, una invitación y quitar el acceso', () async {
      final admin = await Probe.connect(server.port, tok['admin']!, expect: 'pending');
      admin.send({'t': 'claim', 'code': 'secreto-del-admin'});
      expect((await admin.waitFor('ready'))['role'], 'owner');

      // Su ordenador espera conectado y entra en cuanto el móvil lo autoriza.
      final mac = await Probe.connect(server.port, tok['mac']!, expect: 'pending');
      admin.send({'t': 'admit', 'inbox': inboxOf(tok['mac']!)});
      expect((await mac.waitFor('ready'))['role'], 'member');

      // Un miembro no puede invitar a otras personas.
      mac.send({'t': 'invite'});
      expect((await mac.waitFor('denied'))['why'], 'owner');

      // Invitación de un solo uso para Ana; Ana autoriza a su ordenador.
      admin.send({'t': 'invite'});
      final code = (await admin.waitFor('invite'))['code'] as String;
      final ana = await Probe.connect(server.port, tok['ana']!, expect: 'pending');
      ana.send({'t': 'redeem', 'code': code});
      await ana.waitFor('ready');
      final x = await Probe.connect(server.port, tok['x']!, expect: 'pending');
      x.send({'t': 'redeem', 'code': code});
      expect((await x.waitFor('denied'))['why'], 'invite');
      final anaMac = await Probe.connect(server.port, tok['anaMac']!, expect: 'pending');
      ana.send({'t': 'admit', 'inbox': inboxOf(tok['anaMac']!)});
      await anaMac.waitFor('ready');

      admin.send({'t': 'members'});
      final list = ((await admin.waitFor('members'))['list'] as List).cast<Map>();
      expect(list.where((m) => m['pending'] != true).map((m) => m['inbox']).toSet(), {
        for (final n in ['admin', 'mac', 'ana', 'anaMac']) inboxOf(tok[n]!),
      });

      // Quitar a Ana quita también lo que ella autorizó, y sobrevive a un reinicio.
      admin.send({'t': 'revoke', 'inbox': inboxOf(tok['ana']!)});
      await admin.waitFor('revoked');
      await server.close();
      server = await RelayServer.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        dataDir: dir.path,
        adminCode: 'secreto-del-admin',
      );
      for (final n in ['ana', 'anaMac']) {
        final p = await Probe.connect(server.port, tok[n]!, expect: 'pending');
        await p.ws.close();
      }
      for (final n in ['admin', 'mac']) {
        final p = await Probe.connect(server.port, tok[n]!);
        await p.ws.close();
      }
      for (final p in [admin, mac, ana, anaMac, x]) {
        await p.ws.close();
      }
    });

    test('sin código de administrador, abierto como siempre', () async {
      final open = await RelayServer.start(port: 0, address: InternetAddress.loopbackIPv4);
      final p = await Probe.connect(open.port, tok['x']!);
      expect(p.messages, isEmpty);
      await p.ws.close();
      await open.close();
    });
  });
}
