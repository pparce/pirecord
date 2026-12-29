import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';

void main() {
  test('orden de los filtros: se guarda y lo nuevo va al final', () {
    final s = Store.memory('a')..ensureDefaults();
    const fixed = ['note', 'task', 'event', 'table', 'widget'];
    // Sin orden guardado, el de siempre.
    expect(s.filterOrder(fixed), fixed);

    final casa = s.createCategory('Casa');
    s.setFilterOrder(['cat:$casa', 'event', 'note', 'task', 'table', 'widget']);
    expect(s.filterOrder([...fixed, 'cat:$casa']), [
      'cat:$casa',
      'event',
      'note',
      'task',
      'table',
      'widget',
    ]);

    // Una categoría que no estaba en el orden (creada en otro dispositivo, o
    // importada) sale al final; una que ya no existe, no sale.
    final lavoro = s.createCategory('Lavoro');
    expect(s.filterOrder([...fixed, 'cat:$lavoro']), [
      'event',
      'note',
      'task',
      'table',
      'widget',
      'cat:$lavoro',
    ]);
  });
}
