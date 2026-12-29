import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/sync/secure_channel.dart';
import 'package:pnote/sync/share_service.dart';
import 'package:pnote/sync/sync_service.dart';
import 'package:pnote_relay/relay.dart';

import 'relay_sync_test.dart' show until;

/// El móvil de una persona, solo por internet.
Future<SyncService> phone(String id, String relayUrl) async {
  final store = Store.memory(id)..ensureDefaults();
  final s = SyncService(
    store,
    await Identity.fromSeed(
      id: id,
      name: id,
      platform: 'android',
      seed: List.filled(32, id.codeUnitAt(0)),
    ),
    isHub: true,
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
    data = await Directory.systemTemp.createTemp('share-relay');
    relay = await RelayServer.start(
      port: 0,
      address: InternetAddress.loopbackIPv4,
      dataDir: data.path,
      adminCode: 'codice-admin',
    );
    url = 'ws://127.0.0.1:${relay.port}/relay';
  });

  tearDown(() async {
    await relay.close();
    await data.delete(recursive: true);
  });

  test('invitar, compartir en vivo y dejar de compartir sin borrar nada', () async {
    final ana = await phone('ana', url);
    final beto = await phone('beto', url);
    addTearDown(() async {
      await ana.stop();
      await beto.stop();
    });

    // Servidor solo con invitación: nadie entra sin más.
    await until(() => ana.relay!.pending && beto.relay!.pending, 'en espera');
    expect(await ana.claimRelay('mal'), isFalse);
    expect(await ana.claimRelay('codice-admin'), isTrue);
    expect(ana.relay!.isOwner, isTrue);

    // Beto, sin invitación, no puede invitar ni dejar mensajes.
    await expectLater(
      beto.share!.createInvite(),
      throwsA(isA<ShareException>()),
    );

    // Ana invita a Beto (por un enlace); Beto lo acepta y entra en el servidor.
    final link = (await ana.share!.createInvite()).encode();
    final inv = ShareInvite.parse('Prova Pirecord: $link')!;
    await beto.share!.acceptInvite(inv, useRelay: beto.useRelay);
    expect(beto.relay!.connected, isTrue);
    await until(() => ana.share!.contacts.length == 1, 'Ana ve a Beto');
    expect(ana.share!.contacts.single.name, 'beto');
    // El código ya no vale para nadie más.
    final otro = await phone('otro', url);
    addTearDown(otro.stop);
    await until(() => otro.relay!.pending, 'otro en espera');
    await expectLater(
      otro.share!.acceptInvite(inv, useRelay: otro.useRelay),
      throwsA(isA<ShareException>()),
    );

    // Ana comparte una nota suya (fijada, en otro espacio) con Beto.
    final sa = ana.store;
    const space = 'space-lavoro';
    sa.put(space, {'type': 'space', 'name': 'Lavoro'});
    final note = sa.createObj(Kind.nota, title: 'Spesa', space: space);
    sa.setPinned(note.id, true);
    final first = sa.addBlock(note.id, BlockKind.text, data: {'text': 'latte'});
    final privata = sa.createObj(Kind.nota, title: 'Diario');
    await ana.share!.share(note.id, ana.share!.contacts.single.id);

    final sb = beto.store;
    await until(() => sb.obj(note.id) != null, 'llega la nota');
    await until(() => sb.blocksOf(note.id).length == 1, 'llegan los bloques');
    final got = sb.obj(note.id)!;
    expect(got.title, 'Spesa');
    // Lo de cada uno no viaja: en Beto va a su espacio y no está fijada.
    expect(got.space, defaultSpaceId);
    expect(got.pinned, isFalse);
    expect(sb.obj(privata.id), isNull);
    expect(beto.share!.sharedBy(note.id)?.name, 'ana');
    expect(ana.share!.sharedWith(note.id).single.name, 'beto');

    // En vivo, en los dos sentidos.
    sb.addBlock(note.id, BlockKind.text, data: {'text': 'pane'});
    await until(() => sa.blocksOf(note.id).length == 2, 'Beto → Ana');
    sa.updateBlock(first.id, {'text': 'latte di avena'});
    await until(
      () => sb.blockOf(first.id)?.text == 'latte di avena',
      'Ana → Beto',
    );

    // Beto no puede colar cambios en notas que no le compartieron.
    beto.store.put(privata.id, {'type': 'obj', 'title': 'pirata'});
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(sa.obj(privata.id)!.title, 'Diario');

    // Si Beto borra la nota, solo deja de compartirla: a Ana no se le borra nada.
    sb.deleteObj(note.id);
    await until(() => !ana.share!.isShared(note.id), 'deja de compartir');
    expect(sa.obj(note.id), isNotNull);
    expect(sa.blocksOf(note.id), hasLength(2));
    expect(sa.obj(note.id)!.pinned, isTrue);
  });

  test(
    'servidor cerrado: el móvil deja entrar al ordenador al enlazarlo',
    () async {
      final tel = await phone('tel', url);
      addTearDown(tel.stop);
      final store = Store.memory('mac')..ensureDefaults();
      final mac = SyncService(
        store,
        await Identity.fromSeed(
          id: 'mac',
          name: 'mac',
          platform: 'macos',
          seed: List.filled(32, 9),
        ),
        isHub: false,
        listen: false,
        dial: (_) async => null,
      );
      await mac.useRelay(url);
      await mac.start();
      addTearDown(mac.stop);
      await until(() => tel.relay!.pending && mac.relay!.pending, 'en espera');
      expect(await tel.claimRelay('codice-admin'), isTrue);

      final note = tel.store.createObj(Kind.nota, title: 'Dal telefono');
      final offer = await mac.startPairing();
      final result = mac.pairingResult!;
      await tel.approve(offer);
      await result;
      expect(mac.relay!.connected, isTrue);
      await until(() => mac.store.obj(note.id) != null, 'datos en el Mac');
    },
  );

  test(
    'invitar con varias notas: al aceptar llegan solas; nombre propio',
    () async {
      final ana = await phone('ana', url);
      final beto = await phone('beto', url);
      addTearDown(() async {
        await ana.stop();
        await beto.stop();
      });
      await until(() => ana.relay!.pending, 'ana en espera');
      expect(await ana.claimRelay('codice-admin'), isTrue);

      final note = ana.store.createObj(Kind.lista, title: 'Spesa');
      ana.store.addBlock(note.id, BlockKind.text, data: {'text': 'pane'});
      final other = ana.store.createObj(Kind.nota, title: 'Regali');
      final inv = await ana.share!.createInvite(notes: [note.id, other.id]);
      await beto.share!.acceptInvite(
        ShareInvite.parse(inv.encode())!,
        useRelay: beto.useRelay,
      );

      await until(
        () => beto.store.obj(note.id) != null,
        'la nota llega a Beto',
      );
      expect(beto.store.obj(note.id)!.title, 'Spesa');
      expect(beto.store.blocksOf(note.id), hasLength(1));
      await until(() => beto.store.obj(other.id) != null, 'y la otra también');
      expect(ana.share!.isShared(note.id), isTrue);
      expect(ana.share!.isShared(other.id), isTrue);
      expect(ana.store.meta['inviteNotes'], isEmpty);

      // Ana le pone nombre a Beto: se ve en sus notas, y no se pierde aunque
      // Beto vuelva a presentarse con el suyo.
      final b = ana.share!.contacts.single;
      ana.share!.renameContact(b.id, 'Roberto');
      expect(ana.share!.contacts.single.display, 'Roberto');
      expect(ana.store.get(note.id)!['share'], {
        'with': ['Roberto'],
      });
      await beto.share!.acceptInvite(
        await ana.share!.createInvite(),
        useRelay: beto.useRelay,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(ana.share!.contacts.single.display, 'Roberto');
      expect(ana.share!.contacts.single.name, 'beto');
    },
  );

  test('entre tres: quien comparte reenvía a los demás', () async {
    final ana = await phone('ana', url);
    final beto = await phone('beto', url);
    final carla = await phone('carla', url);
    addTearDown(() async {
      for (final s in [ana, beto, carla]) {
        await s.stop();
      }
    });
    await until(() => ana.relay!.pending, 'ana en espera');
    expect(await ana.claimRelay('codice-admin'), isTrue);
    for (final s in [beto, carla]) {
      await s.share!.acceptInvite(
        await ana.share!.createInvite(),
        useRelay: s.useRelay,
      );
    }
    await until(() => ana.share!.contacts.length == 2, 'contactos');

    final note = ana.store.createObj(Kind.lista, title: 'Viaggio');
    for (final c in ana.share!.contacts) {
      await ana.share!.share(note.id, c.id);
    }
    await until(() => carla.store.obj(note.id) != null, 'llega a Carla');
    await until(() => beto.store.obj(note.id) != null, 'llega a Beto');

    // Beto escribe; a Carla le llega a través de Ana.
    final b = beto.store.addBlock(
      note.id,
      BlockKind.text,
      data: {'text': 'passaporto'},
    );
    await until(() => carla.store.blockOf(b.id) != null, 'Beto → Ana → Carla');

    // Ana deja de compartir con Carla: Carla se queda la nota, sin más cambios.
    final carlaId = ana.share!.contacts.firstWhere((c) => c.name == 'carla').id;
    await ana.share!.unshare(note.id, carlaId);
    await until(() => !carla.share!.isShared(note.id), 'Carla fuera');
    ana.store.addBlock(note.id, BlockKind.text, data: {'text': 'solo Beto'});
    await until(() => beto.store.blocksOf(note.id).length == 2, 'a Beto sí');
    await Future<void>.delayed(const Duration(milliseconds: 500));
    expect(carla.store.blocksOf(note.id), hasLength(1));
    expect(carla.store.obj(note.id), isNotNull);
  });

  test(
    'espacio compartido: lo de dentro llega a todos, también lo nuevo',
    () async {
      final ana = await phone('ana', url);
      final beto = await phone('beto', url);
      final carla = await phone('carla', url);
      addTearDown(() async {
        for (final s in [ana, beto, carla]) {
          await s.stop();
        }
      });
      await until(() => ana.relay!.pending, 'ana en espera');
      expect(await ana.claimRelay('codice-admin'), isTrue);
      await beto.share!.acceptInvite(
        await ana.share!.createInvite(),
        useRelay: beto.useRelay,
      );
      // Carla entra con una invitación que ya lleva el espacio.
      const fam = 'space-famiglia';
      ana.store.put(fam, {'type': 'space', 'name': 'Famiglia'});
      final spesa = ana.store.createObj(Kind.lista, title: 'Spesa', space: fam);
      final mia = ana.store.createObj(Kind.nota, title: 'Solo mia');
      await until(() => ana.share!.contacts.length == 1, 'Beto');
      await ana.share!.shareSpace(fam, ana.share!.contacts.single.id);
      await carla.share!.acceptInvite(
        await ana.share!.createInvite(space: fam),
        useRelay: carla.useRelay,
      );

      // Lo que ya había: a los dos, en el mismo espacio.
      for (final (who, s) in [('Beto', beto), ('Carla', carla)]) {
        await until(() => s.store.obj(spesa.id) != null, 'Spesa a $who');
        expect(s.store.obj(spesa.id)!.space, fam);
        expect(s.store.spaceName(fam), 'Famiglia');
        expect(s.share!.spaceSharedBy(fam)?.name, 'ana');
      }
      expect(beto.store.obj(mia.id), isNull);

      // Una nota nueva de Ana en el espacio: llega sola.
      final cena = ana.store.createObj(Kind.nota, title: 'Cena', space: fam);
      await until(() => beto.store.obj(cena.id) != null, 'Cena a Beto');
      await until(() => carla.store.obj(cena.id) != null, 'Cena a Carla');

      // Beto crea una en el espacio: pasa por Ana y llega a Carla.
      final regali = beto.store.createObj(
        Kind.nota,
        title: 'Regali',
        space: fam,
      );
      await until(() => ana.store.obj(regali.id) != null, 'Regali a Ana');
      await until(() => carla.store.obj(regali.id) != null, 'Regali a Carla');
      expect(carla.store.obj(regali.id)!.space, fam);
      // Y lo que escribe Carla en ella le llega a Beto.
      final b = carla.store.addBlock(
        regali.id,
        BlockKind.text,
        data: {'text': 'sciarpa'},
      );
      await until(() => beto.store.blockOf(b.id) != null, 'Carla → Ana → Beto');

      // Ana saca una nota del espacio: deja de compartirse (Beto se la queda).
      ana.store.put(cena.id, {'space': defaultSpaceId});
      await until(() => !beto.share!.isShared(cena.id), 'Cena fuera');
      expect(beto.store.obj(cena.id), isNotNull);

      // El espacio principal no se comparte.
      await expectLater(
        ana.share!.shareSpace(defaultSpaceId, ana.share!.contacts.first.id),
        throwsA(isA<ShareException>()),
      );
    },
  );
}
