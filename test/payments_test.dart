import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/payments.dart';
import 'package:pnote/data/store.dart';

void main() {
  test('fechas: el 31 cae el último día de los meses cortos', () {
    final s = Store.memory('a')..ensureDefaults();
    final p = s.createPayment(
      'Affitto',
      amount: 700,
      start: DateTime(2026, 1, 31),
    );
    final feb = paymentDates(p, DateTime(2026, 2), DateTime(2026, 3));
    expect(feb, [DateTime(2026, 2, 28)]);
    final year = paymentDates(p, DateTime(2026), DateTime(2027));
    expect(year.length, 12);
    expect(year[3], DateTime(2026, 4, 30));
    // Antes del primer pago no hay nada.
    expect(paymentDates(p, DateTime(2025, 12), DateTime(2026)), isEmpty);
  });

  test('anual, semanal, único y con fin', () {
    final s = Store.memory('a')..ensureDefaults();
    final anual = s.createPayment(
      'Dominio',
      amount: 12,
      start: DateTime(2025, 3, 10),
      repeat: Repeat.yearly,
    );
    expect(paymentDates(anual, DateTime(2026, 3), DateTime(2026, 4)), [
      DateTime(2026, 3, 10),
    ]);
    expect(paymentDates(anual, DateTime(2026, 4), DateTime(2026, 5)), isEmpty);

    final semanal = s.createPayment(
      'Pulizie',
      amount: 30,
      start: DateTime(2026, 12, 2), // miércoles
      repeat: Repeat.weekly,
    );
    expect(
      paymentDates(
        semanal,
        DateTime(2026, 12),
        DateTime(2027),
      ).map((d) => d.day),
      [2, 9, 16, 23, 30],
    );

    final unico = s.createPayment(
      'Multa',
      amount: 41,
      start: DateTime(2026, 12, 20),
      repeat: Repeat.none,
    );
    expect(paymentDates(unico, DateTime(2026, 12), DateTime(2027)).length, 1);
    expect(paymentDates(unico, DateTime(2027), DateTime(2027, 2)), isEmpty);

    final conFin = s.createPayment(
      'Rate tv',
      amount: 50,
      start: DateTime(2026, 10, 5),
    );
    s.updateObj(conFin.id, {'until': '2026-11-30'});
    expect(
      paymentDates(s.obj(conFin.id)!, DateTime(2026, 12), DateTime(2027)),
      isEmpty,
    );
  });

  test('lo que falta por pagar este mes y cuánto', () {
    final s = Store.memory('a')..ensureDefaults();
    final netflix = s.createPayment(
      'Netflix',
      amount: 12.99,
      start: DateTime(2025, 6, 5),
    );
    s.createPayment('Spotify', amount: 10.99, start: DateTime(2026, 1, 20));
    final palestra = s.createPayment(
      'Palestra',
      amount: 35,
      start: DateTime(2026, 9, 1),
    );
    s.updateObj(palestra.id, {'active': false}); // cancelada

    final today = DateTime(2026, 12, 12);
    var month = s.paymentsOfMonth(today);
    expect(month.map((p) => p.obj.title), ['Netflix', 'Spotify']);
    expect(month.every((p) => !p.paid), isTrue);

    s.setPaid(netflix.id, DateTime(2026, 12, 5), true);
    month = s.paymentsOfMonth(today);
    final due = month.where((p) => !p.paid).toList();
    expect(due.map((p) => p.obj.title), ['Spotify']);
    expect(totalsByCurrency(due), {'EUR': 10.99});
    expect(totalsByCurrency(month)['EUR'], closeTo(23.98, 1e-9));

    // Pagar diciembre no paga enero.
    final jan = s.paymentsOfMonth(DateTime(2027, 1, 3));
    expect(jan.where((p) => p.paid), isEmpty);

    // Desmarcar.
    s.setPaid(netflix.id, DateTime(2026, 12, 5), false);
    expect(s.paymentsOfMonth(today).where((p) => p.paid), isEmpty);

    // En el calendario, el día que toca.
    final agenda = s.agenda(DateTime(2026, 12), DateTime(2027));
    expect(
      agenda.where((o) => o.obj.kind == Kind.pagamento).map((o) => o.start.day),
      [5, 20],
    );
  });

  test('importes', () {
    expect(formatMoney(12.99), '12,99 €');
    expect(formatMoney(1234.5), '1.234,50 €');
    expect(formatMoney(5, 'USD'), '\$ 5,00');
  });

  test('domiciliado, costes, último y próximo pago, y avisos', () {
    final s = Store.memory('a')..ensureDefaults();
    final today = DateTime(2026, 12, 12);
    final claude = s.createPayment(
      'Claude Pro',
      amount: 21.96,
      start: DateTime(2026, 10, 16),
      autoRenew: true,
      group: 'Software',
    );
    final dominio = s.createPayment(
      'Dominio',
      amount: 8.99,
      start: DateTime(2025, 10, 30),
      repeat: Repeat.yearly,
    );
    s.setPaid(dominio.id, DateTime(2025, 10, 30), true);
    final sinFecha = s.createObj(
      Kind.pagamento,
      title: 'iliad',
      extra: {'amount': 9.99, 'repeat': Repeat.monthly},
    );

    // Domiciliado: lo pasado cuenta como pagado; lo de este mes que aún no
    // llegó, como pendiente.
    final c = s.obj(claude.id)!;
    expect(c.isPaid(DateTime(2026, 11, 16), today), isTrue);
    expect(c.lastPayment(today), DateTime(2026, 11, 16));
    expect(c.nextPayment(today), DateTime(2026, 12, 16));
    final month = s.paymentsOfMonth(today);
    expect(month.single.obj.title, 'Claude Pro');
    expect(month.single.paid, isFalse);
    expect(s.paymentsOfMonth(DateTime(2026, 12, 20)).single.paid, isTrue);

    // Costes: el anual, repartido por meses.
    final d = s.obj(dominio.id)!;
    expect(d.monthlyCost, closeTo(0.749, 0.001));
    expect(d.annualCost, 8.99);
    expect(c.annualCost, closeTo(263.52, 1e-9));

    // Atención: el dominio de octubre no se pagó (no está domiciliado).
    expect(d.nextPayment(today), DateTime(2026, 10, 30));
    expect(d.attention(today), startsWith('Scaduto da'));
    expect(c.attention(today), isNull);
    expect(s.obj(sinFecha.id)!.attention(today), 'Senza data');
    // Sin domiciliar y a una semana: aviso.
    expect(d.attention(DateTime(2027, 10, 25)), isNotNull);
    s.setPaid(dominio.id, DateTime(2026, 10, 30), true);
    expect(s.obj(dominio.id)!.attention(today), isNull);
    expect(
      s.obj(dominio.id)!.attention(DateTime(2027, 10, 25)),
      'Scade tra 5 giorni',
    );
  });
}
