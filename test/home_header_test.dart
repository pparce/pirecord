import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  testWidgets('la cabecera se va al bajar y vuelve al subir, pegada al dedo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    for (var i = 0; i < 30; i++) {
      app.store!.createObj(Kind.nota, title: 'Nota $i');
    }
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    // Un dedo de verdad: se mueve a pasos y la pantalla se redibuja entre medias.
    final list = find.byType(CustomScrollView).first;
    Future<void> finger(double dy) async {
      final g = await tester.startGesture(tester.getCenter(list));
      final steps = (dy.abs() / 10).ceil();
      for (var i = 0; i < steps; i++) {
        await g.moveBy(Offset(0, dy / steps));
        await tester.pump(const Duration(milliseconds: 16));
      }
      // Quieto antes de soltar: sin inercia.
      await tester.pump(const Duration(milliseconds: 300));
      await g.up();
      await tester.pumpAndSettle();
    }

    // Lo que se puede tocar de la barra: el logo (arriba) y «Tutto» (abajo).
    final logo = find.byKey(const ValueKey('home-logo')).hitTestable();
    final filters = find.text('Tutto').hitTestable();
    expect(logo, findsOneWidget);

    await finger(-600);
    expect(logo, findsNothing);
    expect(filters, findsNothing);

    // Al subir un poco asoma solo la parte de abajo, y al soltar se queda así:
    // sin encajes que la muevan sola.
    await finger(60);
    expect(filters, findsOneWidget);
    expect(logo, findsNothing);
    final y = tester.getRect(filters).top;
    await tester.pump(const Duration(seconds: 1));
    expect(tester.getRect(filters).top, y);

    // Subiendo más, entera; y bajando, se va otra vez.
    await finger(150);
    expect(logo, findsOneWidget);
    await finger(-300);
    expect(logo, findsNothing);
  });
}
