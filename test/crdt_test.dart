import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/core/hlc.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/record.dart';
import 'package:pnote/data/store.dart';

void main() {
  test(
    'el reloj sigue creciendo aunque el reloj de pared vaya hacia atrás',
    () {
      var wall = 1000;
      final c = HlcClock('a', wallClock: () => wall);
      final first = c.now();
      wall = 500;
      final second = c.now();
      expect(second.compareTo(first), greaterThan(0));
    },
  );

  test('tras recibir un sello remoto, el siguiente local es mayor', () {
    final c = HlcClock('a', wallClock: () => 1000);
    const remote = Hlc(5000, 3, 'b');
    c.receive(remote.pack());
    expect(c.now().compareTo(remote.pack()), greaterThan(0));
  });

  test('la fusión es conmutativa e idempotente', () {
    final a = Rec('x', {'title': const Field('A', '000000000000001:0000:a')});
    final b = Rec('x', {
      'title': const Field('B', '000000000000002:0000:b'),
      'tags': const Field(['t'], '000000000000001:0000:b'),
    });
    final ab = a.copy()..merge(b);
    final ba = b.copy()..merge(a);
    expect(ab['title'], 'B');
    expect(ba['title'], 'B');
    expect(ab['tags'], ba['tags']);
    expect(ab.copy().merge(b), isFalse);
  });

  test('orderBetween siempre cae entre los dos', () {
    var lo = orderBetween(null, null);
    var hi = orderBetween(lo, null);
    for (var i = 0; i < 30; i++) {
      final mid = orderBetween(lo, hi);
      expect(lo.compareTo(mid), lessThan(0));
      expect(mid.compareTo(hi), lessThan(0));
      if (i.isEven) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final first = orderBetween(null, lo);
    expect(first.compareTo(lo), lessThan(0));
  });

  test('un widget filtra y ordena los task', () {
    final s = Store.memory('n');
    final today = DateTime(2026, 12, 11);
    s.createObj(
      Kind.task,
      title: 'Bassa',
      extra: {'priority': 0, 'due': '2026-12-11'},
    );
    s.createObj(
      Kind.task,
      title: 'Alta',
      extra: {'priority': 2, 'due': '2026-12-12'},
    );
    s.createObj(
      Kind.task,
      title: 'Fatta',
      extra: {'done': true, 'due': '2026-12-11'},
    );
    s.createObj(Kind.task, title: 'Lontana', extra: {'due': '2027-01-30'});
    final w = s.createObj(
      Kind.widget,
      title: 'Oggi',
      extra: {
        'source': Kind.task,
        'filters': [
          const WidgetFilter('due', 'before', 'domani').toJson(),
          const WidgetFilter('done', 'isNot', 'true').toJson(),
        ],
        'sort': 'priority',
      },
    );
    expect(s.runWidget(w, today: today).map((o) => o.title), ['Alta', 'Bassa']);
  });
}
