// Pagos recurrentes y suscripciones (Kind.pagamento): cuándo toca pagar, qué
// está pagado y cuánto falta en un mes.
//
// Campos del registro (además de los de toda nota):
//   amount    importe de cada pago (número)
//   currency  'EUR' (código ISO)
//   start     primer pago, «aaaa-mm-dd»
//   repeat    monthly | yearly | weekly | none (pago único)
//   until     último día en que se paga, «aaaa-mm-dd» (opcional)
//   paid      fechas de los pagos ya hechos, [«aaaa-mm-dd», …]
//   active    false = suscripción cancelada (no vuelve a tocar)
//   autoRenew se cobra solo (domiciliado): un pago cuya fecha ya pasó cuenta
//             como pagado sin marcarlo
//   group     categoría del pago (Software, Banco, Streaming…), aparte de las
//             categorías de la pantalla principal
//   provider  quién cobra
//
// A diferencia de un evento, un pago mensual del día 31 cae el último día de
// los meses más cortos (no se salta el mes).

import 'notes.dart';
import 'store.dart';

/// Un pago concreto: el de [obj] que toca el día [date].
class PaymentDue {
  const PaymentDue(this.obj, this.date, {required this.paid});
  final Obj obj;
  final DateTime date;
  final bool paid;

  double get amount => obj.amount;
  String get key => formatLocal(date, time: false);
}

extension PaymentFields on Obj {
  double get amount => (rec['amount'] as num?)?.toDouble() ?? 0;
  String get currency => rec['currency'] as String? ?? 'EUR';
  bool get active => rec['active'] != false;
  bool get autoRenew => rec['autoRenew'] == true;
  String get group => (rec['group'] as String? ?? '').trim();
  String get provider => (rec['provider'] as String? ?? '').trim();

  /// Lo que cuesta al mes y al año, según la frecuencia.
  double get monthlyCost => switch (repeat) {
    Repeat.monthly => amount,
    Repeat.yearly => amount / 12,
    Repeat.weekly => amount * 52 / 12,
    _ => 0,
  };
  double get annualCost => switch (repeat) {
    Repeat.monthly => amount * 12,
    Repeat.yearly => amount,
    Repeat.weekly => amount * 52,
    _ => 0,
  };

  /// ¿Está pagado el pago del día [date]? Marcado a mano o, si se cobra solo,
  /// porque la fecha ya llegó.
  bool isPaid(DateTime date, DateTime today) =>
      paidDates.contains(formatLocal(date, time: false)) ||
      (autoRenew && !dayOf(date).isAfter(dayOf(today)));

  /// El último pago hecho (hasta [today]), o `null`.
  DateTime? lastPayment(DateTime today) {
    final from = DateTime(today.year - 3, today.month);
    final past = paymentDates(
      this,
      from,
      dayOf(today).add(const Duration(days: 1)),
    );
    for (final d in past.reversed) {
      if (isPaid(d, today)) return d;
    }
    return null;
  }

  /// El próximo pago sin hacer: uno atrasado o el siguiente que toca.
  DateTime? nextPayment(DateTime today) {
    if (!active) return null;
    final from = DateTime(today.year - 1, today.month);
    for (final d in paymentDates(
      this,
      from,
      DateTime(today.year + 3, today.month),
    )) {
      if (!isPaid(d, today)) return d;
    }
    return null;
  }

  /// Por qué hay que mirar este pago, o `null` si está en orden: sin fecha,
  /// pagos atrasados sin marcar, o uno sin domiciliar que vence en 7 días.
  String? attention(DateTime today) {
    if (!active) return null;
    if (start == null) return 'Senza data';
    final next = nextPayment(today);
    if (next == null) return null;
    final days = dayOf(next).difference(dayOf(today)).inDays;
    if (days < 0) {
      return 'Scaduto da ${-days} ${-days == 1 ? 'giorno' : 'giorni'}';
    }
    if (!autoRenew && days <= 7) {
      return days == 0
          ? 'Scade oggi'
          : 'Scade tra $days ${days == 1 ? 'giorno' : 'giorni'}';
    }
    return null;
  }

  Set<String> get paidDates => {
    for (final d in (rec['paid'] as List?) ?? const [])
      if (d is String) d,
  };
}

DateTime _clamped(int year, int month, int day) {
  final last = DateTime(year, month + 1, 0).day;
  return DateTime(year, month, day > last ? last : day);
}

/// Las fechas de pago de [p] entre [from] y [to] (fin exclusivo).
List<DateTime> paymentDates(Obj p, DateTime from, DateTime to) {
  final start = p.start;
  if (start == null) return const [];
  final s = dayOf(start);
  final until = p.until;
  final out = <DateTime>[];
  bool ok(DateTime d) =>
      !d.isBefore(dayOf(from)) &&
      d.isBefore(to) &&
      (until == null || !d.isAfter(dayOf(until)));

  switch (p.repeat) {
    case Repeat.monthly:
      // Desde el mes de [from] (o el del primer pago, si es posterior).
      var y = from.year, m = from.month;
      if (s.isAfter(from)) (y, m) = (s.year, s.month);
      for (var i = 0; i < 1200; i++) {
        final d = _clamped(y, m + i, s.day);
        if (!d.isBefore(to)) break;
        if (!d.isBefore(s) && ok(d)) out.add(d);
      }
    case Repeat.yearly:
      for (var y = (s.isAfter(from) ? s.year : from.year); ; y++) {
        final d = _clamped(y, s.month, s.day);
        if (!d.isBefore(to)) break;
        if (!d.isBefore(s) && ok(d)) out.add(d);
      }
    case Repeat.weekly:
      var d = s;
      if (from.isAfter(s)) {
        final weeks = dayOf(from).difference(s).inDays ~/ 7;
        d = DateTime(s.year, s.month, s.day + 7 * weeks);
      }
      for (; d.isBefore(to); d = DateTime(d.year, d.month, d.day + 7)) {
        if (ok(d)) out.add(d);
      }
    default:
      if (ok(s)) out.add(s);
  }
  return out;
}

/// El primer día del mes de [d] y el del siguiente.
(DateTime, DateTime) monthOf(DateTime d) =>
    (DateTime(d.year, d.month), DateTime(d.year, d.month + 1));

extension Payments on Store {
  Iterable<Obj> get payments => objects.where((o) => o.kind == Kind.pagamento);

  /// Las categorías de pago que ya se usan, por orden alfabético.
  List<String> get paymentGroups {
    final set = <String>{
      for (final p in payments)
        if (p.group.isNotEmpty) p.group,
    };
    return set.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  /// Los pagos de las suscripciones activas entre [from] y [to], por fecha.
  List<PaymentDue> paymentsBetween(
    DateTime from,
    DateTime to, {
    String? space,
    DateTime? today,
  }) {
    final now = today ?? DateTime.now();
    final out = <PaymentDue>[];
    for (final p in payments) {
      if (!p.active || (space != null && p.space != space)) continue;
      for (final d in paymentDates(p, from, to)) {
        out.add(PaymentDue(p, d, paid: p.isPaid(d, now)));
      }
    }
    out.sort((a, b) {
      final c = a.date.compareTo(b.date);
      return c != 0 ? c : a.obj.title.compareTo(b.obj.title);
    });
    return out;
  }

  /// Los pagos del mes de [today].
  List<PaymentDue> paymentsOfMonth(DateTime today, {String? space}) {
    final (from, to) = monthOf(today);
    return paymentsBetween(from, to, space: space, today: today);
  }

  /// Marca (o desmarca) como pagado el pago de [p] del día [date].
  void setPaid(String id, DateTime date, bool paid) {
    final p = obj(id);
    if (p == null) return;
    final key = formatLocal(date, time: false);
    final set = p.paidDates;
    paid ? set.add(key) : set.remove(key);
    put(id, {'paid': set.toList()..sort()});
  }

  /// Crea una suscripción.
  Obj createPayment(
    String title, {
    required double amount,
    required DateTime start,
    String repeat = Repeat.monthly,
    String currency = 'EUR',
    bool autoRenew = false,
    String group = '',
    String provider = '',
    String? space,
  }) => createObj(
    Kind.pagamento,
    title: title,
    space: space,
    extra: {
      'amount': amount,
      'currency': currency,
      'start': formatLocal(start, time: false),
      'repeat': repeat,
      'allDay': true,
      'active': true,
      'autoRenew': autoRenew,
      'group': group,
      'provider': provider,
      'paid': const <String>[],
    },
  );
}

/// Suma por moneda: {'EUR': 45.97}.
Map<String, double> totalsByCurrency(Iterable<PaymentDue> list) {
  final out = <String, double>{};
  for (final p in list) {
    out[p.obj.currency] = (out[p.obj.currency] ?? 0) + p.amount;
  }
  return out;
}

/// «12,99 €», «$ 5.00», «1.234,50 €»: formato europeo para EUR.
String formatMoney(double v, [String currency = 'EUR']) {
  final cents = (v * 100).round();
  final neg = cents < 0;
  final abs = cents.abs();
  final whole = (abs ~/ 100).toString();
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => '.',
  );
  final n =
      '${neg ? '-' : ''}$grouped,${(abs % 100).toString().padLeft(2, '0')}';
  return switch (currency) {
    'EUR' => '$n €',
    'USD' => '\$ $n',
    'GBP' => '£ $n',
    _ => '$n $currency',
  };
}
