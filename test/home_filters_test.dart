import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/ui/home_filters.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  testWidgets('filtros de Home: elegir cuáles se ven y en qué orden', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    store.createObj(Kind.disegno, title: 'Schizzo');
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    // De serie: los de siempre, sin los nuevos.
    expect(find.text('Task'), findsOneWidget);
    expect(find.text('Disegni'), findsNothing);

    await tester.dragUntilVisible(
      find.byTooltip('Gestisci i filtri'),
      find.byType(ReorderableListView).first,
      const Offset(-150, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Gestisci i filtri'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeFiltersScreen), findsOneWidget);

    Finder switchOf(String label) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
      matching: find.byType(Switch),
    );
    // Se enciende «Disegni» y se apaga «Task» (que antes era fijo).
    await tester.tap(switchOf('Disegni'));
    await tester.pump();
    await tester.tap(switchOf('Task'));
    await tester.pump();
    expect(store.hiddenFilters(), isNot(contains('kind:${Kind.disegno}')));
    expect(store.hiddenFilters(), contains('task'));

    // Orden: «Disegni» arrastrado al principio.
    final handle = find.descendant(
      of: find
          .ancestor(of: find.text('Disegni'), matching: find.byType(Row))
          .first,
      matching: find.byType(ReorderableDragStartListener),
    );
    final g = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 20; i++) {
      await g.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(allHomeFilterIds(store).first, 'kind:${Kind.disegno}');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.dragUntilVisible(
      find.text('Tutto'),
      find.byType(ReorderableListView).first,
      const Offset(300, 0),
    );
    await tester.pumpAndSettle();
    expect(find.text('Task'), findsNothing);
    final pill = find.text('Disegni');
    expect(pill, findsOneWidget);
    // Justo después de «Tutto».
    expect(
      tester.getCenter(pill).dx,
      lessThan(tester.getCenter(find.text('Note')).dx),
    );
    await tester.tap(pill);
    await tester.pump();
    expect(find.text('Schizzo'), findsOneWidget);
    expect(find.text("Idee per l'app"), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
}
