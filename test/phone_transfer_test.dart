import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/sync/phone_transfer.dart';

import 'mem_wire.dart';

Store _oldPhone() {
  final s = Store.memory('old')..ensureDefaults();
  s.meta['identity'] = {
    'id': 'old',
    'name': 'Telefono',
    'platform': 'android',
    'seed': 'AAAA',
  };
  s.meta['peers'] = {
    'mac': {'id': 'mac', 'name': 'Mac', 'platform': 'macos', 'pk': 'K'},
  };
  s.meta['relayToken'] = 'tok';
  s.meta['relayUrl'] = 'wss://relay';
  s.meta['cursors'] = {'mac': 42};
  s.createObj(Kind.nota, title: 'Diario');
  final gone = s.createObj(Kind.task, title: 'Borrata');
  s.delete(gone.id);
  for (var i = 0; i < 30; i++) {
    s.createObj(Kind.nota, title: 'Nota $i');
  }
  return s;
}

void main() {
  test('el QR del teléfono nuevo va y vuelve', () {
    final o = TransferOffer(
      addrs: ['192.168.1.5:47821'],
      key: TransferOffer.newKey(),
      name: 'Telefono',
    );
    final back = TransferOffer.tryParse(o.encode())!;
    expect(back.addrs, o.addrs);
    expect(back.key, o.key);
    expect(TransferOffer.tryParse('NV1:abc'), isNull);
    expect(TransferOffer.tryParse('NVT1:%%%'), isNull);
  });

  test('pasa todo al teléfono nuevo, que se queda de principal', () async {
    final old = _oldPhone();
    final fresh = Store.memory('new')..ensureDefaults();
    fresh.meta['identity'] = {'id': 'new', 'name': 'Telefono'};
    fresh.createObj(Kind.nota, title: 'Ya estaba aquí');

    final receiver = await TransferReceiver.start(
      name: 'Telefono',
      addrs: ['mem'],
    );
    final (a, b) = MemWire.pair();
    receiver.accept(a);

    final progress = <double>[];
    final sending = sendTransfer(
      receiver.offer,
      old,
      name: 'Telefono vecchio',
      dial: (_) async => b,
      onProgress: progress.add,
    );
    final pkg = await receiver.result;
    expect(pkg.from, 'Telefono vecchio');
    adoptTransfer(fresh, pkg);
    await receiver.confirm();
    await sending; // el viejo se entera de que está guardado

    // Nada va en claro por la red.
    expect(b.sent.join(), isNot(contains('Diario')));
    expect(progress.last, 1);

    final titles = fresh.objects.map((o) => o.title).toSet();
    expect(titles, containsAll(['Diario', 'Nota 29', 'Ya estaba aquí']));
    expect(titles, isNot(contains('Borrata')));
    expect(fresh.get(old.objects.first.id), isNotNull);

    // Es el principal: identidad, enlaces y buzón del viejo.
    expect((fresh.meta['identity'] as Map)['id'], 'old');
    expect(fresh.meta['peers'], old.meta['peers']);
    expect(fresh.meta['relayToken'], 'tok');
    expect(fresh.meta.containsKey('cursors'), isFalse);
    // Lo que pidan los enlazados desde la numeración del viejo les llega todo.
    expect(fresh.since(old.seq).length, fresh.since(0).length);

    // El viejo se queda las notas, sin identidad ni enlaces.
    forgetHandover(old);
    expect(old.objects.map((o) => o.title), contains('Diario'));
    expect(old.meta.containsKey('identity'), isFalse);
    expect(old.meta.containsKey('peers'), isFalse);
    expect(old.meta.containsKey('relayToken'), isFalse);
    expect(old.meta['relayUrl'], 'wss://relay');
  });

  test('sin la clave del QR no se recibe nada', () async {
    final receiver = await TransferReceiver.start(
      name: 'Telefono',
      addrs: ['mem'],
    );
    final (a, b) = MemWire.pair();
    receiver.accept(a);
    final impostor = TransferOffer(
      addrs: ['mem'],
      key: TransferOffer.newKey(),
      name: 'x',
    );
    await expectLater(
      sendTransfer(impostor, _oldPhone(), name: 'x', dial: (_) async => b),
      throwsA(isA<TransferException>()),
    );
    var got = false;
    receiver.result.then((_) => got = true, onError: (_) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(got, isFalse);
  });
}
