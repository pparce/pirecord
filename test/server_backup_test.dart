import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/backup.dart';
import 'package:pnote/data/server_backup.dart';
import 'package:pnote_relay/relay.dart';

void main() {
  test('la dirección de las copias sale de la del reenvío', () {
    expect(
      backupBase('wss://note.example.com/relay').toString(),
      'https://note.example.com/backup/',
    );
    expect(
      backupBase('ws://192.168.1.4:8080/relay').toString(),
      'http://192.168.1.4:8080/backup/',
    );
    expect(backupBase(''), isNull);
  });

  test(
    'el mismo hueco desde cualquier dispositivo con la misma contraseña',
    () async {
      final a = await ServerSlot.derive('una password', iterations: 1000);
      final b = await ServerSlot.derive('una password', iterations: 1000);
      final c = await ServerSlot.derive('otra password', iterations: 1000);
      expect(a.id, b.id);
      expect(a.writeKey, b.writeKey);
      expect(a.id, isNot(c.id));
      expect(a.id, hasLength(64));
      expect(a.id, isNot(a.writeKey));
    },
  );

  test('subir, sobrescribir, recuperar en blanco y borrar', () async {
    final relay = await RelayServer.start(
      port: 0,
      address: InternetAddress.loopbackIPv4,
    );
    final client = ServerBackupClient(
      backupBase('ws://127.0.0.1:${relay.port}/relay')!,
    );
    final slot = await ServerSlot.derive('segreta', iterations: 1000);

    // Cifrada antes de salir: el servidor no ve el contenido.
    final key = await BackupKey.derive('segreta', iterations: 1000);
    final first = await sealBackup({
      'format': 'pnote',
      'secret': 'diario',
    }, key);
    expect(utf8.decode(first, allowMalformed: true), isNot(contains('diario')));
    await client.upload(slot, first);
    final second = await sealBackup({'format': 'pnote', 'v': 2}, key);
    await client.upload(slot, second); // sustituye

    // Teléfono nuevo: solo sabe la contraseña.
    final again = await ServerSlot.derive('segreta', iterations: 1000);
    final got = await client.download(again);
    expect(got, isNotNull);
    expect(got!.bytes, second);
    final opened = await openBackup(Uint8List.fromList(got.bytes), 'segreta');
    expect(opened['v'], 2);

    // Otra persona con otra contraseña no la encuentra ni la pisa.
    final other = await ServerSlot.derive('altra', iterations: 1000);
    expect(await client.download(other), isNull);
    await expectLater(
      client.upload(ServerSlot(slot.id, other.writeKey), first),
      throwsA(isA<ServerBackupException>()),
    );

    await client.delete(slot);
    expect(await client.download(slot), isNull);
    await relay.close();
  });

  test('sin servidor da un error claro', () async {
    final client = ServerBackupClient(Uri.parse('http://127.0.0.1:1/backup/'));
    await expectLater(
      client.download(await ServerSlot.derive('x', iterations: 10)),
      throwsA(isA<ServerBackupException>()),
    );
  });
}
