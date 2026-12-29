import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/notes.dart';
import '../data/payments.dart';
import '../data/store.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'shell.dart' show openObject;
import 'theme.dart';

const _months = [
  'gennaio',
  'febbraio',
  'marzo',
  'aprile',
  'maggio',
  'giugno',
  'luglio',
  'agosto',
  'settembre',
  'ottobre',
  'novembre',
  'dicembre',
];

String monthName(DateTime d) => _months[d.month - 1];

const _repeats = {
  Repeat.monthly: 'Ogni mese',
  Repeat.yearly: 'Ogni anno',
  Repeat.weekly: 'Ogni settimana',
  Repeat.none: 'Una volta',
};

const currencies = ['EUR', 'USD', 'GBP', 'CHF'];

double? parseAmount(String s) {
  var t = s.trim().replaceAll(RegExp(r'[^\d,.\-]'), '');
  // «1.234,50» o «1,234.50» o «12,99».
  if (t.contains(',') && t.contains('.')) {
    t = t.lastIndexOf(',') > t.lastIndexOf('.')
        ? t.replaceAll('.', '').replaceAll(',', '.')
        : t.replaceAll(',', '');
  } else {
    t = t.replaceAll(',', '.');
  }
  return double.tryParse(t);
}

/// «12,99 € · ogni mese, il 5» y si este mes está pagado.
String paymentSummary(Store store, Obj p, {DateTime? today}) {
  final now = today ?? DateTime.now();
  final start = p.start;
  final parts = <String>[formatMoney(p.amount, p.currency)];
  if (start != null) {
    parts.add(switch (p.repeat) {
      Repeat.monthly => 'ogni mese, il ${start.day}',
      Repeat.yearly => 'ogni anno, il ${start.day} ${monthName(start)}',
      Repeat.weekly => 'ogni settimana',
      _ => formatDate(start),
    });
  }
  if (!p.active) return '${parts.join(' · ')} · disdetto';
  final (from, to) = monthOf(now);
  final dates = paymentDates(p, from, to);
  if (dates.isNotEmpty) {
    final left = dates.where((d) => !p.isPaid(d, now));
    parts.add(left.isEmpty ? 'pagato questo mese' : 'da pagare');
  }
  return parts.join(' · ');
}

/// Los campos de un pago en su pantalla.
class PaymentFields extends StatefulWidget {
  const PaymentFields({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  State<PaymentFields> createState() => _PaymentFieldsState();
}

class _PaymentFieldsState extends State<PaymentFields> {
  late final _amount = TextEditingController(
    text: widget.obj.amount == 0
        ? ''
        : formatMoney(widget.obj.amount, 'X').replaceAll(' X', ''),
  );

  late final _provider = TextEditingController(text: widget.obj.provider);
  late final _group = TextEditingController(text: widget.obj.group);

  @override
  void dispose() {
    _amount.dispose();
    _provider.dispose();
    _group.dispose();
    super.dispose();
  }

  Widget _text(
    TextEditingController c,
    String hint,
    ValueChanged<String> onChanged,
  ) => TextField(
    controller: c,
    textCapitalization: TextCapitalization.sentences,
    style: const TextStyle(fontSize: 13),
    decoration: InputDecoration(
      isDense: true,
      border: InputBorder.none,
      hintText: hint,
      hintStyle: TextStyle(color: C.faint),
    ),
    onChanged: onChanged,
  );

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    final o = store.obj(widget.obj.id) ?? widget.obj;
    final start = o.start ?? DateTime.now();
    const v = TextStyle(fontSize: 13);

    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 104,
            child: Text(label, style: TextStyle(fontSize: 13, color: C.muted)),
          ),
          Expanded(child: value),
        ],
      ),
    );

    Widget menu(
      String current,
      Map<String, String> options,
      ValueChanged<String> onPick,
    ) => Align(
      alignment: Alignment.centerLeft,
      child: PopupMenuButton<String>(
        color: C.surface2,
        initialValue: current,
        onSelected: onPick,
        itemBuilder: (_) => [
          for (final e in options.entries)
            PopupMenuItem(value: e.key, child: Text(e.value)),
        ],
        child: Text(options[current] ?? current, style: v),
      ),
    );

    Future<DateTime?> pickDate(DateTime initial) => showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1970),
      lastDate: DateTime(2200),
    );

    final now = DateTime.now();
    final (from, to) = monthOf(now);
    final thisMonth = paymentDates(o, from, to);
    final next = [?o.nextPayment(now)];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        row(
          'Importo',
          TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'[\d,.]')),
            ],
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              isDense: true,
              border: InputBorder.none,
              hintText: '0,00',
              hintStyle: TextStyle(color: C.faint),
            ),
            onChanged: (s) {
              final a = parseAmount(s);
              if (a != null) store.updateObj(o.id, {'amount': a});
            },
          ),
        ),
        row(
          'Valuta',
          menu(o.currency, {
            for (final c in currencies) c: c,
          }, (c) => store.updateObj(o.id, {'currency': c})),
        ),
        row(
          'Frequenza',
          menu(
            _repeats.containsKey(o.repeat) ? o.repeat : Repeat.monthly,
            _repeats,
            (r) => store.updateObj(o.id, {'repeat': r}),
          ),
        ),
        row(
          o.repeat == Repeat.none ? 'Data' : 'Primo pagamento',
          Align(
            alignment: Alignment.centerLeft,
            child: GestureDetector(
              onTap: () async {
                final p = await pickDate(start);
                if (p != null) {
                  store.updateObj(o.id, {'start': formatLocal(p, time: false)});
                }
              },
              child: Text(formatDate(start), style: v),
            ),
          ),
        ),
        if (o.repeat != Repeat.none)
          row(
            'Fino al',
            Align(
              alignment: Alignment.centerLeft,
              child: GestureDetector(
                onTap: () async {
                  final p = await pickDate(o.until ?? now);
                  if (p != null) {
                    store.updateObj(o.id, {
                      'until': formatLocal(p, time: false),
                    });
                  }
                },
                onLongPress: () => store.updateObj(o.id, {'until': ''}),
                child: Text(
                  o.until == null ? 'Sempre' : formatDate(o.until!),
                  style: v.copyWith(color: o.until == null ? C.faint : C.text),
                ),
              ),
            ),
          ),
        row(
          'Attivo',
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: 28,
              child: FittedBox(
                child: Switch(
                  value: o.active,
                  activeThumbColor: C.bg,
                  activeTrackColor: C.accent,
                  onChanged: (a) => store.updateObj(o.id, {'active': a}),
                ),
              ),
            ),
          ),
        ),
        row(
          'Rinnovo automatico',
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: 28,
              child: FittedBox(
                child: Switch(
                  value: o.autoRenew,
                  activeThumbColor: C.bg,
                  activeTrackColor: C.accent,
                  onChanged: (a) => store.updateObj(o.id, {'autoRenew': a}),
                ),
              ),
            ),
          ),
        ),
        row(
          'Fornitore',
          _text(
            _provider,
            'Chi incassa',
            (t) => store.updateObj(o.id, {'provider': t.trim()}),
          ),
        ),
        row(
          'Categoria',
          _text(
            _group,
            'Software, Streaming…',
            (t) => store.updateObj(o.id, {'group': t.trim()}),
          ),
        ),
        if (o.group.isEmpty && store.paymentGroups.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: 104, bottom: 8),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final g in store.paymentGroups)
                  GestureDetector(
                    onTap: () {
                      _group.text = g;
                      store.updateObj(o.id, {'group': g});
                    },
                    child: GroupChip(g),
                  ),
              ],
            ),
          ),
        if (o.repeat != Repeat.none && o.amount > 0)
          row(
            'Costo',
            Text(
              '${formatMoney(o.monthlyCost, o.currency)} al mese · '
              '${formatMoney(o.annualCost, o.currency)} all\'anno',
              style: v,
            ),
          ),
        if (o.lastPayment(now) case final last?)
          row('Ultimo', Text(formatDate(last), style: v)),
        if (o.attention(now) case final why?)
          row('Attenzione', Text(why, style: v.copyWith(color: C.danger))),
        if (o.active && thisMonth.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'A ${monthName(now)}',
            style: TextStyle(fontSize: 13, color: C.muted),
          ),
          const SizedBox(height: 4),
          for (final d in thisMonth)
            _PaidRow(
              label: formatDate(d),
              amount: formatMoney(o.amount, o.currency),
              paid: o.isPaid(d, now),
              onTap: (paid) => store.setPaid(o.id, d, paid),
            ),
        ] else if (o.active && next.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Prossimo pagamento: ${formatDate(next.first)}',
            style: TextStyle(fontSize: 13, color: C.muted),
          ),
        ],
      ],
    );
  }
}

class _PaidRow extends StatelessWidget {
  const _PaidRow({
    required this.label,
    required this.amount,
    required this.paid,
    required this.onTap,
    this.oneLine = false,
  });
  final String label;
  final String amount;
  final bool paid;
  final ValueChanged<bool> onTap;

  /// En la tarjeta del feed (vista previa), una sola línea con «…».
  final bool oneLine;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      CheckSquare(checked: paid, size: 16, onTap: () => onTap(!paid)),
      const SizedBox(width: 6),
      Expanded(
        child: Text(
          label,
          maxLines: oneLine ? 1 : null,
          overflow: oneLine ? TextOverflow.ellipsis : null,
          style: TextStyle(
            fontSize: 14,
            color: paid ? C.faint : C.text,
            decoration: paid ? TextDecoration.lineThrough : null,
          ),
        ),
      ),
      Text(
        amount,
        style: TextStyle(fontSize: 14, color: paid ? C.faint : C.text),
      ),
    ],
  );
}

/// El cuerpo del widget «Da pagare»: lo que falta por pagar este mes, el
/// total, y lo ya pagado. Se marca como pagado desde aquí mismo.
class PaymentsDueBody extends StatelessWidget {
  const PaymentsDueBody({
    super.key,
    required this.store,
    this.space,
    this.compact = true,
    this.today,
  });
  final Store store;
  final String? space;
  final bool compact;
  final DateTime? today;

  @override
  Widget build(BuildContext context) {
    final now = today ?? DateTime.now();
    final month = store.paymentsOfMonth(now, space: space);
    final due = month.where((p) => !p.paid).toList();
    final paid = month.where((p) => p.paid).toList();
    final left = totalsByCurrency(due);
    final shown = compact ? due.take(5).toList() : due;
    final attention = store.payments
        .where((p) => space == null || p.space == space)
        .where((p) => p.attention(now) != null)
        .length;

    final total = left.isEmpty
        ? formatMoney(0)
        : left.entries.map((e) => formatMoney(e.value, e.key)).join(' + ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          total,
          style: const TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.5,
          ),
        ),
        Text(
          due.isEmpty
              ? (month.isEmpty
                    ? 'Nessun pagamento a ${monthName(now)}'
                    : 'Tutto pagato a ${monthName(now)}')
              : 'da pagare a ${monthName(now)} · ${due.length} '
                    '${due.length == 1 ? 'pagamento' : 'pagamenti'}',
          style: TextStyle(fontSize: 12.5, color: C.muted),
        ),
        if (shown.isNotEmpty) const SizedBox(height: 10),
        for (final p in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _PaidRow(
              label:
                  '${p.obj.title.isEmpty ? 'Senza titolo' : p.obj.title}'
                  ' · ${p.date.day} ${monthName(p.date).substring(0, 3)}',
              amount: formatMoney(p.amount, p.obj.currency),
              paid: false,
              oneLine: compact,
              onTap: (v) => store.setPaid(p.obj.id, p.date, v),
            ),
          ),
        if (due.length > shown.length)
          Text(
            '+ altri ${due.length - shown.length}',
            style: TextStyle(fontSize: 12, color: C.muted),
          ),
        if (paid.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            'Già pagati o addebitati: ${paid.length} · '
            '${totalsByCurrency(paid).entries.map((e) => formatMoney(e.value, e.key)).join(' + ')}',
            style: TextStyle(fontSize: 12, color: C.faint),
          ),
        ],
        if (attention > 0) ...[
          const SizedBox(height: 6),
          Text(
            '$attention da controllare',
            style: TextStyle(fontSize: 12, color: C.danger),
          ),
        ],
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: GestureDetector(
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => SubscriptionsScreen(space: space),
              ),
            ),
            child: Text(
              'Tutti gli abbonamenti ›',
              style: TextStyle(fontSize: 13, color: C.accent),
            ),
          ),
        ),
      ],
    );
  }
}

const _chipColors = [
  Color(0xFF7BD88F),
  Color(0xFF8AB4F8),
  Color(0xFFF28FAD),
  Color(0xFF5FD4C4),
  Color(0xFFC79BF2),
  Color(0xFFF6C177),
  Color(0xFF9CC7FF),
];

/// La categoría de un pago, con un color estable por nombre.
class GroupChip extends StatelessWidget {
  const GroupChip(this.name, {super.key});
  final String name;

  @override
  Widget build(BuildContext context) {
    if (name.isEmpty) return const SizedBox.shrink();
    final color =
        _chipColors[name.toLowerCase().codeUnits.fold(0, (a, b) => a + b) %
            _chipColors.length];
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(name, style: TextStyle(fontSize: 12, color: color)),
    );
  }
}

String _freq(Obj p) => switch (p.repeat) {
  Repeat.monthly => 'Mensile',
  Repeat.yearly => 'Annuale',
  Repeat.weekly => 'Settimanale',
  _ => 'Una volta',
};

/// Todas las suscripciones: activas, todas, las que piden atención, los
/// próximos pagos y por categoría, con lo que cuestan al mes y al año.
class SubscriptionsScreen extends StatelessWidget {
  const SubscriptionsScreen({super.key, this.space});
  final String? space;

  static const _tabs = [
    'Attivi',
    'Tutti',
    'Da controllare',
    'Prossimi pagamenti',
    'Per categoria',
  ];

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return DefaultTabController(
      length: _tabs.length,
      child: Scaffold(
        backgroundColor: C.bg,
        appBar: AppBar(
          backgroundColor: C.bg,
          title: const Text('Abbonamenti e pagamenti'),
          actions: [
            IconButton(
              tooltip: 'Nuovo pagamento',
              icon: const Ico(Ic.add),
              onPressed: () async {
                final o = store.createPayment(
                  '',
                  amount: 0,
                  start: DateTime.now(),
                  autoRenew: true,
                  space: space,
                );
                await openObject(context, o.id);
              },
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: C.text,
            unselectedLabelColor: C.muted,
            indicatorColor: C.text,
            dividerColor: C.border,
            tabs: [for (final t in _tabs) Tab(text: t)],
          ),
        ),
        body: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            final now = DateTime.now();
            final all =
                store.payments
                    .where((p) => space == null || p.space == space)
                    .toList()
                  ..sort(
                    (a, b) =>
                        a.title.toLowerCase().compareTo(b.title.toLowerCase()),
                  );
            final active = all.where((p) => p.active).toList();
            DateTime far(Obj p) => p.nextPayment(now) ?? DateTime(9999);
            final upcoming = [...active.where((p) => p.start != null)]
              ..sort((a, b) => far(a).compareTo(far(b)));
            return TabBarView(
              children: [
                _SubsList(items: active, now: now),
                _SubsList(items: all, now: now),
                _SubsList(
                  items: [
                    for (final p in active)
                      if (p.attention(now) != null) p,
                  ],
                  now: now,
                  empty: 'Tutto in ordine.',
                ),
                _SubsList(items: upcoming, now: now),
                _SubsList(items: active, now: now, grouped: true),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _SubsList extends StatelessWidget {
  const _SubsList({
    required this.items,
    required this.now,
    this.grouped = false,
    this.empty = 'Nessun abbonamento. Aggiungine uno con +.',
  });
  final List<Obj> items;
  final DateTime now;
  final bool grouped;
  final String empty;

  String _totals(List<Obj> list) {
    final live = list.where((p) => p.active);
    String sum(double Function(Obj) f) {
      final by = <String, double>{};
      for (final p in live) {
        by[p.currency] = (by[p.currency] ?? 0) + f(p);
      }
      if (by.isEmpty) return formatMoney(0);
      return by.entries.map((e) => formatMoney(e.value, e.key)).join(' + ');
    }

    return '${list.length} · ${sum((p) => p.monthlyCost)} al mese · '
        '${sum((p) => p.annualCost)} all\'anno';
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return Center(
        child: Text(empty, style: TextStyle(color: C.muted)),
      );
    }
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final sections = <(String?, List<Obj>)>[];
    if (grouped) {
      final by = <String, List<Obj>>{};
      for (final p in items) {
        by
            .putIfAbsent(
              p.group.isEmpty ? 'Senza categoria' : p.group,
              () => [],
            )
            .add(p);
      }
      final keys = by.keys.toList()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      for (final k in keys) {
        sections.add((k, by[k]!));
      }
    } else {
      sections.add((null, items));
    }

    final rows = <Widget>[
      for (final (title, list) in sections) ...[
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: Row(
              children: [
                GroupChip(title),
                const Spacer(),
                Text(
                  _totals(list),
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
              ],
            ),
          ),
        if (wide)
          _SubsTable(items: list, now: now)
        else
          for (final p in list) _SubTile(p: p, now: now),
      ],
    ];

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 16),
            children: rows,
          ),
        ),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: C.border)),
          ),
          child: Text(
            _totals(items),
            style: TextStyle(fontSize: 13, color: C.text2),
          ),
        ),
      ],
    );
  }
}

/// Una suscripción en el móvil.
class _SubTile extends StatelessWidget {
  const _SubTile({required this.p, required this.now});
  final Obj p;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final next = p.nextPayment(now);
    final why = p.attention(now);
    return InkWell(
      onTap: () => openObject(context, p.id),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    p.title.isEmpty ? 'Senza titolo' : p.title,
                    style: TextStyle(
                      fontSize: 15,
                      color: p.active ? C.text : C.faint,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      GroupChip(p.group),
                      Text(
                        [
                          _freq(p),
                          if (!p.active) 'disdetto',
                          if (next != null) 'prossimo ${formatDate(next)}',
                          if (p.provider.isNotEmpty) p.provider,
                        ].join(' · '),
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                    ],
                  ),
                  if (why != null) ...[
                    const SizedBox(height: 4),
                    Text(why, style: TextStyle(fontSize: 12, color: C.danger)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatMoney(p.amount, p.currency),
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (p.repeat != Repeat.monthly && p.monthlyCost > 0)
                  Text(
                    '${formatMoney(p.monthlyCost, p.currency)}/mese',
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                if (p.autoRenew)
                  Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Ico(Ic.autorenew, size: 14, color: C.accent),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Las suscripciones como tabla, en pantallas anchas.
class _SubsTable extends StatelessWidget {
  const _SubsTable({required this.items, required this.now});
  final List<Obj> items;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final head = TextStyle(fontSize: 12, color: C.muted);
    const cell = TextStyle(fontSize: 13);
    Widget h(String t, {bool right = false}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      child: Text(t, style: head, textAlign: right ? TextAlign.right : null),
    );
    Widget c(Widget w) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: w,
    );
    Widget t(String s, {bool right = false, Color? color}) => c(
      Text(
        s,
        style: cell.copyWith(color: color),
        textAlign: right ? TextAlign.right : null,
        overflow: TextOverflow.ellipsis,
      ),
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: MediaQuery.sizeOf(context).width - 12,
        ),
        child: Table(
          defaultVerticalAlignment: TableCellVerticalAlignment.middle,
          columnWidths: const {
            0: FixedColumnWidth(300),
            1: FixedColumnWidth(170),
            2: FixedColumnWidth(100),
            3: FixedColumnWidth(100),
            4: FixedColumnWidth(100),
            5: FixedColumnWidth(110),
            6: FixedColumnWidth(110),
            7: FixedColumnWidth(150),
            8: FixedColumnWidth(70),
            9: FixedColumnWidth(160),
          },
          border: TableBorder(horizontalInside: BorderSide(color: C.border)),
          children: [
            TableRow(
              children: [
                h('Nome'),
                h('Categoria'),
                h('Frequenza'),
                h('Importo', right: true),
                h('Al mese', right: true),
                h('All\'anno', right: true),
                h('Ultimo'),
                h('Prossimo'),
                h('Rinnovo'),
                h('Fornitore'),
              ],
            ),
            for (final p in items)
              TableRow(
                children: [
                  TableRowInkWell(
                    onTap: () => openObject(context, p.id),
                    child: t(
                      p.title.isEmpty ? 'Senza titolo' : p.title,
                      color: p.active ? null : C.faint,
                    ),
                  ),
                  c(
                    Align(
                      alignment: Alignment.centerLeft,
                      child: GroupChip(p.group),
                    ),
                  ),
                  t(_freq(p)),
                  t(formatMoney(p.amount, p.currency), right: true),
                  t(formatMoney(p.monthlyCost, p.currency), right: true),
                  t(formatMoney(p.annualCost, p.currency), right: true),
                  t(switch (p.lastPayment(now)) {
                    final d? => formatDate(d),
                    _ => '—',
                  }),
                  t(
                    p.attention(now) ??
                        switch (p.nextPayment(now)) {
                          final d? => formatDate(d),
                          _ => '—',
                        },
                    color: p.attention(now) != null ? C.danger : null,
                  ),
                  c(
                    Ico(
                      p.autoRenew ? Ic.checkCircle : Ic.radioButtonUnchecked,
                      size: 18,
                      color: p.autoRenew ? C.accent : C.faint,
                    ),
                  ),
                  t(p.provider.isEmpty ? '—' : p.provider),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
