import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/ui/cards.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  test('reparto en columnas por peso: siempre a la más corta', () {
    expect(masonryColumns([2, 1, 1, 3, 1], 2), [
      [0, 3],
      [1, 2, 4],
    ]);
    expect(masonryColumnCount(390), 2);
    expect(masonryColumnCount(1000), 3);
  });

  testWidgets('con muchas notas solo se construyen las que se ven', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    for (var i = 0; i < 400; i++) {
      store.createObj(Kind.nota, title: 'Nota numero $i');
    }
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    final built = tester.widgetList(find.byType(ObjCard)).length;
    expect(built, lessThan(60)); // de más de 400
    expect(built, greaterThan(4));

    // Al bajar, se construyen las de más abajo (y no todas).
    await tester.drag(find.byType(CustomScrollView).first, const Offset(0, -3000));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.widgetList(find.byType(ObjCard)).length, lessThan(60));
  });
}
