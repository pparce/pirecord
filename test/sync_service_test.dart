import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/sync/secure_channel.dart';
import 'package:pnote/sync/sync_service.dart';

import 'mem_wire.dart';

/// Red en memoria: cada dirección apunta a un servicio que acepta conexiones.
class Net {
  final nodes = <String, SyncService>{};
  final down = <String>{};
  final wires = <MemWire>[];

  Future<Wire?> Function(String) dialer() => (addr) async {
    final target = nodes[addr];
    if (target == null || down.contains(addr)) return null;
    final (mine, theirs) = MemWire.pair();
    wires.addAll([mine, theirs]);
    target.acceptWire(theirs);
    return mine;
  };
}

Future<SyncService> node(
  Net net,
  String id, {
  required bool hub,
  required int seed,
}) async {
  final store = Store.memory(id)..ensureDefaults();
  final identity = await Identity.fromSeed(
    id: id,
    name: id,
    platform: hub ? 'android' : 'macos',
    seed: List.filled(32, seed),
  );
  final s = SyncService(
    store,
    identity,
    isHub: hub,
    dial: net.dialer(),
    listen: false,
  )..testAddrs = [id];
  net.nodes[id] = s;
  await s.start();
  return s;
}

Future<void> until(bool Function() cond, {String? reason}) async {
  for (var i = 0; i < 200; i++) {
    if (cond()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('No se cumplió a tiempo: ${reason ?? ''}');
}

Future<void> pairSatellite(SyncService hub, SyncService sat) async {
  final offer = await sat.startPairing(hubAddress: hub.identity.id);
  final result = sat.pairingResult!;
  final peer = await hub.approve(offer);
  expect(peer.id, sat.identity.id);
  expect((await result).id, hub.identity.id);
}

void main() {
  late Net net;
  late List<SyncService> all;

  setUp(() {
    net = Net();
    all = [];
  });

  tearDown(() async {
    for (final s in all) {
      await s.stop();
    }
  });

  test('enlazar por QR mezcla lo que tenía cada uno', () async {
    final hub = await node(net, 'phone', hub: true, seed: 1);
    final sat = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, sat]);

    final a = hub.store.createObj(Kind.nota, title: 'Dal telefono');
    final b = sat.store.createObj(Kind.task, title: 'Dal Mac');

    await pairSatellite(hub, sat);
    await until(
      () => sat.store.obj(a.id) != null && hub.store.obj(b.id) != null,
    );
    expect(hub.peers.single.id, 'mac');
    expect(sat.hub!.id, 'phone');
  });

  test('cambios en vivo: satélite → móvil → otro satélite', () async {
    final hub = await node(net, 'phone', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    final web = await node(net, 'web', hub: false, seed: 3);
    all.addAll([hub, mac, web]);
    await pairSatellite(hub, mac);
    await pairSatellite(hub, web);
    await until(() => hub.isOnline('mac') && hub.isOnline('web'));
    await until(() => mac.isOnline('phone') && web.isOnline('phone'));

    final o = mac.store.createObj(Kind.nota, title: 'Scritta sul Mac');
    await until(
      () => web.store.obj(o.id)?.title == 'Scritta sul Mac',
      reason: 'relay',
    );

    web.store.updateObj(o.id, {'title': 'Corretta dal web'});
    await until(() => mac.store.obj(o.id)?.title == 'Corretta dal web');
    expect(hub.store.obj(o.id)?.title, 'Corretta dal web');
  });

  test('«Sincronizza ora» cambia una conexión muerta por una nueva', () async {
    final hub = await node(net, 'phone', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, mac]);
    await pairSatellite(hub, mac);
    await until(() => mac.isOnline('phone') && hub.isOnline('mac'));

    // La conexión se queda muerta, pero los dos la siguen creyendo abierta.
    for (final w in net.wires) {
      w.dead = true;
    }
    final o = hub.store.createObj(Kind.nota, title: 'Mentre dormiva');
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(mac.store.obj(o.id), isNull);
    expect(mac.isOnline('phone'), isTrue);

    // El botón: la vieja no contesta, se cierra y se abre otra.
    expect(await mac.syncNow(), isTrue);
    await until(() => mac.store.obj(o.id) != null, reason: 'hub → mac');
    final back = mac.store.createObj(Kind.nota, title: 'Dal Mac');
    await until(() => hub.store.obj(back.id) != null, reason: 'mac → hub');
  });

  test('sin conexión cada uno sigue en local y al volver convergen', () async {
    final hub = await node(net, 'phone', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, mac]);
    await pairSatellite(hub, mac);
    final o = hub.store.createObj(Kind.nota, title: 'Base');
    await until(() => mac.store.obj(o.id) != null);

    // Se corta: el Mac sigue trabajando en local.
    await mac.stop();
    await until(() => !hub.isOnline('mac'));
    net.down.add('mac');
    mac.store.updateObj(o.id, {'title': 'Titolo dal Mac'});
    final offline = mac.store.createObj(Kind.task, title: 'Fatto offline');
    hub.store.updateObj(o.id, {
      'tags': ['sport'],
    });

    // Vuelve: reconecta solo (resume con claves fijadas) y se pone al día.
    net.down.remove('mac');
    await mac.start();
    await until(
      () => hub.store.obj(offline.id) != null,
      reason: 'offline → hub',
    );
    await until(
      () => mac.store.obj(o.id)!.tags.contains('sport'),
      reason: 'hub → mac',
    );
    expect(hub.store.obj(o.id)!.title, 'Titolo dal Mac');
  });

  test('el satélite sabe qué notas tiene ya confirmadas el móvil', () async {
    final hub = await node(net, 'phone', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, mac]);
    await pairSatellite(hub, mac);
    final live = mac.store.createObj(Kind.nota, title: 'In vivo');
    await until(() => mac.pendingCount == 0, reason: 'confirmado en vivo');
    expect(hub.store.obj(live.id), isNotNull);
    expect(hub.pendingCount, 0, reason: 'el móvil no lleva esta cuenta');

    // Sin conexión: queda pendiente, y por nota (también por sus bloques).
    await mac.stop();
    net.down.add('mac');
    await until(() => !hub.isOnline('mac'));
    final off = mac.store.createObj(Kind.nota, title: 'Offline');
    mac.store.addBlock(off.id, BlockKind.text, data: {'text': 'ciao'});
    mac.store.updateObj(live.id, {'title': 'Cambiata'});
    expect(mac.pendingObjects, {off.id, live.id});
    expect(mac.unsentCount, mac.pendingCount);

    net.down.remove('mac');
    await mac.start();
    await until(() => mac.pendingCount == 0, reason: 'confirmado al volver');
    expect(mac.pendingObjects, isEmpty);
    expect(hub.store.obj(live.id)!.title, 'Cambiata');
  });

  test(
    'ediciones concurrentes del mismo campo acaban iguales en los dos',
    () async {
      final hub = await node(net, 'phone', hub: true, seed: 1);
      final mac = await node(net, 'mac', hub: false, seed: 2);
      all.addAll([hub, mac]);
      await pairSatellite(hub, mac);
      final o = hub.store.createObj(Kind.nota, title: 'X');
      await until(() => mac.store.obj(o.id) != null);
      await mac.stop();
      net.down.add('mac');
      hub.store.updateObj(o.id, {'title': 'A'});
      mac.store.updateObj(o.id, {'title': 'B'});
      net.down.remove('mac');
      await mac.start();
      await until(() => mac.isOnline('phone'));
      await until(
        () => hub.store.obj(o.id)!.title == mac.store.obj(o.id)!.title,
      );
    },
  );

  test('un dispositivo revocado ya no puede reconectar', () async {
    final hub = await node(net, 'phone', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, mac]);
    await pairSatellite(hub, mac);
    await until(() => mac.isOnline('phone'));
    await hub.unlink('mac');
    await until(
      () => mac.hub == null,
      reason: 'el Mac se entera de la revocación',
    );
    final o = hub.store.createObj(Kind.nota, title: 'Solo telefono');
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(mac.store.obj(o.id), isNull);
  });

  test('si el PC no contesta, se dice por qué y no se queda esperando', () async {
    final hub = await node(net, 'hub', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, mac]);
    // El cortafuegos del PC: el móvil no puede entrar.
    net.down.add('mac');
    final offer = await mac.startPairing();
    Matcher fails(PairingProblem p) => throwsA(
      isA<PairingFailure>().having((e) => e.problem, 'problem', p),
    );
    const t = Duration(milliseconds: 300);
    await expectLater(
      hub.approve(offer, timeout: t),
      fails(PairingProblem.lanBlocked),
    );
    // Contesta, pero ya no enseña ningún código.
    net.down.clear();
    mac.cancelPairing();
    await expectLater(
      hub.approve(offer, timeout: t),
      fails(PairingProblem.refused),
    );
    expect(hub.peers, isEmpty);
  });

  test('se insiste por la red local, también con varias direcciones', () async {
    final hub = await node(net, 'hub', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, mac]);
    mac.testAddrs = ['docker', 'mac'];
    net.down.add('mac');
    final offer = await mac.startPairing();
    final result = hub.approve(offer);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    net.down.clear();
    expect((await result).id, 'mac');
  });

  test('sin aprobación en el móvil no se enlaza', () async {
    final hub = await node(net, 'phone', hub: true, seed: 1);
    final mac = await node(net, 'mac', hub: false, seed: 2);
    all.addAll([hub, mac]);
    await mac.startPairing(hubAddress: 'phone');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(hub.peers, isEmpty);
    expect(mac.hub, isNull);
    mac.cancelPairing();
  });
}
