import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/ui/home_filters.dart';
import 'package:pnote/ui/object_screen.dart';
import 'package:pnote/ui/settings_screen.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;

/// PNG de 1×1 para las pruebas de imágenes.
final _png = base64Encode(
  base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  ),
);

void main() {
  setUp(() {
    // «Salir de la app» en la prueba: se apunta y nada más.
    exits = 0;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'SystemNavigator.pop') exits++;
          return null;
        });
  });

  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
  }

  Future<void> back(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('Obiettivi: crear uno desde la pestaña y darlo por alcanzado', (
    tester,
  ) async {
    await open(tester);
    expect(find.bySemanticsLabel(RegExp('^Diario')), findsNothing);
    await tester.tap(find.bySemanticsLabel(RegExp('^Obiettivi\$')).first);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Nuovo obiettivo').hitTestable());
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Correre 10 km');
    await tester.tap(find.text('Scegli una data'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Crea'));
    await tester.pumpAndSettle();
    expect(find.byType(ObjectScreen), findsOneWidget);
    expect(find.textContaining('Scade oggi'), findsWidgets);
    await back(tester);
    await tester.pumpAndSettle();
    expect(find.text('Correre 10 km').hitTestable(), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Raggiunto').hitTestable());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('RAGGIUNTI · 1'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('campo para copiar: el botón deja el texto en el portapapeles', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.nota, title: 'Banca');
    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Aggiungi'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Da copiare'));
    await tester.pumpAndSettle();
    final b = store.blocksOf(o.id).single;
    expect(b.kind, BlockKind.copy);
    // Se copia lo recién escrito, aunque no se haya guardado todavía.
    await tester.enterText(
      find.byKey(ValueKey('copy-${b.id}')),
      'it60 X054 2811',
    );
    await tester.tap(find.byTooltip('Copia'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(copied, 'it60 X054 2811');
    expect(find.text('Copiato'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Progetto desde el «+»: nombre, tipo y una task dentro', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Nuovo'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Progetto').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.enterText(find.byType(TextField).last, 'Orto');
    await tester.tap(find.text('Casa').hitTestable());
    await tester.pump();
    await tester.tap(find.text('Crea'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ObjectScreen), findsOneWidget);
    expect(find.text('In corso'), findsOneWidget);
    expect(find.text('Nessun passo'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('NEL PROGETTO'),
      200,
      scrollable: find
          .ancestor(
            of: find.text('Avanzamento'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('Collega esistente'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Condivisa desde el «+»: primero tu nombre, luego la cámara', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Nuovo'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Condivisa').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    // Con el nombre de fábrica, antes de escanear se pregunta el tuyo.
    expect(find.text('Come ti chiami?'), findsOneWidget);
    expect(find.text('Nota condivisa'), findsNothing);
    await tester.tap(find.text('Annulla'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Come ti chiami?'), findsNothing);
    expect(find.text('Inquadra il codice'), findsNothing);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('selección de varias: Condividi las comparte juntas', (
    tester,
  ) async {
    await open(tester);
    await tester.longPress(find.text('Obiettivi 2027'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Flutter · sync').first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('2'), findsOneWidget);
    await tester.tap(find.byTooltip('Condividi'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Condividi 2 note'), findsOneWidget);
    expect(find.text('Condividi con un QR o un link'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('Abitudine desde el «+»: días, hoy y serie', (tester) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel('Nuovo'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Abitudine').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ObjectScreen), findsOneWidget);
    expect(find.text('Giorni'), findsOneWidget);
    expect(find.text('Da fare'), findsOneWidget);
    await tester.tap(find.text('Da fare'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Fatto'), findsOneWidget);
    expect(find.textContaining('1 giorno'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('atrás: a Home desde otra pestaña y dos veces para salir', (
    tester,
  ) async {
    await open(tester);
    await tester.tap(find.bySemanticsLabel(RegExp('^Calendario')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Calendario').hitTestable(), findsOneWidget);

    await back(tester);
    expect(
      find.byKey(const ValueKey('home-logo')).hitTestable(),
      findsOneWidget,
    );
    expect(exits, 0);

    await back(tester);
    expect(find.text('Premi di nuovo indietro per uscire'), findsOneWidget);
    expect(exits, 0);
    await back(tester);
    expect(exits, 1);
    await tester.pump(const Duration(seconds: 3));
  });

  testWidgets('escritorio: notas e Impostazioni se abren en una ventana', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.text('Obiettivi 2027'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final note = find.byType(ObjectScreen);
    expect(note, findsOneWidget);
    // Centrada, más ancha que un móvil y sin ocupar toda la ventana.
    final card = tester.getRect(note);
    expect(card.center.dx, closeTo(700, 1));
    expect(card.center.dy, closeTo(450, 1));
    expect(card.width, greaterThanOrEqualTo(DetailPane.minCardWidth - 1));
    expect(card.width, lessThan(1400 - 40));
    expect(card.height, lessThan(900));
    expect(find.byTooltip('Espandi'), findsNothing);

    // Atrás la cierra.
    await back(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(note, findsNothing);

    // Impostazioni: las secciones se abren dentro de la misma ventana.
    DetailPane.instance.value = DetailPane.settings;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    final settings = find.byType(SettingsScreen);
    expect(settings, findsOneWidget);
    final box = tester.getRect(settings);
    await tester.tap(find.text('Sicurezza'));
    await tester.pumpAndSettle();
    final page = find.byType(SettingsGroupScreen);
    expect(page, findsOneWidget);
    expect(tester.getRect(page), box);

    // Atrás: primero vuelve a la portada de Impostazioni, luego cierra.
    await back(tester);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(settings.hitTestable(), findsOneWidget);
    await back(tester);
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
    expect(exits, 0);
  });

  testWidgets('escritorio: los filtros de Home se abren en la ventana', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    final page = find.byType(HomeFiltersScreen);
    await tester.tap(find.byTooltip('Gestisci i filtri'));
    await tester.pumpAndSettle();
    expect(page, findsOneWidget);
    final card = tester.getRect(page);
    expect(card.center.dx, closeTo(700, 1));
    expect(card.width, lessThan(1400 - 40));
    expect(card.height, lessThan(900));
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(page, findsNothing);

    // Atrás y pulsar fuera también la cierran.
    await tester.tap(find.byTooltip('Gestisci i filtri'));
    await tester.pumpAndSettle();
    await back(tester);
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    await tester.tap(find.byTooltip('Gestisci i filtri'));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(20, 450));
    await tester.pumpAndSettle();
    expect(page, findsNothing);
    expect(exits, 0);
  });

  testWidgets('atrás con notas seleccionadas solo quita la selección', (
    tester,
  ) async {
    await open(tester);
    await tester.longPress(find.text('Obiettivi 2027'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('1'), findsOneWidget);
    await back(tester);
    expect(find.text('1'), findsNothing);
    expect(find.text('Premi di nuovo indietro per uscire'), findsNothing);
    expect(exits, 0);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('compartir: en la selección y en el «⋯» de la nota', (
    tester,
  ) async {
    await open(tester);
    await tester.longPress(find.text('Obiettivi 2027'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('Condividi'), findsOneWidget);
    await tester.tap(find.byTooltip('Condividi'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Condividi con un QR o un link'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('compartir: en el «⋯» de dentro de la nota', (tester) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final o = app.store!.createObj(Kind.nota, title: 'Regali');
    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Altro'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Condividi con…'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('categorías varias y tags usados en las propiedades de la nota', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    final otra = store.createObj(Kind.nota, title: 'Palestra');
    store.updateObj(otra.id, {
      'tags': ['sport'],
    });
    final o = store.createObj(Kind.nota, title: 'Trasloco');
    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pump(const Duration(milliseconds: 300));

    // Categorie: se marcan varias en la lista.
    expect(find.text('Categorie'), findsOneWidget);
    await tester.tap(find.text('+ categoria'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Lavoro'));
    await tester.tap(find.widgetWithText(CheckboxListTile, 'Casa'));
    await tester.pump();
    await tester.tap(find.text('Fatto'));
    await tester.pumpAndSettle();
    expect(store.obj(o.id)!.categories.map(store.categoryName), [
      'Lavoro',
      'Casa',
    ]);
    expect(find.text('Lavoro'), findsOneWidget);
    expect(find.text('Casa'), findsOneWidget);

    // Tag: el que ya se usa en otra nota se elige de la lista.
    await tester.tap(find.text('+ tag'));
    await tester.pumpAndSettle();
    expect(find.text('Usati prima'), findsOneWidget);
    await tester.tap(find.text('sport'));
    await tester.pumpAndSettle();
    expect(store.obj(o.id)!.tags, ['sport']);
  });

  testWidgets('el «+» añade bloques y las imágenes van en galería', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, note, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.nota, title: 'Viaggio');
    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pump(const Duration(milliseconds: 300));

    // El «+» junto al micrófono abre la cuadrícula; se elige y se cierra.
    Future<void> add(String label) async {
      await tester.tap(find.byTooltip('Aggiungi'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await add('Checklist');
    expect(store.blocksOf(o.id).single.kind, BlockKind.checklist);

    await add('Testo');
    expect(store.blocksOf(o.id).last.kind, BlockKind.text);
    // El texto nuevo se abre con el teclado.
    expect(tester.testTextInput.isVisible, isTrue);

    for (var i = 0; i < 3; i++) {
      store.addBlock(o.id, BlockKind.image, data: {'image': _png});
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(ImageGallery), findsOneWidget);
    await tester.tap(find.byType(Image).first);
    await tester.pumpAndSettle();
    expect(find.text('1 / 3'), findsOneWidget);
    expect(note, isNotEmpty);
    await tester.pump(const Duration(seconds: 1));
  });
}

int exits = 0;
