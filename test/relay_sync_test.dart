import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/sync/relay_client.dart';
import 'package:pnote/sync/secure_channel.dart';
import 'package:pnote/sync/sync_service.dart';
import 'package:pnote_relay/relay.dart';

Future<void> until(bool Function() cond, [String what = '']) async {
  for (var i = 0; i < 400; i++) {
    if (cond()) return;
    await Future<void>.delayed(const Duration(milliseconds: 25));
  }
  fail('No se cumplió a tiempo: $what');
}

/// Sin red local entre ellos: solo el servidor de reenvío.
Future<SyncService> device(
  String id, {
  required bool hub,
  required String relayUrl,
}) async {
  final store = Store.memory(id)..ensureDefaults();
  final s = SyncService(
    store,
    await Identity.fromSeed(
      id: id,
      name: id,
      platform: hub ? 'android' : 'macos',
      seed: List.filled(32, id.codeUnitAt(0)),
    ),
    isHub: hub,
    listen: false,
    dial: (_) async => null,
  );
  await s.useRelay(relayUrl);
  await s.start();
  return s;
}

void main() {
  late RelayServer relay;
  late Directory data;
  late String url;

  setUp(() async {
    data = await Directory.systemTemp.createTemp('nv-relay');
    relay = await RelayServer.start(
      port: 0,
      address: InternetAddress.loopbackIPv4,
      dataDir: data.path,
    );
    url = 'ws://127.0.0.1:${relay.port}/relay';
  });

  tearDown(() async {
    await relay.close();
    await data.delete(recursive: true);
  });

  test(
    'por internet: enlazar, sincronía en vivo y buzón con el otro cerrado',
    () async {
      final phone = await device('phone', hub: true, relayUrl: url);
      final mac = await device('mac', hub: false, relayUrl: url);
      addTearDown(() async {
        await phone.stop();
        await mac.stop();
      });
      await until(
        () => phone.relay!.connected && mac.relay!.connected,
        'relay',
      );

      // El buzón calculado en local (para el QR) es el que asigna el servidor.
      expect(await mac.relay!.ownInbox(), mac.relay!.inbox);
      final fresh = RelayClient(url: url, token: RelayClient.newToken());
      final local = await fresh.ownInbox();
      fresh.start();
      await until(() => fresh.connected, 'cliente nuevo');
      expect(fresh.inbox, local);
      await fresh.stop();

      // Enlace: el QR lleva el buzón y el móvil llama por el servidor.
      final before = phone.store.createObj(
        Kind.nota,
        title: 'Già sul telefono',
      );
      final offer = await mac.startPairing();
      expect(offer.inbox, isNotNull);
      final result = mac.pairingResult!;
      await phone.approve(offer);
      await result;
      await until(() => mac.store.obj(before.id) != null, 'datos tras enlazar');
      await until(
        () => phone.isOnline('mac') && mac.isOnline('phone'),
        'en línea',
      );

      // En vivo.
      final live = mac.store.createObj(Kind.task, title: 'In diretta');
      await until(() => phone.store.obj(live.id) != null, 'en vivo');

      // El Mac se cierra; el móvil escribe y lo deja en su buzón.
      await mac.stop();
      await until(() => !phone.isOnline('mac'), 'mac fuera');
      final forMac = phone.store.createObj(
        Kind.nota,
        title: 'Scritta col Mac chiuso',
      );
      await phone.flushMail();

      // Ahora se cierra el móvil y el Mac vuelve: lo recibe sin que el móvil esté.
      await phone.stop();
      await mac.start();
      await until(() => mac.store.obj(forMac.id) != null, 'buzón → mac');

      // Y al revés: el Mac escribe con el móvil cerrado; el móvil lo recoge al abrir.
      final forPhone = mac.store.createObj(
        Kind.nota,
        title: 'Dal Mac, telefono spento',
      );
      await mac.flushMail();
      await mac.stop();
      await phone.start();
      await until(() => phone.store.obj(forPhone.id) != null, 'buzón → móvil');
    },
  );

  test('el servidor solo guarda sobres que no puede leer', () async {
    final phone = await device('phone', hub: true, relayUrl: url);
    final mac = await device('mac', hub: false, relayUrl: url);
    addTearDown(() async {
      await phone.stop();
      await mac.stop();
    });
    await until(() => phone.relay!.connected && mac.relay!.connected);
    final offer = await mac.startPairing();
    final result = mac.pairingResult!;
    await phone.approve(offer);
    await result;
    await until(() => mac.isOnline('phone'));
    await mac.stop();
    await until(() => !phone.isOnline('mac'));
    phone.store.createObj(Kind.nota, title: 'Diario segretissimo');
    await phone.flushMail();

    // El servidor confirma antes de terminar de escribir a disco.
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final files = data
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .toList();
    expect(files, isNotEmpty);
    var envelopes = 0;
    for (final f in files) {
      for (final mail in jsonDecode(f.readAsStringSync()) as List) {
        // Quitando las capas de transporte (base64 y JSON) solo queda texto cifrado.
        final env = jsonDecode(
          utf8.decode(base64Decode(mail['data'] as String)),
        ) as Map;
        expect(env.keys, containsAll(['n', 'c', 'm']));
        final inner = utf8.decode(
          base64Decode(env['c'] as String),
          allowMalformed: true,
        );
        expect(inner, isNot(contains('segretissimo')));
        expect(inner, isNot(contains('recs')));
        envelopes++;
      }
    }
    expect(envelopes, greaterThan(0));
  });
}
