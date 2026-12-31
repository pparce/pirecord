import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/voice/transcriber.dart';

void main() {
  test('TinyASR por defecto, sin quitarle Whisper a quien ya lo tiene', () {
    expect(initialModel(null, hasWhisperBase: false).id, tinyAsrId);
    expect(initialModel(null, hasWhisperBase: true).id, 'base');
    expect(initialModel('small', hasWhisperBase: false).id, 'small');
    expect(initialModel('otro', hasWhisperBase: false).id, tinyAsrId);
  });

  test('sin las marcas de Whisper ni espacios de más', () {
    expect(
      cleanTranscript(
        ' [BLANK_AUDIO]\n Oggi  sono andato (musica) al mare. \n',
      ),
      'Oggi sono andato al mare.',
    );
    expect(cleanTranscript('[BLANK_AUDIO]'), '');
  });

  test('lo transcrito va justo después del audio', () {
    final s = Store.memory('a');
    final o = s.createObj(Kind.diario);
    s.addBlock(o.id, BlockKind.text, data: {'text': 'prima'});
    final audio = s.addBlock(o.id, BlockKind.audio, data: {'audio': 'AA=='});
    s.addBlock(o.id, BlockKind.text, data: {'text': 'dopo'});

    insertTranscript(s, audio, 'detto a voce');
    expect(
      [for (final b in s.blocksOf(o.id)) b.text],
      ['prima', '', 'detto a voce', 'dopo'],
    );
    expect(s.blocksOf(o.id)[1].kind, BlockKind.audio);
  });
}
