// Captura las pantallas principales a 390×844 con la fuente real, para revisarlas
// contra el diseño:  flutter test test/screens --update-goldens
@Tags(['screens'])
library;

import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/app_state.dart';
import 'package:pnote/data/ghosts.dart';
import 'package:pnote/data/goals.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/sync/secure_channel.dart';
import 'package:pnote/sync/sync_service.dart';
import 'package:pnote/ui/ghost_ui.dart';
import 'package:pnote/ui/object_screen.dart';
import 'package:pnote/ui/scope.dart';
import 'package:pnote/ui/settings_screen.dart';
import 'package:pnote/ui/voice_screen.dart';
import 'package:pnote/ui/shell.dart';
import 'package:pnote/ui/side_menu.dart';
import 'package:pnote/ui/theme.dart';
import 'package:pnote/ui/unlock_password.dart';
import 'package:pnote/ui/widget_screen.dart';

Future<void> loadFonts() async {
  final inter = FontLoader('Inter');
  for (final w in ['Regular', 'Medium', 'SemiBold']) {
    inter.addFont(rootBundle.load('assets/fonts/Inter-$w.ttf'));
  }
  await inter.load();
}

String day(int add) {
  final d = DateTime.now().add(Duration(days: add));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

Future<(AppState, String note, String widgetId)> demo({bool hub = true}) async {
  final s = Store.memory('demo')..ensureDefaults();
  if (!hub) {
    // Escritorio enlazado con un móvil (que ahora no está).
    s.meta['peers'] = {
      'phone': Peer(
        id: 'phone',
        name: 'Pixel di Peter',
        platform: 'android',
        publicKey: base64Encode(List.filled(32, 7)),
      ).toJson(),
    };
  }
  final app = AppState()
    ..store = s
    ..sync = SyncService(
      s,
      await Identity.fromSeed(
        id: 'demo',
        name: hub ? 'Telefono' : 'Mac',
        platform: hub ? 'android' : 'macos',
        seed: List.filled(32, 1),
      ),
      isHub: hub,
      listen: false,
    )
    ..phase = Phase.ready;

  final flutter = s.createObj(Kind.nota, title: 'Flutter · sync');
  s.addBlock(
    flutter.id,
    BlockKind.text,
    data: {'text': 'Provare CRDT con due dispositivi in rete locale.'},
  );
  final tab = s.createObj(Kind.tabella, title: 'Allenamento');
  s.addBlock(
    tab.id,
    BlockKind.table,
    data: {
      'rows': [
        ['Giorno', 'Km', 'Min'],
        ['Lun', '5', '31'],
        ['Mer', '8', '52'],
      ],
    },
  );
  s.createObj(Kind.immagine, title: 'Scontrino farmacia');
  final spesa = s.createObj(Kind.lista, title: 'Spesa');
  s.addBlock(
    spesa.id,
    BlockKind.checklist,
    data: {
      'items': [
        const CheckItem('Latte').toJson(),
        const CheckItem('Uova').toJson(),
        const CheckItem('Pane', done: true).toJson(),
      ],
    },
  );
  final idee = s.createObj(Kind.nota, title: "Idee per l'app");
  final lavoro = s.createCategory('Lavoro');
  s.createCategory('Casa');
  s
    ..setPinned(idee.id, true)
    ..setCategory(idee.id, lavoro);
  s.addBlock(
    idee.id,
    BlockKind.text,
    data: {
      'text': 'Il pulsante vocale sta al centro. Tutto il resto è dati che posso modificare.',
    },
  );
  for (final (t, p, done) in [
    ('Chiamare Marco', 2, false),
    ('Rivedere il design', 1, false),
    ('Pagare bolletta', 0, false),
    ('Comprare scarpe', 1, true),
    ('Prenotare visita', 1, true),
  ]) {
    s.createObj(
      Kind.task,
      title: t,
      extra: {'priority': p, 'done': done, 'due': day(0)},
    );
  }
  final w = s.createObj(
    Kind.widget,
    title: 'Da fare oggi',
    extra: {
      'source': Kind.task,
      'filters': [const WidgetFilter('due', 'before', 'domani').toJson()],
      'sort': 'priority',
      'view': 'count',
    },
  );

  final note = s.createObj(
    Kind.nota,
    title: 'Allenamento settimana',
    extra: {
      'tags': ['sport'],
      'link': s.createObj(Kind.nota, title: 'Obiettivi 2027').id,
    },
  );
  s.addBlock(
    note.id,
    BlockKind.text,
    data: {
      'text':
          'Tre uscite a settimana. Aumentare i chilometri del dieci per cento.',
    },
  );
  s.addBlock(
    note.id,
    BlockKind.table,
    data: {
      'rows': [
        ['Giorno', 'Km', 'Minuti'],
        ['Lunedì', '5', '31'],
        ['Mercoledì', '8', '52'],
        ['Sabato', '12', '78'],
      ],
    },
  );
  s.addBlock(
    note.id,
    BlockKind.checklist,
    data: {
      'items': [
        const CheckItem('Comprare scarpe nuove', done: true).toJson(),
        const CheckItem('Prenotare visita sportiva').toJson(),
      ],
    },
  );
  return (app, note.id, w.id);
}

Widget frame(AppState app, Widget child) => AppScope(
  state: app,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: buildTheme(),
    home: child,
  ),
);

void main() {
  setUpAll(loadFonts);
  // Capturas sin el aviso de «Intelligenza locale» (ya contestado: no).
  setUp(() => SharedPreferences.setMockInitialValues({'ai.model': 'off'}));

  Future<void> shot(
    WidgetTester tester,
    Widget w,
    String name, {
    Future<void> Function()? act,
  }) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    // Como un iPhone: barra de estado y la del gesto de inicio.
    tester.view.padding = const FakeViewPadding(top: 47 * 2, bottom: 34 * 2);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(w);
    await tester.pump(const Duration(milliseconds: 300));
    if (act != null) await act();
    await tester.pump(const Duration(milliseconds: 300));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/$name.png'),
    );
  }

  testWidgets('home', (tester) async {
    final (app, _, _) = await demo();
    await shot(tester, frame(app, const Shell()), 'home');
  });

  testWidgets('home_menu', (tester) async {
    final (app, _, _) = await demo();
    addTearDown(SideMenu.close);
    await shot(
      tester,
      frame(app, const Shell()),
      'home_menu',
      act: () async {
        await tester.tap(find.bySemanticsLabel('Menu'));
        await tester.pump(const Duration(milliseconds: 500));
      },
    );
  });

  testWidgets('home_selezione', (tester) async {
    final (app, _, _) = await demo();
    await shot(
      tester,
      frame(app, const Shell()),
      'home_selezione',
      act: () async {
        await tester.longPress(find.text('Obiettivi 2027'));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.tap(find.text("Idee per l'app"));
      },
    );
  });

  testWidgets('home_ancho', (tester) async {
    final (app, _, _) = await demo();
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_ancho.png'),
    );
  });

  testWidgets('nota', (tester) async {
    final (app, note, _) = await demo();
    await shot(
      tester,
      frame(app, ObjectScreen(id: note)),
      'nota',
      act: () async {
        await tester.enterText(find.byType(TextField).last, '/');
      },
    );
  });

  testWidgets('widget', (tester) async {
    final (app, _, _) = await demo();
    await shot(tester, frame(app, const WidgetEditorScreen()), 'widget');
  });

  testWidgets('voce', (tester) async {
    final (app, _, _) = await demo();
    await shot(
      tester,
      frame(app, const VoiceScreen()),
      'voce',
      act: () async {
        await tester.enterText(
          find.byType(TextField),
          'Aggiungi latte e uova alla lista della spesa',
        );
      },
    );
  });

  Future<void> calendar(WidgetTester tester, String name, String view) async {
    final (app, _, _) = await demo();
    final s = app.store!;
    final now = DateTime.now();
    DateTime at(int dd, int h, [int m = 0]) =>
        DateTime(now.year, now.month, now.day + dd, h, m);
    void ev(String t, DateTime a, DateTime b, {String repeat = 'none'}) =>
        s.createObj(
          Kind.evento,
          title: t,
          extra: {
            'start': formatLocal(a),
            'end': formatLocal(b),
            'allDay': false,
            'repeat': repeat,
          },
        );
    ev('Dentista', at(0, 10), at(0, 11));
    ev('Call con Marco', at(0, 10, 30), at(0, 11, 30));
    ev('Palestra', at(1, 18), at(1, 19, 30), repeat: Repeat.weekly);
    ev('Cena da Anna', at(2, 20), at(2, 22, 30));
    s.createObj(
      Kind.evento,
      title: 'Ferie',
      extra: {
        'start': formatLocal(at(4, 0), time: false),
        'end': formatLocal(at(6, 0), time: false),
        'allDay': true,
        'repeat': 'none',
      },
    );
    s.createObj(
      Kind.task,
      title: 'Pagare bolletta',
      extra: {'due': formatLocal(at(0, 0), time: false), 'done': false},
    );
    await shot(
      tester,
      frame(app, const Shell()),
      name,
      act: () async {
        await tester.tap(find.bySemanticsLabel(RegExp('^Calendario')));
        await tester.pump(const Duration(milliseconds: 300));
        if (view != 'Mese') {
          await tester.tap(find.text(view));
          await tester.pump(const Duration(milliseconds: 300));
        }
      },
    );
  }

  testWidgets('calendario_mese', (t) => calendar(t, 'calendario_mese', 'Mese'));
  testWidgets(
    'calendario_settimana',
    (t) => calendar(t, 'calendario_settimana', 'Settimana'),
  );
  testWidgets(
    'calendario_agenda',
    (t) => calendar(t, 'calendario_agenda', 'Agenda'),
  );

  testWidgets('home_escritorio', (tester) async {
    final (app, _, _) = await demo(hub: false);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await app.sync!.start();
    // Escrita aquí con el móvil apagado: aún no la tiene.
    app.store!.createObj(Kind.nota, title: 'Scritta sul Mac');
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_escritorio.png'),
    );
    await app.sync!.stop();
  });

  testWidgets('escritorio_nota', (tester) async {
    final (app, _, _) = await demo(hub: false);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    // Ventana ancha: la nota se abre en una ventana centrada sobre la lista.
    await tester.tap(find.text("Idee per l'app"));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.byKey(const ValueKey('home-logo')), findsOneWidget);
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escritorio_nota.png'),
    );
  });

  testWidgets('escritorio_widget', (tester) async {
    final (app, _, _) = await demo(hub: false);
    final w = app.store!.createObj(Kind.widget, title: 'Da fare oggi');
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    addTearDown(DetailPane.instance.close);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    // Como una nota: en la ventana centrada, con su misma maqueta.
    DetailPane.instance.value = w.id;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escritorio_widget.png'),
    );
  });

  for (final id in ['grafite', 'tokyo-night', 'gruvbox', 'rose-pine']) {
    testWidgets('tema_$id', (tester) async {
      C.palette = Palette.byId(id);
      addTearDown(() => C.palette = Palette.pirecord);
      final (app, _, _) = await demo();
      await shot(tester, frame(app, const Shell()), 'tema_$id');
    });
  }

  testWidgets('aspetto', (tester) async {
    final (app, _, _) = await demo();
    await shot(
      tester,
      frame(app, const SettingsGroupScreen('Aspetto')),
      'aspetto',
    );
  });

  testWidgets('cartella', (tester) async {
    final (app, _, _) = await demo(hub: false);
    final store = app.store!;
    final f = store.createObj(Kind.cartella, title: 'Documenti');
    for (final t in ["Idee per l'app", 'Obiettivi 2027', 'Spesa']) {
      store.setFolder(store.objects.firstWhere((o) => o.title == t).id, f.id);
    }
    final cat = store.categories.first.id;
    store.setCategoryLocked(cat, true);
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/cartella_home.png'),
    );
    await tester.tap(find.text('Documenti'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/cartella_aperta.png'),
    );
  });

  testWidgets('home_protetta', (tester) async {
    final (app, _, _) = await demo(hub: false);
    final store = app.store!;
    final idee = store.objects.firstWhere((o) => o.title == "Idee per l'app");
    store.updateObj(idee.id, {'locked': true});
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/home_protetta.png'),
    );
  });

  testWidgets('nota_proprieta', (tester) async {
    final (app, _, _) = await demo(hub: false);
    final store = app.store!;
    final o = store.createObj(Kind.nota, title: 'Trasloco');
    store.setCategories(o.id, [for (final c in store.categories) c.id]);
    store.updateObj(o.id, {
      'tags': ['casa', 'scatole'],
    });
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/nota_proprieta.png'),
    );
  });

  testWidgets('escritorio_impostazioni', (tester) async {
    final (app, _, _) = await demo(hub: false);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    // Una sección de Impostazioni, dentro de la misma ventana.
    DetailPane.instance.value = DetailPane.settings;
    await tester.pump(const Duration(milliseconds: 600));
    await tester.tap(find.text('Intelligenza'));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escritorio_impostazioni.png'),
    );
  });

  testWidgets('escritorio_filtri', (tester) async {
    final (app, _, _) = await demo(hub: false);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    addTearDown(DetailPane.instance.close);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    DetailPane.instance.value = DetailPane.filters;
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escritorio_filtri.png'),
    );
  });

  void demoGhosts(Store store) {
    final me = store.sendGhostText('IT60 X054 2811 1010', device: 'Telefono');
    store.put(me, {'at': 1});
    final other = store.sendGhostText(
      'https://github.com/flutter/flutter/releases',
      device: 'PC Linux',
    );
    store.put(other, {'from': 'pc'});
  }

  testWidgets('fantasma', (tester) async {
    final (app, _, _) = await demo();
    demoGhosts(app.store!);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/fantasma.png'),
    );
  });

  testWidgets('escritorio_fantasma', (tester) async {
    final (app, _, _) = await demo(hub: false);
    demoGhosts(app.store!);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    unawaited(composeGhost(tester.element(find.byType(GhostStrip))));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escritorio_fantasma.png'),
    );
  });

  testWidgets('escritorio_password_sblocco', (tester) async {
    final (app, _, _) = await demo(hub: false);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding.zero;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));
    unawaited(UnlockPassword.create(tester.element(find.byType(HomePage))));
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/escritorio_password_sblocco.png'),
    );
  });

  /// Objetivos de ejemplo; devuelve el primero.
  Obj demoGoals(Store store) {
    final now = DateTime.now();
    DateTime day(int n) => DateTime(now.year, now.month, now.day + n);
    final run = store.createGoal(
      'Correre 10 km',
      deadline: day(40),
      alertDays: 7,
    );
    store.updateBlock(store.blocksOf(run.id).single.id, {
      'items': [
        const CheckItem('3 km senza fermarsi', done: true).toJson(),
        const CheckItem('5 km').toJson(),
        const CheckItem('Iscriversi alla gara').toJson(),
      ],
    });
    store.addBlock(
      run.id,
      BlockKind.copy,
      data: {'label': 'Codice iscrizione', 'text': 'RUN-2027-0481'},
    );
    store.createGoal('Rinnovare il passaporto', deadline: day(-3));
    final it = store.createGoal('Italiano B2');
    store.setGoalPaused(it.id, true);
    final ok = store.createGoal('Ordinare il garage');
    store.setGoalDone(ok.id, true);
    return run;
  }

  testWidgets('obiettivi', (tester) async {
    final (app, _, _) = await demo();
    demoGoals(app.store!);
    await shot(
      tester,
      frame(app, const Shell()),
      'obiettivi',
      act: () =>
          tester.tap(find.bySemanticsLabel(RegExp(r'^Obiettivi$')).first),
    );
  });

  testWidgets('obiettivo', (tester) async {
    final (app, _, _) = await demo();
    final o = demoGoals(app.store!);
    await shot(tester, frame(app, ObjectScreen(id: o.id)), 'obiettivo');
  });

  testWidgets('impostazioni', (tester) async {
    final (app, _, _) = await demo();
    await shot(tester, frame(app, const SettingsScreen()), 'impostazioni');
  });

  for (final (title, file) in [
    ('Dispositivi e sincronizzazione', 'impostazioni_dispositivi'),
    ('Condivisione', 'impostazioni_condivisione'),
    ('Intelligenza', 'impostazioni_intelligenza'),
    ('Dati e backup', 'impostazioni_dati'),
    ('Sicurezza', 'impostazioni_sicurezza'),
  ]) {
    testWidgets(file, (tester) async {
      final (app, _, _) = await demo();
      await shot(tester, frame(app, SettingsGroupScreen(title)), file);
    });
  }
}
