import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/security/device_auth.dart';
import 'package:pnote/sync/share_service.dart';
import 'package:pnote/ui/cards.dart';
import 'package:pnote/ui/note_lock.dart';
import 'package:pnote/ui/object_screen.dart';
import 'package:pnote/ui/scope.dart';
import 'package:pnote/ui/theme.dart';
import 'package:pnote/ui/unlock_password.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  testWidgets('nota protetta: tarjeta difuminada con el ojo, sin el texto', (
    tester,
  ) async {
    final (app, _, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.nota, title: 'Conto in banca');
    final b = store.addBlock(o.id, BlockKind.text);
    store.updateBlock(b.id, {'text': 'IBAN segreto'});
    store.updateObj(o.id, {'locked': true});
    expect(store.obj(o.id)!.locked, isTrue);

    var opened = 0;
    await tester.pumpWidget(
      frame(
        app,
        Scaffold(
          body: ObjCard(
            store: store,
            obj: store.obj(o.id)!,
            onOpen: () => opened++,
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(LockedCard), findsOneWidget);
    expect(find.text('Conto in banca'), findsOneWidget);
    expect(find.byKey(const ValueKey('locked-eye')), findsOneWidget);
    expect(find.byType(ImageFiltered), findsOneWidget);
    // El texto está, pero debajo del difuminado y fuera de la accesibilidad.
    expect(find.bySemanticsLabel('IBAN segreto'), findsNothing);
    await tester.tap(find.byType(LockedCard));
    expect(opened, 1);
    await tester.pump(const Duration(seconds: 5));
  });

  test('la protección es de cada uno: no viaja al compartir', () {
    expect(ShareService.localFields, contains('locked'));
  });

  testWidgets('categoría y widget protegidos tapan sus notas', (tester) async {
    final (app, _, _) = await demo();
    final store = app.store!;
    final cat = store.createCategory('Banca');
    final conto = store.createObj(Kind.nota, title: 'Conto');
    store.setCategories(conto.id, [cat]);
    final netflix = store.createObj(Kind.pagamento, title: 'Netflix');
    final libre = store.createObj(Kind.nota, title: 'Libera');
    final w = store.createObj(Kind.widget, title: 'Abbonamenti');
    store.updateObj(w.id, {'source': Kind.pagamento});
    expect(store.runWidget(store.obj(w.id)!).map((o) => o.id), [netflix.id]);

    NoteLock.relock();
    bool hidden(Obj o) => NoteLock.hidden(store, store.obj(o.id)!);
    expect(hidden(conto), isFalse);

    store.setCategoryLocked(cat, true);
    store.updateObj(w.id, {'locked': true});
    expect(store.lockReasons(store.obj(conto.id)!), ['cat:$cat']);
    expect(store.lockReasons(store.obj(netflix.id)!), ['widget:${w.id}']);
    expect(hidden(conto), isTrue);
    expect(hidden(netflix), isTrue);
    expect(hidden(w), isTrue);
    expect(hidden(libre), isFalse);

    // Destapar la categoría destapa todas sus notas, no las del widget.
    NoteLock.session.value = {'cat:$cat'};
    expect(hidden(conto), isFalse);
    expect(hidden(netflix), isTrue);
    // Destapar el widget destapa las notas que muestra.
    NoteLock.session.value = {'cat:$cat', 'widget:${w.id}'};
    expect(hidden(netflix), isFalse);
    expect(hidden(w), isFalse);
    NoteLock.relock();
    expect(hidden(netflix), isTrue);
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('«Blocca ora» y salir de la app vuelven a tapar; la nota abierta '
      'se cubre', (tester) async {
    final (app, _, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.nota, title: 'Diario segreto');
    store.updateObj(o.id, {'locked': true});
    NoteLock.session.value = {'obj:${o.id}'};
    expect(NoteLock.isOpen(store, store.obj(o.id)!), isTrue);

    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(LockedCover), findsNothing);

    // «Blocca ora»: tapada otra vez, también la que está abierta.
    NoteLock.lockNow(store, [store.obj(o.id)!]);
    await tester.pump();
    expect(NoteLock.hidden(store, store.obj(o.id)!), isTrue);
    expect(find.byType(LockedCover), findsOneWidget);
    expect(find.text('Sblocca'), findsOneWidget);

    // Desbloqueada de nuevo y la app pasa a segundo plano: se tapa sola.
    NoteLock.session.value = {'obj:${o.id}'};
    await tester.pump();
    expect(find.byType(LockedCover), findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(NoteLock.session.value, isEmpty);
    expect(find.byType(LockedCover), findsOneWidget);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 5));
  });

  group('ordenador sin huella (Linux)', () {
    setUp(() {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      FlutterSecureStorage.setMockInitialValues({});
      UnlockPassword.install();
      DeviceAuth.iterations = 10;
      NoteLock.relock();
    });
    tearDown(() {
      debugDefaultTargetPlatformOverride = null;
      DeviceAuth.askPassword = null;
      NoteLock.relock();
    });

    Future<void> settle(WidgetTester tester) async {
      // La derivada de la contraseña se calcula de verdad.
      for (var i = 0; i < 100; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 100));
        if (i > 3 && find.text('Un momento…').evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();
    }

    testWidgets('lo protegido no se abre sin contraseña', (tester) async {
      final (app, _, _) = await demo(hub: false);
      app.deviceLock = true;
      final store = app.store!;
      final o = store.createObj(Kind.nota, title: 'Conto');
      store.updateObj(o.id, {'locked': true});
      await tester.pumpWidget(
        AppScope(
          state: app,
          child: MaterialApp(
            navigatorKey: UnlockPassword.navigator,
            theme: buildTheme(),
            home: const Scaffold(body: SizedBox()),
          ),
        ),
      );
      final context = tester.element(find.byType(Scaffold));
      Future<bool> unlock() => NoteLock.unlock(context, store.obj(o.id)!);

      // Sin contraseña creada: pide crearla, y si se cancela no se abre.
      var r = unlock();
      await settle(tester);
      expect(find.text('Crea una password di sblocco'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(await r, isFalse);
      expect(NoteLock.hidden(store, store.obj(o.id)!), isTrue);

      // Se crea.
      r = unlock();
      await settle(tester);
      await tester.enterText(find.byType(TextField).first, 'girasole');
      await tester.enterText(find.byType(TextField).last, 'girasole');
      await tester.tap(find.text('Salva'));
      await settle(tester);
      expect(await r, isTrue);

      // Tapada otra vez: la mala no abre; la buena, sí.
      NoteLock.relock();
      r = unlock();
      await settle(tester);
      await tester.enterText(find.byType(TextField), 'sbagliata');
      await tester.tap(find.text('Sblocca'));
      await settle(tester);
      expect(find.text('Password errata.'), findsOneWidget);
      expect(NoteLock.hidden(store, store.obj(o.id)!), isTrue);
      await tester.enterText(find.byType(TextField), 'girasole');
      await tester.tap(find.text('Sblocca'));
      await settle(tester);
      expect(await r, isTrue);
      expect(NoteLock.hidden(store, store.obj(o.id)!), isFalse);

      // «Blocca ora»: abrir la app también la pide.
      await DeviceAuth.forget();
      final open = DeviceAuth.unlock('Sblocca le tue note');
      await settle(tester);
      expect(find.text('Sblocca le tue note'), findsOneWidget);
      await tester.tap(find.text('Annulla'));
      await tester.pumpAndSettle();
      expect(await open, isFalse);
      debugDefaultTargetPlatformOverride = null;
      await tester.pump(const Duration(seconds: 5));
    });
  });
}
