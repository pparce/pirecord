import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';

List<String> shown(Store s) =>
    (s.objects.toList()..sort(Notes.compareObjs)).map((o) => o.title).toList();

List<Obj> objs(Store s) => s.objects.toList()..sort(Notes.compareObjs);

void main() {
  test('las nuevas salen arriba y editar no las mueve', () {
    final s = Store.memory('a')..ensureDefaults();
    final a = s.createObj(Kind.nota, title: 'A');
    s.createObj(Kind.nota, title: 'B');
    s.createObj(Kind.nota, title: 'C');
    expect(shown(s), ['C', 'B', 'A']);
    s.updateObj(a.id, {'title': 'A2'});
    expect(shown(s), ['C', 'B', 'A2']);
  });

  test('arrastrar: hacia abajo queda detrás, hacia arriba delante', () {
    final s = Store.memory('a')..ensureDefaults();
    for (final t in ['D', 'C', 'B', 'A']) {
      s.createObj(Kind.nota, title: t);
    }
    expect(shown(s), ['A', 'B', 'C', 'D']);
    final id = {for (final o in s.objects) o.title: o.id};
    s.moveObj(objs(s), id['A']!, id['C']!);
    expect(shown(s), ['B', 'C', 'A', 'D']);
    s.moveObj(objs(s), id['D']!, id['B']!);
    expect(shown(s), ['D', 'B', 'C', 'A']);
    s.moveObj(objs(s), id['B']!, id['A']!); // al final
    expect(shown(s), ['D', 'C', 'A', 'B']);
  });

  test('soltar sobre una fijada la fija, y al revés', () {
    final s = Store.memory('a')..ensureDefaults();
    for (final t in ['C', 'B', 'A']) {
      s.createObj(Kind.nota, title: t);
    }
    final id = {for (final o in s.objects) o.title: o.id};
    s.setPinned(id['C']!, true);
    expect(shown(s), ['C', 'A', 'B']);
    s.moveObj(objs(s), id['B']!, id['C']!);
    expect(s.obj(id['B']!)!.pinned, isTrue);
    expect(shown(s), ['B', 'C', 'A']);
    s.moveObj(objs(s), id['C']!, id['A']!);
    expect(s.obj(id['C']!)!.pinned, isFalse);
    expect(shown(s), ['B', 'A', 'C']);
  });

  test('notas de antes (sin orden) se numeran al arrastrar la primera vez', () {
    final s = Store.memory('a')..ensureDefaults();
    final ids = <String>[];
    for (final t in ['A', 'B', 'C']) {
      final o = s.createObj(Kind.nota, title: t);
      s.put(o.id, {'order': ''});
      ids.add(o.id);
    }
    final before = shown(s);
    s.moveObj(objs(s), ids[0], ids[2]);
    expect(s.objects.every((o) => o.order != null), isTrue);
    expect(shown(s).toSet(), before.toSet());
  });

  test('borrar varias y deshacer', () {
    final s = Store.memory('a')..ensureDefaults();
    final a = s.createObj(Kind.lista, title: 'A');
    s.addBlock(a.id, BlockKind.checklist, data: {'items': const []});
    final b = s.createObj(Kind.nota, title: 'B');
    s.createObj(Kind.nota, title: 'C');
    final gone = s.deleteObjs([a.id, b.id]);
    expect(shown(s), ['C']);
    s.restore(gone);
    expect(shown(s).toSet(), {'A', 'B', 'C'});
    expect(s.blocksOf(a.id), hasLength(1));
  });
}
