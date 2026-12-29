import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/sync/secure_channel.dart';
import 'package:pnote/sync/sync_service.dart';

Future<void> until(bool Function() cond) async {
  for (var i = 0; i < 300; i++) {
    if (cond()) return;
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  fail('No se cumplió a tiempo');
}

void main() {
  test('móvil y escritorio por WebSocket real: enlace, sincronía y web servida', () async {
    final hubStore = Store.memory('phone')..ensureDefaults();
    final hub = SyncService(
      hubStore,
      await Identity.fromSeed(
        id: 'phone',
        name: 'Telefono',
        platform: 'android',
        seed: List.filled(32, 1),
      ),
      isHub: true,
      webAsset: (path) async => path == 'index.html'
          ? Uint8List.fromList(gzip.encode(utf8.encode('<h1>pnote</h1>')))
          : null,
    );
    final macStore = Store.memory('mac')..ensureDefaults();
    final mac = SyncService(
      macStore,
      await Identity.fromSeed(
        id: 'mac',
        name: 'Mac',
        platform: 'macos',
        seed: List.filled(32, 2),
      ),
      isHub: false,
      listen: false,
    );
    await hub.start();
    await mac.start();
    addTearDown(() async {
      await mac.stop();
      await hub.stop();
    });

    // El móvil sirve la app web (comprimida) en la misma dirección.
    final http = HttpClient();
    final req = await http.getUrl(
      // El puerto real (si había otra app pnote abierta, el móvil de la prueba
      // acaba en el siguiente libre).
      Uri.parse('http://127.0.0.1:${hub.myAddresses.first.split(':').last}/'),
    );
    final res = await req.close();
    expect(res.statusCode, 200);
    expect(await res.transform(utf8.decoder).join(), contains('pnote'));
    http.close();

    final secret = hubStore.createObj(Kind.nota, title: 'Lista segreta');
    final offer = await mac.startPairing(
      hubAddress: '127.0.0.1:${hub.myAddresses.first.split(':').last}',
    );
    final peer = await hub.approve(offer);
    expect(peer.name, 'Mac');
    await mac.pairingResult;
    await until(() => macStore.obj(secret.id) != null);

    final fromMac = macStore.createObj(Kind.task, title: 'Dal Mac, in diretta');
    await until(() => hubStore.obj(fromMac.id) != null);
  });
}
