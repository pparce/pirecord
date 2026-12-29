import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/sync/mailbox.dart';
import 'package:pnote/sync/secure_channel.dart';

Future<Identity> ident(String id, int seed) => Identity.fromSeed(
  id: id,
  name: id,
  platform: 'macos',
  seed: List.filled(32, seed),
);

void main() {
  test(
    'solo el destinatario abre el sobre, y no se puede desviar ni manipular',
    () async {
      final a = await ident('a', 1);
      final b = await ident('b', 2);
      final c = await ident('c', 3);
      final sealed = await Mailbox.seal(a, 'b', b.publicKey, {
        't': 'recs',
        'x': 'segreto',
      });

      expect(Mailbox.senderOf(sealed), 'a');
      expect((await Mailbox.open(b, a.publicKey, sealed))!['x'], 'segreto');
      // Otro dispositivo (aunque conozca las claves públicas) no puede.
      expect(await Mailbox.open(c, a.publicKey, sealed), isNull);
      // El remitente tampoco puede "recibirlo" como si se lo mandara b.
      expect(await Mailbox.open(a, b.publicKey, sealed), isNull);
      // Un byte cambiado: fuera.
      final tampered = sealed.replaceRange(
        40,
        41,
        sealed[40] == 'A' ? 'B' : 'A',
      );
      expect(await Mailbox.open(b, a.publicKey, tampered), isNull);
    },
  );
}
