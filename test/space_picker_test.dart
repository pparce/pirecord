import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/ui/shell.dart';
import 'package:pnote/ui/side_menu.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  testWidgets('el selector de espacio dice dónde estás y permite cambiarlo', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    final space = store.spaces.first;
    final name = space['name'] as String;
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.bySemanticsLabel(RegExp('^Spazio: Tutti')), findsOneWidget);
    await tester.tap(find.bySemanticsLabel(RegExp('^Spazio: Tutti')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(name).last);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('^Spazio: $name')), findsOneWidget);

    // Solo se ven las notas de ese espacio.
    final otras = store.objects.where((o) => o.space != space.id).toList();
    if (otras.isNotEmpty) expect(find.text(otras.first.title), findsNothing);

    // En la barra no está Spazi: está el menú, y en el menú, Impostazioni.
    expect(find.bySemanticsLabel('Spazi'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Menu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Impostazioni').hitTestable());
    await tester.pumpAndSettle();
    expect(SideMenu.open.value, isFalse);
    expect(find.text('Impostazioni').hitTestable(), findsWidgets);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('el menú de un espacio permite compartirlo (no el principal)', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    store.put('space-famiglia', {'type': 'space', 'name': 'Famiglia'});
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    Future<void> menuOf(String name) async {
      await tester.tap(find.bySemanticsLabel(RegExp('^Spazio: ')));
      await tester.pumpAndSettle();
      final row = find.ancestor(
        of: find.text(name).last,
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(
          of: row,
          matching: find.byTooltip('Rinomina, duplica, elimina'),
        ),
      );
      await tester.pumpAndSettle();
    }

    await menuOf('Famiglia');
    expect(find.text('Condividi lo spazio'), findsOneWidget);
    await tester.tap(find.text('Condividi lo spazio'));
    await tester.pumpAndSettle();
    expect(find.text('Condividi «Famiglia»'), findsOneWidget);
    expect(find.text('Condividi con un QR o un link'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();

    await menuOf(store.spaceName(defaultSpaceId));
    expect(find.text('Condividi lo spazio'), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
}
