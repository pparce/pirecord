import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';

void main() {
  test('lista: pendientes arriba y hechas abajo, cada grupo en su orden', () {
    const items = [
      CheckItem('a', done: true),
      CheckItem('b'),
      CheckItem('c', done: true),
      CheckItem('d'),
    ];
    expect(checklistDisplayOrder(items), [1, 3, 0, 2]);
    expect(checklistDisplayOrder(const []), isEmpty);
  });
}
