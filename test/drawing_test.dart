import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/exchange.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/ui/drawing.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  test('un trazo se guarda y se recupera igual (con 4 decimales)', () {
    const s = Stroke(Color(0xFF9DB8FF), 0.014, [
      Offset(0.1, 0.2),
      Offset(0.123456, 0.5),
    ]);
    final back = Stroke.fromJson(s.toJson())!;
    expect(back.color, s.color);
    expect(back.width, 0.014);
    expect(back.points, const [Offset(0.1, 0.2), Offset(0.1235, 0.5)]);
  });

  test('el dibujo y el audio viajan en el formato .pnote', () {
    final store = Store.memory('t')..ensureDefaults();
    final o = store.createObj(Kind.disegno, title: 'Schizzo');
    store.addBlock(
      o.id,
      BlockKind.drawing,
      data: {
        'strokes': [
          const Stroke(Color(0xFFF2F3F5), 0.01, [Offset(0, 0)]).toJson(),
        ],
        'ratio': 0.75,
      },
    );
    store.addBlock(
      o.id,
      BlockKind.audio,
      data: {'audio': 'AAAA', 'mime': 'audio/mp4', 'ms': 1500},
    );
    final copy = duplicateNotes(store, [o.id]).values.single;
    final blocks = store.blocksOf(copy);
    expect(blocks.map((b) => b.kind), [BlockKind.drawing, BlockKind.audio]);
    expect(Stroke.listOf(blocks.first), hasLength(1));
    expect(blocks.first.ratio, 0.75);
    expect(blocks.last.ms, 1500);
  });

  testWidgets('dibujar en el lienzo guarda el trazo en la nota', (
    tester,
  ) async {
    final (app, _, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.disegno);
    final b = store.addBlock(o.id, BlockKind.drawing);
    await tester.pumpWidget(frame(app, DrawingScreen(blockId: b.id)));
    await tester.pump();

    final canvas = find.byKey(const ValueKey('drawing-canvas'));
    await tester.dragFrom(
      tester.getCenter(canvas),
      const Offset(80, 40),
      touchSlopX: 0,
    );
    await tester.pump();
    expect(Stroke.listOf(store.blockOf(b.id)!), hasLength(1));
    expect(store.blockOf(b.id)!.ratio, isNotNull);

    // Deshacer lo quita también de la nota.
    await tester.tap(find.byTooltip('Annulla'));
    await tester.pump();
    expect(store.blockOf(b.id)!.strokes, isEmpty);
    await tester.pump(const Duration(seconds: 1)); // el guardado diferido
  });
}
