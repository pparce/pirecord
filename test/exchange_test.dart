import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/exchange.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';

Store _sample() {
  final s = Store.memory('a')..ensureDefaults();
  final work = 'space-lavoro';
  s.put(work, {'type': 'space', 'name': 'Lavoro'});
  final idee = s.createCategory('Idee');

  final nota = s.createObj(Kind.nota, title: 'Progetto', space: work);
  s.setCategory(nota.id, idee);
  s.addBlock(nota.id, BlockKind.text, data: {'text': 'Obiettivi del Q1'});
  s.addBlock(
    nota.id,
    BlockKind.table,
    data: {
      'rows': [
        ['Chi', 'Cosa'],
        ['Ana', 'Design'],
      ],
    },
  );

  final spesa = s.createObj(Kind.lista, title: 'Spesa');
  s.addCheckItems(s.checklistOf(spesa), ['Pane', 'Latte']);

  s.createObj(
    Kind.task,
    title: 'Chiamare Paolo',
    extra: {'done': false, 'due': '2026-12-14', 'priority': 2},
  );
  s.createObj(
    Kind.evento,
    title: 'Dentista',
    extra: {
      'allDay': false,
      'start': '2026-12-17T10:00',
      'end': '2026-12-17T11:00',
      'repeat': Repeat.none,
    },
  );
  final w = s.createObj(Kind.widget, title: 'Da fare');
  final dash = s.createObj(Kind.nota, title: 'Cruscotto');
  s.addBlock(dash.id, BlockKind.widget, data: {'widget': w.id});
  return s;
}

void main() {
  test('exportar e importar en otro dispositivo deja lo mismo', () {
    final a = _sample();
    // Pasa por texto, como un fichero.
    final file = jsonEncode(exportPnote(a));
    final data = (jsonDecode(file) as Map).cast<String, Object?>();
    expect(data['format'], 'pnote');
    expect((data['notes'] as List).length, 6);

    final b = Store.memory('b')..ensureDefaults();
    final r = importPnote(b, data);
    expect(r.notes, 6);
    expect(r.spaces, 1); // «Personale» ya existía
    expect(r.categories, 1);

    final progetto = b.objects.firstWhere((o) => o.title == 'Progetto');
    expect(b.get(progetto.space)!['name'], 'Lavoro');
    expect(b.categoryName(progetto.category!), 'Idee');
    final blocks = b.blocksOf(progetto.id);
    expect(blocks.map((x) => x.kind), [BlockKind.text, BlockKind.table]);
    expect(blocks.first.text, 'Obiettivi del Q1');
    expect(blocks.last.rows.last, ['Ana', 'Design']);

    final spesa = b.findList('spesa')!;
    expect(b.checklistOf(spesa).items.map((i) => i.text), ['Pane', 'Latte']);

    final task = b.objects.firstWhere((o) => o.kind == Kind.task);
    expect(task.due, '2026-12-14');
    expect(task.priority, 2);
    final ev = b.objects.firstWhere((o) => o.kind == Kind.evento);
    expect(ev.start, DateTime(2026, 12, 17, 10));

    // El bloque widget apunta al widget importado, no al del otro almacén.
    final dash = b.objects.firstWhere((o) => o.title == 'Cruscotto');
    final w = b.objects.firstWhere((o) => o.kind == Kind.widget);
    expect(b.blocksOf(dash.id).single.widgetId, w.id);

    // Mismo orden que en el original.
    List<String> titles(Store s) =>
        (s.objects.toList()..sort(Notes.compareObjs))
            .map((o) => o.title)
            .toList();
    expect(titles(b), titles(a));
  });

  test('importar dos veces duplica; con replace se sobrescribe', () {
    final a = _sample();
    final data = exportPnote(a);
    importPnote(a, data);
    expect(a.objects.length, 12);
    expect(a.spaces.length, 2); // reutiliza los espacios por nombre
    expect(a.categories.length, 1);

    // Datos transformados fuera de la app, de vuelta con los mismos ids.
    final b = _sample();
    final out = exportPnote(b);
    final notes = (out['notes'] as List).cast<Map<String, Object?>>();
    final p = notes.firstWhere((n) => n['title'] == 'Progetto');
    p['title'] = 'Progetto 2027';
    p['blocks'] = [
      {'kind': 'text', 'text': 'Nuovo piano'},
    ];
    final r = importPnote(b, {
      ...out,
      'notes': [p],
    }, replace: true);
    expect(b.objects.length, 6);
    final same = b.obj(r.noteIds[p['id']]!)!;
    expect(same.id, p['id']);
    expect(same.title, 'Progetto 2027');
    expect(b.blocksOf(same.id).single.text, 'Nuovo piano');
  });

  test('duplicar notas a otro espacio, y formato que escribe una IA', () {
    final s = _sample();
    final progetto = s.objects.firstWhere((o) => o.title == 'Progetto');
    final ids = duplicateNotes(s, [progetto.id], intoSpace: defaultSpaceId);
    final copy = s.obj(ids[progetto.id]!)!;
    expect(copy.space, defaultSpaceId);
    expect(s.blocksOf(copy.id).length, 2);

    // Lo mínimo: sin ids, checklist como lista de textos.
    final r = importPnote(s, {
      'format': 'pnote',
      'version': 1,
      'notes': [
        {
          'kind': 'lista',
          'title': 'Valigia',
          'blocks': [
            {
              'kind': 'checklist',
              'items': ['Costume', 'Crema'],
            },
          ],
        },
      ],
    });
    final v = s.obj(r.noteIds.values.single)!;
    expect(s.checklistOf(v).items.map((i) => i.text), ['Costume', 'Crema']);

    expect(
      () => importPnote(s, {'notes': []}),
      throwsA(isA<PnoteFormatException>()),
    );
  });
}
