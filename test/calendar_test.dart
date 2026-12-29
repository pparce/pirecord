import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';

Obj ev(
  Store s,
  String start, {
  String? end,
  bool allDay = false,
  String repeat = Repeat.none,
  String? until,
}) => s.createObj(
  Kind.evento,
  title: 'E',
  extra: {
    'start': start,
    'end': ?end,
    'allDay': allDay,
    'repeat': repeat,
    'until': ?until,
  },
);

List<String> days(List<Occurrence> l) => [
  for (final o in l) formatLocal(o.start),
];

void main() {
  final dic = DateTime(2026, 12, 1), ene = DateTime(2027, 1, 1);

  test('evento sencillo y de todo el día de varios días', () {
    final s = Store.memory('a')..ensureDefaults();
    final a = ev(s, '2026-12-10T10:00', end: '2026-12-10T11:30');
    expect(days(occurrencesOf(a, dic, ene)), ['2026-12-10T10:00']);
    final b = ev(s, '2026-12-24', end: '2026-12-26', allDay: true);
    final o = occurrencesOf(b, dic, ene).single;
    expect(o.on(DateTime(2026, 12, 24)), isTrue);
    expect(o.on(DateTime(2026, 12, 26)), isTrue);
    expect(o.on(DateTime(2026, 12, 27)), isFalse);
    // Fuera del intervalo, nada.
    expect(occurrencesOf(a, ene, DateTime(2027, 2, 1)), isEmpty);
  });

  test('repeticiones: semanal, feriales, mensual el 31 y hasta', () {
    final s = Store.memory('a')..ensureDefaults();
    final w = ev(s, '2026-11-02T09:00', repeat: Repeat.weekly); // lunes
    expect(days(occurrencesOf(w, dic, ene)), [
      '2026-12-07T09:00',
      '2026-12-14T09:00',
      '2026-12-21T09:00',
      '2026-12-28T09:00',
    ]);
    final f = ev(
      s,
      '2026-12-01T08:00',
      repeat: Repeat.weekdays,
      until: '2026-12-08',
    );
    expect(days(occurrencesOf(f, dic, ene)), [
      '2026-12-01T08:00',
      '2026-12-02T08:00',
      '2026-12-03T08:00',
      '2026-12-04T08:00',
      '2026-12-07T08:00',
      '2026-12-08T08:00',
    ]);
    final m = ev(s, '2026-01-31', allDay: true, repeat: Repeat.monthly);
    final year = occurrencesOf(m, DateTime(2026, 1, 1), DateTime(2027, 1, 1));
    // Solo los meses con 31 días.
    expect(year.length, 7);
    final y = ev(s, '2000-03-15', allDay: true, repeat: Repeat.yearly);
    expect(days(occurrencesOf(y, dic, DateTime(2028, 1, 1))), [
      '2027-03-15T00:00',
    ]);
  });

  test('la agenda junta eventos y tareas con fecha, por espacio', () {
    final s = Store.memory('a')..ensureDefaults();
    ev(s, '2026-12-10T10:00');
    s.createObj(
      Kind.task,
      title: 'T',
      extra: {'due': '2026-12-10', 'done': false},
    );
    s.createObj(Kind.task, title: 'sin fecha', extra: {'done': false});
    final l = s.agenda(dic, ene);
    expect([for (final o in l) o.obj.title], ['T', 'E']); // todo el día primero
    expect(s.agenda(dic, ene, space: 'otro'), isEmpty);
  });
}
