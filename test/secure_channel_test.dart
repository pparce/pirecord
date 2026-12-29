import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/sync/pairing.dart';
import 'package:pnote/sync/secure_channel.dart';

import 'mem_wire.dart';

Future<Identity> ident(String id, int seed, {String platform = 'macos'}) =>
    Identity.fromSeed(
      id: id,
      name: id,
      platform: platform,
      seed: List.filled(32, seed),
    );

void main() {
  test('reconectar con claves fijadas: los dos lados se entienden y nada va en claro', () async {
    final a = await ident('a', 1);
    final b = await ident('b', 2);
    final (wa, wb) = MemWire.pair();

    final responder = SecureSession.respond(
      wb,
      b,
      decide: (h) async =>
          (accept: h.staticKeyB64 == a.publicKeyB64, pairSecret: null),
    );
    final sa = await SecureSession.initiate(
      wa,
      a,
      mode: 'resume',
      expectedPeerKey: b.publicKey,
    );
    final sb = await responder;

    final got = sb.messages.first;
    await sa.send({'t': 'recs', 'secret': 'la lista della spesa'});
    expect((await got)['secret'], 'la lista della spesa');

    for (final frame in wa.sent.skip(1)) {
      expect(frame, isA<List<int>>());
      expect(
        utf8.decode(frame as List<int>, allowMalformed: true),
        isNot(contains('spesa')),
      );
    }
    await sa.close();
    await sb.close();
  });

  test('si la clave del otro no es la fijada, no se abre la sesión', () async {
    final a = await ident('a', 1);
    final b = await ident('b', 2);
    final impostor = await ident('b', 9);
    final (wa, wb) = MemWire.pair();

    final responder = SecureSession.respond(
      wb,
      impostor,
      decide: (h) async => (accept: true, pairSecret: null),
    );
    await expectLater(
      SecureSession.initiate(
        wa,
        a,
        mode: 'resume',
        expectedPeerKey: b.publicKey,
      ),
      throwsA(isA<HandshakeRejected>()),
    );
    await expectLater(responder, throwsA(anything));
  });

  test(
    'enlazar con un secreto de QR distinto falla (nadie se mete en medio)',
    () async {
      final a = await ident('a', 1, platform: 'android');
      final b = await ident('b', 2);
      final (wa, wb) = MemWire.pair();

      final responder = SecureSession.respond(
        wb,
        b,
        decide: (h) async =>
            (accept: true, pairSecret: PairingOffer.newSecret()),
      );
      await expectLater(
        SecureSession.initiate(
          wa,
          a,
          mode: 'pair',
          pairSecret: PairingOffer.newSecret(),
        ),
        throwsA(anything),
      );
      await expectLater(responder, throwsA(anything));
    },
  );

  test('una trama repetida corta la sesión', () async {
    final a = await ident('a', 1);
    final b = await ident('b', 2);
    final (wa, wb) = MemWire.pair();
    final responder = SecureSession.respond(
      wb,
      b,
      decide: (h) async => (accept: true, pairSecret: null),
    );
    final sa = await SecureSession.initiate(
      wa,
      a,
      mode: 'resume',
      expectedPeerKey: b.publicKey,
    );
    final sb = await responder;
    final received = <Map<String, Object?>>[];
    sb.messages.listen(received.add);
    await sa.send({'n': 1});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    wa.send(wa.sent.last); // reenvía la última trama tal cual
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(received.length, 1);
    expect(sb.isClosed, isTrue);
    await sa.close();
  });

  test('el QR de enlace se codifica y se lee igual', () {
    final offer = PairingOffer(
      deviceId: 'dev1',
      name: 'Mac',
      platform: 'macos',
      publicKey: base64Encode(List.filled(32, 7)),
      secret: PairingOffer.newSecret(),
      addrs: const ['192.168.1.10:47820'],
    );
    final back = PairingOffer.tryParse(offer.encode())!;
    expect(back.deviceId, 'dev1');
    expect(back.secret, offer.secret);
    expect(back.addrs, offer.addrs);
    expect(PairingOffer.tryParse('https://example.com'), isNull);
  });
}
