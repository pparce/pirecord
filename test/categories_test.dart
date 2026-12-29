import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';

void main() {
  test('categorías: crear, mover, fijar, borrar', () {
    final s = Store.memory('a')..ensureDefaults();
    final lavoro = s.createCategory(' Lavoro ');
    final casa = s.createCategory('Casa');
    expect(s.categories.map((c) => c['name']), ['Lavoro', 'Casa']);

    final n = s.createObj(Kind.nota, title: 'Riunione');
    expect(s.obj(n.id)!.category, isNull);
    s.setCategory(n.id, lavoro);
    expect(s.liveCategory(s.obj(n.id)!), lavoro);
    s.setCategory(n.id, casa);
    expect(s.obj(n.id)!.category, casa);
    s.setCategory(n.id, null);
    expect(s.obj(n.id)!.category, isNull);

    s.setPinned(n.id, true);
    expect(s.obj(n.id)!.pinned, isTrue);
    s.setPinned(n.id, false);
    expect(s.obj(n.id)!.pinned, isFalse);

    s.renameCategory(casa, 'Famiglia');
    expect(s.categoryName(casa), 'Famiglia');

    // Borrar la categoría deja sus notas sin categoría, no las borra.
    s.setCategory(n.id, lavoro);
    s.deleteCategory(lavoro);
    expect(s.categories.map((c) => c.id), [casa]);
    expect(s.obj(n.id), isNotNull);
    expect(s.obj(n.id)!.category, isNull);
  });

  test('categorías y fijadas viajan a otro dispositivo', () {
    final a = Store.memory('a')..ensureDefaults();
    final b = Store.memory('b')..ensureDefaults();
    final cat = a.createCategory('Idee');
    final n = a.createObj(Kind.nota, title: 'App');
    a
      ..setCategory(n.id, cat)
      ..setPinned(n.id, true);
    for (final r in a.since(0)) {
      b.applyRemote(r, 'a');
    }
    expect(b.categories.single['name'], 'Idee');
    expect(b.obj(n.id)!.pinned, isTrue);
    expect(b.liveCategory(b.obj(n.id)!), cat);

    // Si otro dispositivo borra la categoría, la nota queda sin ella.
    b.delete(cat);
    expect(b.liveCategory(b.obj(n.id)!), isNull);
  });

  test('una nota en varias categorías', () {
    final s = Store.memory('a')..ensureDefaults();
    final lavoro = s.createCategory('Lavoro');
    final casa = s.createCategory('Casa');
    final n = s.createObj(Kind.nota, title: 'Trasloco');
    s.setCategories(n.id, [lavoro, casa]);
    expect(s.obj(n.id)!.categories, [lavoro, casa]);
    expect(s.obj(n.id)!.category, lavoro);
    s.addCategory(n.id, lavoro);
    expect(s.obj(n.id)!.categories, [lavoro, casa]);

    // Borrar una la quita solo a ella.
    s.deleteCategory(lavoro);
    expect(s.obj(n.id)!.categories, [casa]);
    expect(s.liveCategory(s.obj(n.id)!), casa);

    // Las notas de antes, con una sola en `cat`, siguen igual.
    final vieja = s.createObj(Kind.nota, title: 'Vecchia');
    s.put(vieja.id, {'cat': casa});
    expect(s.obj(vieja.id)!.categories, [casa]);
  });

  test('tags usados, sin repetir', () {
    final s = Store.memory('a')..ensureDefaults();
    final a = s.createObj(Kind.nota, title: 'A');
    final b = s.createObj(Kind.nota, title: 'B');
    s.updateObj(a.id, {
      'tags': ['sport', 'casa'],
    });
    s.updateObj(b.id, {
      'tags': ['Sport', 'auto'],
    });
    expect(s.allTags, ['auto', 'casa', 'sport']);
  });
}
