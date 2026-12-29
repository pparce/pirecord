import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/voice/intent.dart';

void main() {
  final today = DateTime(2026, 12, 11);

  test('aggiungi alla lista della spesa', () {
    final a = parseIntent(
      'Aggiungi latte e uova alla lista della spesa',
      today: today,
    );
    expect(a, isA<AddToList>());
    a as AddToList;
    expect(a.listName, 'spesa');
    expect(a.items, ['latte', 'uova']);
    expect(a.title, 'Aggiungi 2 elementi a «Spesa»');
  });

  test('nuovo task per domani', () {
    final a = parseIntent(
      'Nuovo task per domani chiamare Marco',
      today: today,
    ) as NewTask;
    expect(a.text, 'chiamare Marco'.toLowerCase());
    expect(a.due, '2026-12-12');
  });

  test('cerca note su flutter', () {
    expect(
      (parseIntent('Cerca note su Flutter') as SearchFor).query,
      'flutter',
    );
    expect((parseIntent('cerca dinosauri') as SearchFor).query, 'dinosauri');
  });

  test('aggiungi una tabella', () {
    expect(parseIntent('Aggiungi una tabella'), isA<AddTable>());
  });

  test('español: añade pan a la lista de la compra', () {
    final a =
        parseIntent('Añade pan y leche a la lista de la compra') as AddToList;
    expect(a.listName, 'compra');
    expect(a.items, ['pan', 'leche']);
  });

  test('lo que no encaja se guarda como nota', () {
    expect(parseIntent('Idee per il weekend al mare'), isA<NewNote>());
  });

  test('aplicar «aggiungi» usa la lista que ya existe', () {
    final s = Store.memory('n');
    final list = s.createObj(Kind.lista, title: 'Spesa');
    applyAction(s, parseIntent('aggiungi latte alla spesa'));
    applyAction(s, parseIntent('aggiungi pane e uova alla lista della spesa'));
    final items = s.checklistOf(list).items.map((i) => i.text).toList();
    expect(items, ['Latte', 'Pane', 'Uova']);
    expect(s.objects.where((o) => o.kind == Kind.lista).length, 1);
  });
}
