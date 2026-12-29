import 'package:flutter/gestures.dart' show kLongPressTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  testWidgets('selección múltiple: seleccionar, borrar y deshacer', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    final before = store.objects.length;
    expect(
      find.byTooltip('Nuovo'),
      findsNothing,
    ); // el «+» es un botón sin tooltip
    expect(find.bySemanticsLabel('Nuovo'), findsOneWidget);

    // Mantener pulsada una nota la selecciona.
    await tester.longPress(find.text('Obiettivi 2027'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('1'), findsOneWidget);
    expect(find.byTooltip('Elimina'), findsOneWidget);
    expect(find.bySemanticsLabel('Nuovo'), findsNothing);

    // Tocar otra la añade (no la abre).
    await tester.tap(find.text("Idee per l'app"));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('2'), findsOneWidget);

    // Borrar las dos (con confirmación) y deshacer.
    await tester.tap(find.byTooltip('Elimina'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Elimina').last);
    // Hasta que el diálogo acaba de irse (tapa la semántica de lo de debajo).
    await tester.pumpAndSettle();
    expect(store.objects.length, before - 2);
    expect(find.text('Obiettivi 2027'), findsNothing);
    expect(find.bySemanticsLabel('Nuovo'), findsOneWidget);

    await tester.tap(find.text('Annulla'));
    await tester.pump(const Duration(milliseconds: 600));
    expect(store.objects.length, before);
    expect(find.text('Obiettivi 2027'), findsOneWidget);
  });

  testWidgets('arrastrar una nota empuja a las demás y al soltar se guarda', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    List<String> order() => (store.objects.toList()..sort(Notes.compareObjs))
        .map((o) => o.title)
        .toList();
    final before = order();
    final from = tester.getCenter(find.text('Obiettivi 2027'));
    final to = tester.getCenter(find.text("Idee per l'app"));

    final g = await tester.startGesture(from);
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 100));
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(from, to, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pump(const Duration(milliseconds: 300));
    // Antes de soltar: la lista ya se ha reacomodado (la otra nota se apartó)
    // pero aún no se ha guardado nada.
    expect(order(), before);
    expect(
      tester.getCenter(find.text("Idee per l'app").first),
      isNot(to),
      reason: 'la nota de destino se aparta mientras se arrastra',
    );
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));

    final after = order();
    expect(after, isNot(before));
    final iO = after.indexOf('Obiettivi 2027');
    final iF = after.indexOf("Idee per l'app");
    expect((iO - iF).abs(), 1, reason: 'queda junto a la nota de destino');
    // Y sigue seleccionada (mantener pulsado también selecciona).
    expect(find.text('1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1)); // guardado diferido
  });
}
