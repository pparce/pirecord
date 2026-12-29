import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/backup.dart';
import 'package:pnote/data/exchange.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';

void main() {
  test(
    'backup cifrado: se abre con su contraseña y restaura las notas',
    () async {
      final a = Store.memory('a')..ensureDefaults();
      final n = a.createObj(Kind.nota, title: 'Ricetta segreta');
      a.addBlock(n.id, BlockKind.text, data: {'text': 'Farina e zucchero'});

      // Pocas iteraciones: la prueba no mide el KDF.
      final key = await BackupKey.derive('cavolfiore', iterations: 1000);
      final raw = await sealBackup(exportPnote(a), key);

      // Nada de las notas va en claro.
      expect(String.fromCharCodes(raw).contains('Ricetta'), isFalse);
      expect(backupDate(raw), isNotNull);

      await expectLater(
        openBackup(raw, 'sbagliata'),
        throwsA(isA<BackupException>()),
      );
      final data = await openBackup(raw, 'cavolfiore');

      final b = Store.memory('b')..ensureDefaults();
      final r = importPnote(b, data, replace: true);
      expect(r.notes, 1);
      final o = b.objects.single;
      expect(o.title, 'Ricetta segreta');
      expect(b.blocksOf(o.id).single.text, 'Farina e zucchero');
    },
  );

  test('un fichero que no es backup se rechaza', () async {
    await expectLater(
      openBackup(Uint8List.fromList([1, 2, 3, 4, 5, 6, 7, 8, 9]), 'x'),
      throwsA(isA<BackupException>()),
    );
  });
}
