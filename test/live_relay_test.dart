@Tags(['live'])
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/sync/secure_channel.dart';
import 'package:pnote/sync/sync_service.dart';

/// Contra un servidor desplegado:
/// `flutter test --tags live test/live_relay_test.dart --dart-define=LIVE_RELAY=wss://…/relay`
/// (añadir `--platform chrome` para probar el código de la web).
const url = String.fromEnvironment('LIVE_RELAY');

Future<void> until(bool Function() cond, String what) async {
  for (var i = 0; i < 600; i++) {
    if (cond()) return;
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  fail('No se cumplió a tiempo: $what');
}

Future<SyncService> device(String id, {required bool hub}) async {
  final store = Store.memory(id)..ensureDefaults();
  final s = SyncService(
    store,
    await Identity.fromSeed(
      id: '$id-${DateTime.now().microsecondsSinceEpoch}',
      name: id,
      platform: hub ? 'android' : 'web',
      seed: List.generate(
        32,
        (i) =>
            (DateTime.now().microsecondsSinceEpoch + i * 7 + id.length) & 0xff,
      ),
    ),
    isHub: hub,
    listen: false,
    dial: (_) async => null,
  );
  await s.useRelay(url);
  await s.start();
  return s;
}

void main() {
  test(
    'móvil ↔ web por el servidor desplegado',
    () async {
      final phone = await device('phone', hub: true);
      final web = await device('web', hub: false);
      addTearDown(() async {
        await phone.stop();
        await web.stop();
      });
      await until(
        () => phone.relay!.connected && web.relay!.connected,
        'conectar al servidor',
      );

      final offer = await web.startPairing();
      expect(offer.inbox, isNotNull, reason: 'el QR debe llevar el buzón');
      final result = web.pairingResult!;
      await phone.approve(offer);
      await result;
      debugPrint('enlazados');

      final fromPhone = phone.store.createObj(Kind.nota, title: 'Dal telefono');
      await until(() => web.store.obj(fromPhone.id) != null, 'móvil → web');
      final fromWeb = web.store.createObj(Kind.nota, title: 'Dal browser');
      await until(() => phone.store.obj(fromWeb.id) != null, 'web → móvil');
      debugPrint('sincronizados en los dos sentidos');
    },
    skip: url.isEmpty ? 'sin LIVE_RELAY' : false,
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
