import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/notify/reminders.dart';
import 'package:pnote/ui/reminder_ui.dart';

void main() {
  final now = DateTime(2026, 12, 13, 10, 0);

  test('upcomingReminders: solo los futuros, en orden, sin tareas hechas', () {
    final s = Store.memory('a');
    final later = s.createObj(Kind.nota, title: 'Dopo');
    s.setReminder(later.id, DateTime(2026, 12, 14, 9));
    final soon = s.createObj(Kind.notifica, title: 'Presto');
    s.setReminder(soon.id, DateTime(2026, 12, 13, 10, 30));
    final past = s.createObj(Kind.nota, title: 'Passata');
    s.setReminder(past.id, DateTime(2026, 12, 13, 9));
    final done = s.createObj(Kind.task, title: 'Fatta', extra: {'done': true});
    s.setReminder(done.id, DateTime(2026, 12, 13, 11));
    s.createObj(Kind.nota, title: 'Senza');

    final up = upcomingReminders(s.objects, now);
    expect([for (final (o, _) in up) o.title], ['Presto', 'Dopo']);
    expect(upcomingReminders(s.objects, now, limit: 1), hasLength(1));

    s.setReminder(soon.id, null);
    expect(s.obj(soon.id)!.remind, isNull);
  });

  test('id de notificación estable y fuera de los fijos', () {
    expect(reminderNotificationId('abc'), reminderNotificationId('abc'));
    expect(reminderNotificationId('abc'), isNot(reminderNotificationId('abd')));
    expect(reminderNotificationId('x'), greaterThanOrEqualTo(100000));
    expect(reminderNotificationId('x'), lessThan(1 << 31));
  });

  test('el texto del aviso es el primer bloque de texto', () {
    final s = Store.memory('a');
    final o = s.createObj(Kind.notifica, title: 'Medico');
    expect(s.reminderBody(o), '');
    s.addBlock(
      o.id,
      BlockKind.text,
      data: {'text': '  Portare   le analisi\n'},
    );
    expect(s.reminderBody(o), 'Portare le analisi');
  });

  test('formato: día, hora y cuánto falta', () {
    expect(
      formatReminder(DateTime(2026, 12, 13, 15, 5), now: now),
      'Oggi 15:05',
    );
    expect(formatReminder(DateTime(2026, 12, 14, 9), now: now), 'Domani 09:00');
    expect(
      untilReminder(DateTime(2026, 12, 13, 10, 25), now: now),
      'tra 25 min',
    );
    expect(
      untilReminder(DateTime(2026, 12, 13, 11, 30), now: now),
      'tra 1 h 30 min',
    );
    expect(untilReminder(DateTime(2026, 12, 15, 10), now: now), 'tra 2 giorni');
    expect(untilReminder(DateTime(2026, 12, 13, 9), now: now), isNull);
  });

  test('con la app abierta, avisa a su hora una sola vez', () {
    fakeAsync((async) {
      var t = now;
      final s = Store.memory('a');
      final o = s.createObj(Kind.notifica, title: 'Chiamare Luca');
      s.setReminder(o.id, DateTime(2026, 12, 13, 10, 1));
      final r = ReminderService(clock: () => t);
      final fired = <String>[];
      r.fired.listen((o) => fired.add(o.title));
      r.attach(s);
      async.flushMicrotasks();

      t = DateTime(2026, 12, 13, 10, 0, 50);
      r.check();
      async.flushMicrotasks();
      expect(fired, isEmpty);

      t = DateTime(2026, 12, 13, 10, 1, 2);
      r.check();
      r.check();
      async.flushMicrotasks();
      expect(fired, ['Chiamare Luca']);

      // Uno nuevo puesto después también sale.
      final p = s.createObj(Kind.nota, title: 'Pasta');
      s.setReminder(p.id, DateTime(2026, 12, 13, 10, 5));
      async.elapse(const Duration(seconds: 1));
      t = DateTime(2026, 12, 13, 10, 5);
      r.check();
      async.flushMicrotasks();
      expect(fired, ['Chiamare Luca', 'Pasta']);
      r.dispose();
    });
  });
}
