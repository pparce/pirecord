import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/diary.dart';
import 'package:pnote/data/habits.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/ui/reminder_ui.dart';

void main() {
  // Domingo 13 de diciembre de 2026, 10:00.
  final now = DateTime(2026, 12, 13, 10, 0);

  group('avisos que se repiten', () {
    test('cada día, días laborables, semanal, mensual y días elegidos', () {
      final s = Store.memory('a');
      final o = s.createObj(Kind.notifica, title: 'Pastiglia');
      s.setReminder(o.id, DateTime(2026, 12, 1, 9, 0));
      Obj get() => s.obj(o.id)!;

      // Sin repetir, ya pasó.
      expect(nextReminder(get(), now), isNull);

      s.setReminderRepeat(o.id, Repeat.daily);
      expect(nextReminder(get(), now), DateTime(2026, 12, 14, 9));
      expect(
        nextReminder(get(), DateTime(2026, 12, 13, 8)),
        DateTime(2026, 12, 13, 9),
      );

      s.setReminderRepeat(o.id, Repeat.weekdays);
      // Sábado 19 → lunes 21.
      expect(
        nextReminder(get(), DateTime(2026, 12, 18, 10)),
        DateTime(2026, 12, 21, 9),
      );

      s.setReminderRepeat(o.id, Repeat.weekly); // el 1 de dic. es martes
      expect(nextReminder(get(), now), DateTime(2026, 12, 15, 9));

      s.setReminderRepeat(o.id, Repeat.monthly);
      expect(nextReminder(get(), now), DateTime(2027, 1, 1, 9));

      s.setReminderRepeat(o.id, Repeat.days, days: [3, 6]); // mié y sáb
      expect(nextReminder(get(), now), DateTime(2026, 12, 16, 9));
      expect(reminderRule(get()), 'Mer, Sab alle 09:00');
    });

    test('mensual del 31: se salta los meses sin 31', () {
      expect(
        nextRepeat(
          DateTime(2027, 1, 31, 8),
          Repeat.monthly,
          DateTime(2027, 2, 1),
        ),
        DateTime(2027, 3, 31, 8),
      );
    });

    test('la primera vez es la elegida, aunque se repita', () {
      final s = Store.memory('a');
      final o = s.createObj(Kind.nota);
      s.setReminder(o.id, DateTime(2026, 12, 20, 18));
      s.setReminderRepeat(o.id, Repeat.daily);
      expect(nextReminder(s.obj(o.id)!, now), DateTime(2026, 12, 20, 18));
    });

    test('un aviso que se repite sigue en la lista de los próximos', () {
      final s = Store.memory('a');
      final o = s.createObj(Kind.notifica, title: 'Acqua');
      s.setReminder(o.id, DateTime(2026, 12, 1, 9));
      expect(upcomingReminders(s.objects, now), isEmpty);
      s.setReminderRepeat(o.id, Repeat.daily);
      expect(
        upcomingReminders(s.objects, now).single.$2,
        DateTime(2026, 12, 14, 9),
      );
    });

    test('notificaciones del sistema: una por regla, o las próximas', () {
      final s = Store.memory('a');
      final a = s.createObj(Kind.notifica, title: 'Ogni giorno');
      s.setReminder(a.id, DateTime(2026, 12, 1, 9));
      s.setReminderRepeat(a.id, Repeat.daily);
      final b = s.createObj(Kind.notifica, title: 'Feriali');
      s.setReminder(b.id, DateTime(2026, 12, 1, 7));
      s.setReminderRepeat(b.id, Repeat.weekdays);
      final c = s.createObj(Kind.notifica, title: 'Una volta');
      s.setReminder(c.id, DateTime(2026, 12, 20, 7));

      final slots = reminderSlots(s.objects, now);
      expect(slots.where((x) => x.obj.id == a.id).single.match, 'time');
      final weekdays = slots.where((x) => x.obj.id == b.id).toList();
      expect(weekdays, hasLength(5));
      expect({for (final x in weekdays) x.at.weekday}, {1, 2, 3, 4, 5});
      expect(weekdays.every((x) => x.match == 'weekday'), isTrue);
      expect(slots.where((x) => x.obj.id == c.id).single.match, isNull);

      // Sin repetición del sistema (Windows): las próximas veces, sueltas.
      final loose = reminderSlots(s.objects, now, repeating: false, ahead: 3);
      expect(loose.where((x) => x.obj.id == a.id).map((x) => x.at), [
        DateTime(2026, 12, 14, 9),
        DateTime(2026, 12, 15, 9),
        DateTime(2026, 12, 16, 9),
      ]);
      expect(loose.every((x) => x.match == null), isTrue);
      expect({for (final x in loose) x.key}, hasLength(loose.length));
    });
  });

  group('abitudini', () {
    test('marcar días, serie y récord', () {
      final s = Store.memory('a');
      final h = s.createHabit('Correre', days: [1, 3, 5]); // lun, mié, vie
      final today = DateTime(2026, 12, 14); // lunes
      s.toggleHabit(h.id, DateTime(2026, 12, 4)); // vie
      s.toggleHabit(h.id, DateTime(2026, 12, 7)); // lun
      s.toggleHabit(h.id, DateTime(2026, 12, 9)); // mié
      s.toggleHabit(h.id, DateTime(2026, 12, 11)); // vie
      Obj get() => s.obj(h.id)!;

      // Hoy aún no: no rompe la serie.
      expect(habitStreak(get(), today), 4);
      s.toggleHabit(h.id, today);
      expect(habitDone(get(), today), isTrue);
      expect(habitStreak(get(), today), 5);
      s.toggleHabit(h.id, today);
      expect(habitDone(get(), today), isFalse);

      // Un miércoles sin hacer corta la serie.
      s.toggleHabit(h.id, DateTime(2026, 12, 9));
      expect(habitStreak(get(), today), 1);
      expect(habitBestStreak(get()), 2);
      expect(weekdaysLabel(get().habitDays), 'Lun, Mer, Ven');
    });

    test('sin días elegidos, todos', () {
      final s = Store.memory('a');
      final h = s.createObj(Kind.abitudine, title: 'Leggere');
      expect(h.habitDays, [1, 2, 3, 4, 5, 6, 7]);
      expect(weekdaysLabel(h.habitDays), 'Ogni giorno');
    });
  });

  group('diario', () {
    test('una página por día, en orden, con resumen', () {
      final s = Store.memory('a');
      final d1 = s.diaryFor(DateTime(2026, 12, 12));
      expect(s.diaryFor(DateTime(2026, 12, 12)).id, d1.id);
      expect(d1.title, 'Sabato 12 dicembre');
      s.setMood(d1.id, 2);
      s.addBlock(d1.id, BlockKind.text, data: {'text': 'Giornata lunga'});
      final d2 = s.diaryFor(DateTime(2026, 12, 13));
      s.setMood(d2.id, 5);

      expect([for (final o in s.diaryEntries) o.id], [d2.id, d1.id]);
      expect(diaryStreak(s, DateTime(2026, 12, 14)), 2);
      expect(diaryStreak(s, DateTime(2026, 12, 15)), 0);

      final sum = diarySummary(
        s,
        DateTime(2026, 12, 7),
        DateTime(2026, 12, 13),
      );
      expect(sum.days, 7);
      expect(sum.written, 2);
      expect(sum.averageMood, 3.5);
      expect(sum.extremes!.$1.id, d2.id);
      expect(sum.timeline.last.$2, 5);

      expect(
        s.diaryDigest(DateTime(2026, 12, 1), DateTime(2026, 12, 31)),
        '2026-12-12 (umore 2/5): Giornata lunga\n2026-12-13 (umore 5/5)',
      );
    });
  });
}
