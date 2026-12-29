import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/notify/inbox.dart';
import 'package:pnote/ui/inbox_ui.dart';
import 'package:pnote/ui/shell.dart';

import 'screens/screens_test.dart' show demo, frame;

void main() {
  final now = DateTime(2026, 12, 14, 12, 0);

  test('firedBetween: las veces pasadas, también las que se repiten', () {
    final s = Store.memory('a');
    final once = s.createObj(Kind.notifica, title: 'Una volta');
    s.setReminder(once.id, DateTime(2026, 12, 14, 9));
    final daily = s.createObj(Kind.nota, title: 'Ogni giorno');
    s.setReminder(daily.id, DateTime(2026, 12, 1, 8));
    s.setReminderRepeat(daily.id, Repeat.daily);
    final future = s.createObj(Kind.nota, title: 'Domani');
    s.setReminder(future.id, DateTime(2026, 12, 15, 9));

    final got = firedBetween(s.objects, DateTime(2026, 12, 12, 12), now);
    expect(
      [for (final (o, at) in got) '${o.title} ${at.day}'],
      ['Una volta 14', 'Ogni giorno 14', 'Ogni giorno 13'],
    );
  });

  test('la bandeja recoge lo que salió con la app cerrada, sin repetir', () {
    final s = Store.memory('a');
    final o = s.createObj(Kind.notifica, title: 'Medico');
    s.setReminder(o.id, DateTime(2026, 12, 14, 9));
    final inbox = ReminderInbox()..attach(s, now);
    expect(inbox.entries.map((e) => e.title), ['Medico']);
    expect(inbox.unread, 1);

    // Al volver a abrir: lo mismo, no se duplica.
    final again = ReminderInbox()..attach(s, now.add(const Duration(hours: 1)));
    expect(again.entries, hasLength(1));

    again.setRead(again.entries.single, true);
    expect(again.unread, 0);
    final e = again.entries.single;
    again.remove(e);
    expect(again.entries, isEmpty);
    again.restore(e);
    expect(again.entries.single.read, isTrue);
    // Se guarda en el almacén.
    expect((s.meta['inbox'] as List).single, containsPair('r', true));
  });

  test('leer todas, borrar las leídas y vaciar', () {
    final s = Store.memory('a');
    for (final h in [8, 9, 10]) {
      final o = s.createObj(Kind.notifica, title: 'Ore $h');
      s.setReminder(o.id, DateTime(2026, 12, 14, h));
    }
    final inbox = ReminderInbox()..attach(s, now);
    expect(inbox.entries.map((e) => e.title), ['Ore 10', 'Ore 9', 'Ore 8']);
    inbox.readNote(inbox.entries.first.id);
    expect(inbox.unread, 2);
    inbox.clearRead();
    expect(inbox.entries, hasLength(2));
    inbox.readAll();
    expect(inbox.unread, 0);
    inbox.clear();
    expect(inbox.entries, isEmpty);
  });

  test('dayLabel', () {
    expect(dayLabel(DateTime(2026, 12, 14, 8), now), 'Oggi');
    expect(dayLabel(DateTime(2026, 12, 13, 8), now), 'Ieri');
    expect(dayLabel(DateTime(2026, 12, 3), now), '3 dicembre');
    expect(dayLabel(DateTime(2025, 1, 3), now), '3 gennaio 2025');
  });

  testWidgets('la campanita muestra las no leídas y abre la bandeja', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    final (app, _, _) = await demo();
    final s = app.store!;
    final o = s.createObj(Kind.notifica, title: 'Chiamare Luca');
    s.setReminder(o.id, DateTime.now().subtract(const Duration(minutes: 5)));
    app.reminders.inbox.attach(s, DateTime.now());
    await tester.pumpWidget(frame(app, const Shell()));
    await tester.pump(const Duration(milliseconds: 600));

    await tester.tap(find.bySemanticsLabel('Notifiche, 1 da leggere').first);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Chiamare Luca').hitTestable(), findsOneWidget);
    expect(find.text('1 da leggere'), findsOneWidget);

    await tester.tap(find.byTooltip('Segna tutte come lette'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Tutte lette'), findsOneWidget);

    await tester.drag(
      find.descendant(
        of: find.byType(InboxPage),
        matching: find.text('Chiamare Luca'),
      ),
      const Offset(-500, 0),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
    expect(find.text('Nessuna notifica'), findsOneWidget);
    expect(app.reminders.inbox.entries, isEmpty);
    await tester.pump(const Duration(seconds: 5));
  });
}
