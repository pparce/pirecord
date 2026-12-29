import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/ui/folder_ui.dart';
import 'package:pnote/ui/note_lock.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  test('carpetas: meter, sacar, borrar la carpeta', () {
    final s = Store.memory('a')..ensureDefaults();
    final casa = s.createObj(Kind.cartella, title: 'Casa');
    final a = s.createObj(Kind.nota, title: 'Bollette');
    final b = s.createObj(Kind.nota, title: 'Affitto');
    s
      ..setFolder(a.id, casa.id)
      ..setFolder(b.id, casa.id);
    expect(s.folderItems(casa.id).map((o) => o.title).toSet(), {
      'Bollette',
      'Affitto',
    });
    expect(s.liveFolder(s.obj(a.id)!), casa.id);
    // Una carpeta no entra en otra.
    final otra = s.createObj(Kind.cartella, title: 'Altro');
    s.setFolder(otra.id, casa.id);
    expect(s.obj(otra.id)!.folder, isNull);
    s.setFolder(b.id, null);
    expect(s.folderItems(casa.id).single.id, a.id);
    // Borrada la carpeta, la nota queda suelta.
    s.deleteObj(casa.id);
    expect(s.liveFolder(s.obj(a.id)!), isNull);
  });

  test('carpeta protegida tapa sus notas', () {
    final s = Store.memory('a')..ensureDefaults();
    final f = s.createObj(Kind.cartella, title: 'Privata');
    final n = s.createObj(Kind.nota, title: 'Segreto');
    s
      ..setFolder(n.id, f.id)
      ..updateObj(f.id, {'locked': true});
    NoteLock.relock();
    expect(s.lockReasons(s.obj(n.id)!), ['folder:${f.id}']);
    expect(s.lockReasons(s.obj(f.id)!), ['folder:${f.id}']);
    expect(NoteLock.hidden(s, s.obj(n.id)!), isTrue);
    NoteLock.session.value = {'folder:${f.id}'};
    expect(NoteLock.hidden(s, s.obj(n.id)!), isFalse);
    expect(NoteLock.hidden(s, s.obj(f.id)!), isFalse);
    NoteLock.relock();
  });

  testWidgets('Home: la carpeta sale como tarjeta y se abre en una ventana', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 780) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final store = app.store!;
    final f = store.createObj(Kind.cartella, title: 'Documenti');
    final idee = store.objects.firstWhere((o) => o.title == "Idee per l'app");
    store.setFolder(idee.id, f.id);
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    // Fuera de la carpeta no sale suelta; la tarjeta de la carpeta, sí.
    expect(find.byType(FolderCard), findsOneWidget);
    expect(find.text('1 nota'), findsOneWidget);
    expect(find.text("Idee per l'app"), findsOneWidget); // en la tarjeta

    await tester.tap(find.byType(FolderCard));
    await tester.pumpAndSettle();
    expect(find.byType(FolderHeader), findsOneWidget);
    expect(find.text('Documenti'), findsWidgets);
    expect(
      find.descendant(
        of: find.byKey(ValueKey('folder-${f.id}')),
        matching: find.text("Idee per l'app"),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Chiudi'));
    await tester.pumpAndSettle();
    expect(find.byType(FolderHeader), findsNothing);

    // Seleccionar y mover a la carpeta (la barra cabe en 360 px).
    await tester.longPress(find.text('Obiettivi 2027'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byTooltip('Sposta in cartella'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Documenti').last);
    await tester.pumpAndSettle();
    expect(store.folderItems(f.id).length, 2);
    expect(find.text('2 note'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
