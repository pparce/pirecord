import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/ui/object_screen.dart';

import 'screens/screens_test.dart' show demo, frame;

/// El campo de texto que tiene el foco ahora mismo.
EditableText? _focused(WidgetTester tester) => tester
    .widgetList<EditableText>(find.byType(EditableText))
    .where((e) => e.focusNode.hasFocus)
    .firstOrNull;

void main() {
  testWidgets(
    '«siguiente» en una lista: elemento nuevo debajo y con el cursor',
    (tester) async {
      final (app, _, _) = await demo();
      final store = app.store!;
      final o = store.createObj(Kind.lista, title: 'Spesa');
      final b = store.addBlock(o.id, BlockKind.checklist);
      List<CheckItem> items() => Block(store.get(b.id)!).items;
      store.updateBlock(b.id, {
        'items': [
          const CheckItem('Pane').toJson(),
          const CheckItem('Latte').toJson(),
          const CheckItem('Uova', done: true).toJson(),
        ],
      });

      await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
      await tester.pumpAndSettle();

      // En «Pane»: «siguiente» crea uno vacío justo debajo y el cursor va ahí,
      // no a «Latte» ni a las completadas.
      await tester.tap(find.text('Pane'));
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(items().map((e) => e.text), ['Pane', '', 'Latte', 'Uova']);
      expect(_focused(tester)?.controller.text, '');

      await tester.enterText(
        find.byType(EditableText).at(_indexOfFocused(tester)),
        'Burro',
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(items().map((e) => e.text), ['Pane', 'Burro', 'Latte', 'Uova']);

      // «Siguiente» en un elemento vacío acaba la lista: sin foco.
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      final focusedNow = _focused(tester);
      expect(focusedNow?.controller.text, '');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(_focused(tester), isNull);
      expect(items().length, 5);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('al seguir escribiendo, el elemento nuevo se ve sobre la barra', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.lista, title: 'Lunga');
    final b = store.addBlock(o.id, BlockKind.checklist);
    store.updateBlock(b.id, {
      'items': [for (var i = 0; i < 30; i++) CheckItem('Cosa $i').toJson()],
    });
    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('Cosa 29'),
      200,
      scrollable: find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    // Un poco más arriba: al final, detrás de la barra de abajo, no se puede tocar.
    await tester.drag(find.text('Cosa 25'), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cosa 29'));
    await tester.pumpAndSettle();
    for (var k = 0; k < 3; k++) {
      final f = _focused(tester)!;
      tester.testTextInput.enterText('Nuova $k');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pumpAndSettle();
      expect(identical(_focused(tester), f), isFalse);
    }
    // El campo con el cursor queda entero por encima de la barra de abajo (76 px).
    final focused = find.byWidget(_focused(tester)!);
    expect(tester.getRect(focused).bottom, lessThanOrEqualTo(700 - 76));
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('la X sale con el cursor y borra sin mover lo escrito a otro', (
    tester,
  ) async {
    final (app, _, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.lista, title: 'Spesa');
    final b = store.addBlock(o.id, BlockKind.checklist);
    List<CheckItem> items() => Block(store.get(b.id)!).items;
    store.updateBlock(b.id, {
      'items': [
        const CheckItem('Pane').toJson(),
        const CheckItem('Latte').toJson(),
        const CheckItem('Uova').toJson(),
      ],
    });
    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pumpAndSettle();
    final x = find.bySemanticsLabel('Elimina elemento');
    expect(x, findsNothing); // con texto y sin cursor, no hay X

    await tester.tap(find.text('Latte'));
    await tester.pump();
    expect(x, findsOneWidget);

    // Algo escrito que aún no se ha guardado (antes del retardo) y borrar.
    tester.testTextInput.enterText('Latte di soia');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(x);
    await tester.pumpAndSettle();
    expect(items().map((e) => e.text), ['Pane', 'Uova']);
    // El cursor sube al de encima, con el teclado abierto.
    expect(_focused(tester)?.controller.text, 'Pane');
    await tester.pump(const Duration(seconds: 5));
  });
}

int _indexOfFocused(WidgetTester tester) => tester
    .widgetList<EditableText>(find.byType(EditableText))
    .toList()
    .indexWhere((e) => e.focusNode.hasFocus);
