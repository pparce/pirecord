import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/ai/ai_intent.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/voice/intent.dart';

Map<String, dynamic> j({
  String action = 'new_note',
  String list = '',
  List<String> items = const [],
  String text = '',
  String day = '',
  String query = '',
}) => {
  'action': action,
  'list': list,
  'items': items,
  'text': text,
  'day': day,
  'query': query,
};

void main() {
  test(
    'reglas: lo que no encaja devuelve null (y parseIntent lo hace nota)',
    () {
      const s = 'Apúntame que mañana tengo que llamar al fontanero';
      expect(matchIntent(s), isNull);
      expect(parseIntent(s), isA<NewNote>());
      expect(matchIntent('Nuovo task per domani'), isA<NewTask>());
    },
  );

  test('JSON del modelo → acciones', () {
    final add = actionFromAiJson(
      j(action: 'add_to_list', list: 'Spesa', items: ['latte', ' pane ', '']),
      'x',
    );
    expect(add, isA<AddToList>());
    expect((add as AddToList).listName, 'spesa');
    expect(add.items, ['latte', 'pane']);

    // El día y la urgencia salen de las palabras de la frase, no del modelo.
    final task = actionFromAiJson(
      j(action: 'new_task', text: 'chiamare il dentista', day: 'monday'),
      'devo chiamare il dentista venerdì, è urgente',
      today: DateTime(2026, 12, 12),
    ) as NewTask;
    expect(task.text, 'chiamare il dentista');
    expect(task.due, '2026-12-18');
    expect(task.priority, 2);

    // Sin día en la frase, vale el del modelo.
    final modelDay = actionFromAiJson(
      j(action: 'new_task', text: 'x', day: 'tomorrow'),
      'una cosa da fare',
      today: DateTime(2026, 12, 31),
    ) as NewTask;
    expect(modelDay.due, '2027-01-01');
    expect(modelDay.priority, 1);

    expect(
      actionFromAiJson(j(action: 'search', query: 'wifi'), 'x'),
      isA<SearchFor>(),
    );
    expect(actionFromAiJson(j(action: 'add_table'), 'x'), isA<AddTable>());
  });

  test('contenido sin sentido → nota con lo dicho', () {
    for (final bad in [
      j(action: 'add_to_list', list: 'spesa'), // sin elementos
      j(action: 'new_list'), // sin nombre
      j(action: 'search'), // búsqueda vacía
      j(action: 'new_note'), // nota vacía
      j(action: 'boh'),
    ]) {
      final a = actionFromAiJson(bad, 'frase originale');
      expect(a, isA<NewNote>());
      expect((a as NewNote).text, 'frase originale');
    }
    final t = actionFromAiJson(j(action: 'new_task'), 'fare X') as NewTask;
    expect(t.due, isNull);
    expect(t.text, 'fare X');
  });

  test('días por palabras y fechas desde hoy', () {
    final sat = DateTime(2026, 12, 12); // sábado
    expect(dayInText('pasado mañana voy'), 'day_after_tomorrow');
    expect(dayInText('Mañana llamo'), 'tomorrow');
    expect(dayInText('venerdi sera'), 'friday');
    expect(dayInText('el miércoles'), 'wednesday');
    expect(dayInText('domandare'), ''); // no es «domani»
    expect(dueFromDay('today', sat), '2026-12-12');
    expect(dueFromDay('sunday', sat), '2026-12-13');
    expect(
      dueFromDay('saturday', sat),
      '2026-12-19',
    ); // el de la semana que viene
    expect(dueFromDay('', sat), isNull);
    expect(urgentInText('È URGENTE'), isTrue);
    expect(urgentInText('prioridad alta'), isTrue);
    expect(urgentInText('niente di che'), isFalse);
  });

  test('citas: evento con día y hora solo si se dice', () {
    final sat = DateTime(2026, 12, 12);
    final e = actionFromAiJson(
      {
        'action': 'new_event',
        'text': 'cena con Marta',
        'day': 'monday',
        'time': '09:00',
      },
      'El jueves tengo cena con Marta a las nueve',
      today: sat,
    );
    expect(e, isA<NewEvent>());
    expect((e as NewEvent).day, '2026-12-17'); // el día de la frase manda
    expect(e.time, '21:00'); // cena: por la tarde
    // Hora inventada por el modelo: fuera.
    final allDay = actionFromAiJson(
      {'action': 'new_event', 'text': 'dentista', 'day': '', 'time': '10:00'},
      'domani dentista',
      today: sat,
    ) as NewEvent;
    expect(allDay.time, isNull);
    expect(allDay.day, '2026-12-13');
    // Sin día ni hora no es una cita.
    expect(
      actionFromAiJson({
        'action': 'new_event',
        'text': 'x',
        'day': '',
        'time': '',
      }, 'qualcosa'),
      isA<NewTask>(),
    );
    expect(eventTime('alle tre e mezza riunione', ''), '15:30');
    expect(eventTime('alle 18:30 aperitivo', '18:00'), '18:30');
    expect(eventTime('el viernes médico a las once', '21:00'), '11:00');
    expect(eventTime('a mezzogiorno pranzo', '12:00'), '12:00');
    expect(eventTime('tre mele', '10:00'), isNull);
  });

  test('un evento dictado acaba en el calendario', () {
    final store = Store.memory('t')..ensureDefaults();
    final id = applyAction(
      store,
      const NewEvent('Dentista', day: '2026-12-17', time: '10:00'),
    )!;
    final o = store.obj(id)!;
    expect(o.kind, Kind.evento);
    expect(o.start, DateTime(2026, 12, 17, 10));
    expect(o.end, DateTime(2026, 12, 17, 11));
    expect(o.allDay, isFalse);
  });
}
