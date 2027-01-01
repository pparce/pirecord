import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../data/store.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'shell.dart' show openObject;
import 'state_view.dart';
import 'theme.dart';

/// Las vistas del calendario.
enum CalView {
  month('Mese'),
  week('Settimana'),
  day('Giorno'),
  agenda('Agenda');

  const CalView(this.label);
  final String label;
}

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
const _wdShort = ['Lun', 'Mar', 'Mer', 'Gio', 'Ven', 'Sab', 'Dom'];
const _wdLong = [
  'lunedì',
  'martedì',
  'mercoledì',
  'giovedì',
  'venerdì',
  'sabato',
  'domenica',
];

String _hm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// «10:00 – 11:30», «Tutto il giorno» o «Scadenza».
String occTime(Occurrence o) {
  if (o.isTask) return 'Scadenza';
  if (o.obj.kind == Kind.progetto) return 'Scadenza del progetto';
  if (o.obj.kind == Kind.obiettivo) return 'Scadenza dell\'obiettivo';
  if (o.allDay) return 'Tutto il giorno';
  if (o.end == o.start) return _hm(o.start);
  final sameDay =
      dayOf(o.start) == dayOf(o.end.subtract(const Duration(minutes: 1)));
  return sameDay
      ? '${_hm(o.start)} – ${_hm(o.end)}'
      : '${_hm(o.start)} – ${o.end.day} ${_months[o.end.month - 1].substring(0, 3)} ${_hm(o.end)}';
}

String dayTitle(DateTime d) {
  final today = dayOf(DateTime.now());
  final diff = dayOf(d).difference(today).inDays;
  final base = '${_wdLong[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';
  return switch (diff) {
    0 => 'Oggi · $base',
    1 => 'Domani · $base',
    -1 => 'Ieri · $base',
    _ => d.year == today.year ? base : '$base ${d.year}',
  };
}

DateTime _monday(DateTime d) =>
    dayOf(d).subtract(Duration(days: d.weekday - 1));

/// Crear un evento el día [day] (a [hour], o a la próxima hora en punto si es
/// hoy, o a las 9) y abrirlo.
Future<void> createEvent(
  BuildContext context, {
  DateTime? day,
  int? hour,
  bool allDay = false,
  String? space,
}) async {
  final now = DateTime.now();
  final d = dayOf(day ?? now);
  final h = hour ?? (d == dayOf(now) ? math.min(now.hour + 1, 23) : 9);
  final start = DateTime(d.year, d.month, d.day, h);
  final o = context.store.createObj(
    Kind.evento,
    space: space,
    extra: {
      'allDay': allDay,
      'start': formatLocal(start, time: !allDay),
      'end': allDay
          ? formatLocal(start, time: false)
          : formatLocal(start.add(const Duration(hours: 1))),
      'repeat': Repeat.none,
    },
  );
  await openObject(context, o.id);
}

/// La pestaña Calendario: mes, semana, día y agenda, con los eventos (y sus
/// repeticiones) y las tareas con fecha.
class CalendarPage extends StatefulWidget {
  const CalendarPage({
    super.key,
    required this.space,
    required this.day,
    required this.spacePicker,
  });

  final ValueNotifier<String?> space;

  /// El día elegido (lo usa también el «+» de la barra).
  final ValueNotifier<DateTime> day;
  final Widget spacePicker;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  CalView _view = CalView.month;
  int _agendaDays = 60;

  DateTime get _day => widget.day.value;
  set _day(DateTime d) => widget.day.value = dayOf(d);

  void _shift(int dir) {
    final d = _day;
    _day = switch (_view) {
      CalView.month => () {
        final m = DateTime(d.year, d.month + dir, 1);
        final last = DateTime(m.year, m.month + 1, 0).day;
        return DateTime(m.year, m.month, math.min(d.day, last));
      }(),
      CalView.week => d.add(Duration(days: 7 * dir)),
      CalView.day => d.add(Duration(days: dir)),
      CalView.agenda => d.add(Duration(days: 30 * dir)),
    };
  }

  String get _period {
    final d = _day;
    switch (_view) {
      case CalView.month:
        return '${_months[d.month - 1]} ${d.year}';
      case CalView.week:
        final a = _monday(d), b = a.add(const Duration(days: 6));
        return a.month == b.month
            ? '${a.day} – ${b.day} ${_months[b.month - 1]} ${b.year}'
            : '${a.day} ${_months[a.month - 1].substring(0, 3)} – '
                  '${b.day} ${_months[b.month - 1].substring(0, 3)} ${b.year}';
      case CalView.day:
        return dayTitle(d);
      case CalView.agenda:
        return 'Da ${d.day} ${_months[d.month - 1]}';
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: Listenable.merge([store, widget.space, widget.day]),
      builder: (context, _) {
        final space = widget.space.value;
        final bottom = MediaQuery.paddingOf(context).bottom + 24;
        final header = Padding(
          padding: const EdgeInsets.fromLTRB(16, 28, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Calendario',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.5,
                      ),
                    ),
                  ),
                  widget.spacePicker,
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _period,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  _IconBtn(
                    icon: Ic.chevronLeft,
                    tooltip: 'Precedente',
                    onTap: () => _shift(-1),
                  ),
                  const SizedBox(width: 4),
                  Pill('Oggi', height: 32, onTap: () => _day = DateTime.now()),
                  const SizedBox(width: 4),
                  _IconBtn(
                    icon: Ic.chevronRight,
                    tooltip: 'Successivo',
                    onTap: () => _shift(1),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final v in CalView.values) ...[
                      Pill(
                        v.label,
                        selected: _view == v,
                        onTap: () => setState(() => _view = v),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        );

        Widget swipe(Widget child) => GestureDetector(
          behavior: HitTestBehavior.translucent,
          onHorizontalDragEnd: (d) {
            final v = d.primaryVelocity ?? 0;
            if (v.abs() > 300) _shift(v < 0 ? 1 : -1);
          },
          child: child,
        );

        final body = switch (_view) {
          CalView.month => ListView(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
            children: [
              swipe(
                _MonthGrid(
                  store: store,
                  space: space,
                  day: _day,
                  onPick: (d) => _day = d,
                  onOpenDay: (d) => setState(() {
                    _day = d;
                    _view = CalView.day;
                  }),
                  onNew: (d) => createEvent(context, day: d, space: space),
                ),
              ),
              const SizedBox(height: 16),
              _DayList(store: store, space: space, day: _day),
            ],
          ),
          CalView.week || CalView.day => swipe(
            _TimeGrid(
              key: ValueKey(_view),
              store: store,
              space: space,
              days: _view == CalView.day
                  ? [_day]
                  : [
                      for (var i = 0; i < 7; i++)
                        _monday(_day).add(Duration(days: i)),
                    ],
              selected: _day,
              bottom: bottom,
              onPickDay: (d) => setState(() {
                _day = d;
                _view = CalView.day;
              }),
              onNew: (d, h, allDay) => createEvent(
                context,
                day: d,
                hour: h,
                allDay: allDay,
                space: space,
              ),
            ),
          ),
          CalView.agenda => _Agenda(
            store: store,
            space: space,
            from: _day,
            days: _agendaDays,
            bottom: bottom,
            onMore: () => setState(() => _agendaDays += 60),
          ),
        };

        return Constrained(
          maxWidth: 960,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Expanded(child: body),
            ],
          ),
        );
      },
    );
  }
}

class _IconBtn extends StatelessWidget {
  const _IconBtn({required this.icon, required this.onTap, this.tooltip});
  final IconGlyph icon;
  final VoidCallback onTap;
  final String? tooltip;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: tooltip ?? '',
    child: Material(
      color: Colors.transparent,
      shape: CircleBorder(side: BorderSide(color: C.borderAccent)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Ico(icon, size: 20, color: C.text),
        ),
      ),
    ),
  );
}

// ---------------------------------------------------------------------------- mes

class _MonthGrid extends StatelessWidget {
  const _MonthGrid({
    required this.store,
    required this.space,
    required this.day,
    required this.onPick,
    required this.onOpenDay,
    required this.onNew,
  });
  final Store store;
  final String? space;
  final DateTime day;
  final ValueChanged<DateTime> onPick;
  final ValueChanged<DateTime> onOpenDay;
  final ValueChanged<DateTime> onNew;

  @override
  Widget build(BuildContext context) {
    final first = DateTime(day.year, day.month, 1);
    final start = _monday(first);
    final last = DateTime(day.year, day.month + 1, 0);
    final weeks = ((last.difference(start).inDays + 1) / 7).ceil();
    final end = start.add(Duration(days: weeks * 7));
    final occ = store.agenda(start, end, space: space);
    final today = dayOf(DateTime.now());

    return LayoutBuilder(
      builder: (context, c) {
        final cellW = c.maxWidth / 7;
        final roomy = cellW >= 84;
        final cellH = roomy ? 96.0 : 56.0;
        return Column(
          children: [
            Row(
              children: [
                for (final w in _wdShort)
                  SizedBox(
                    width: cellW,
                    child: Text(
                      w,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            for (var w = 0; w < weeks; w++)
              Row(
                children: [
                  for (var i = 0; i < 7; i++)
                    () {
                      final d = start.add(Duration(days: w * 7 + i));
                      final items = occ.where((o) => o.on(d)).toList();
                      final inMonth = d.month == day.month;
                      final isSel = d == dayOf(day);
                      final isToday = d == today;
                      return SizedBox(
                        width: cellW,
                        height: cellH,
                        child: Semantics(
                          button: true,
                          label:
                              '${d.day} ${_months[d.month - 1]}, ${items.length} elementi',
                          child: InkWell(
                            borderRadius: BorderRadius.circular(10),
                            onTap: () => isSel ? onOpenDay(d) : onPick(d),
                            onLongPress: () => onNew(d),
                            child: Container(
                              margin: const EdgeInsets.all(1.5),
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: isSel ? C.surface3 : null,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSel ? C.borderAccent : C.divider,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: roomy
                                    ? CrossAxisAlignment.start
                                    : CrossAxisAlignment.center,
                                children: [
                                  Container(
                                    width: 24,
                                    height: 24,
                                    alignment: Alignment.center,
                                    decoration: isToday
                                        ? BoxDecoration(
                                            color: C.accent,
                                            shape: BoxShape.circle,
                                          )
                                        : null,
                                    child: Text(
                                      '${d.day}',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: isToday || isSel
                                            ? FontWeight.w700
                                            : FontWeight.w400,
                                        color: isToday
                                            ? C.bg
                                            : inMonth
                                            ? C.text
                                            : C.faint,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  if (roomy)
                                    ..._labels(items)
                                  else if (items.isNotEmpty)
                                    Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        for (final o in items.take(3))
                                          Container(
                                            width: 5,
                                            height: 5,
                                            margin: const EdgeInsets.symmetric(
                                              horizontal: 1.5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: o.isTask
                                                  ? C.muted
                                                  : C.accent,
                                              shape: BoxShape.circle,
                                            ),
                                          ),
                                      ],
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }(),
                ],
              ),
          ],
        );
      },
    );
  }

  List<Widget> _labels(List<Occurrence> items) {
    const max = 3;
    final shown = items.length > max ? items.take(max - 1) : items;
    return [
      for (final o in shown)
        Container(
          width: double.infinity,
          margin: const EdgeInsets.only(bottom: 2),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
          decoration: BoxDecoration(
            color: o.isTask ? C.surface2 : C.accent.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(4),
          ),
          child: Text(
            o.obj.title.isEmpty ? 'Senza titolo' : o.obj.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 10.5,
              color: o.isTask ? C.text3 : C.text,
              decoration: o.isTask && o.obj.done
                  ? TextDecoration.lineThrough
                  : null,
            ),
          ),
        ),
      if (items.length > max)
        Text(
          '+${items.length - max + 1}',
          style: TextStyle(fontSize: 10.5, color: C.muted),
        ),
    ];
  }
}

/// Lo del día elegido, debajo del mes.
class _DayList extends StatelessWidget {
  const _DayList({required this.store, required this.space, required this.day});
  final Store store;
  final String? space;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final d = dayOf(day);
    final items = store.agenda(d, d.add(const Duration(days: 1)), space: space);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Eyebrow(dayTitle(d)),
        const SizedBox(height: 8),
        if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'Niente in programma. Tieni premuto un giorno o usa «+» per '
              'aggiungere un evento.',
              style: TextStyle(fontSize: 13, color: C.muted),
            ),
          )
        else
          for (final o in items) OccTile(store: store, occ: o),
      ],
    );
  }
}

/// Una fila de evento o tarea (en el día, la agenda…). Tocar la abre.
class OccTile extends StatelessWidget {
  const OccTile({super.key, required this.store, required this.occ});
  final Store store;
  final Occurrence occ;

  @override
  Widget build(BuildContext context) {
    final o = occ.obj;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Panel(
        radius: 14,
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        onTap: () => openObject(context, o.id),
        child: Row(
          children: [
            if (occ.isTask)
              CheckSquare(
                checked: o.done,
                size: 16,
                onTap: () => store.updateObj(o.id, {'done': !o.done}),
              )
            else
              Container(
                width: 4,
                height: 32,
                decoration: BoxDecoration(
                  color: C.accent,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    o.title.isEmpty ? 'Senza titolo' : o.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: o.done ? C.faint : C.text,
                      decoration: o.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    occTime(occ),
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                ],
              ),
            ),
            if (!occ.isTask && o.repeat != Repeat.none)
              Padding(
                padding: EdgeInsets.only(left: 8),
                child: Ico(Ic.repeatRounded, size: 16, color: C.muted),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------- semana / día

class _TimeGrid extends StatefulWidget {
  const _TimeGrid({
    super.key,
    required this.store,
    required this.space,
    required this.days,
    required this.selected,
    required this.bottom,
    required this.onPickDay,
    required this.onNew,
  });
  final Store store;
  final String? space;
  final List<DateTime> days;
  final DateTime selected;
  final double bottom;
  final ValueChanged<DateTime> onPickDay;
  final void Function(DateTime day, int hour, bool allDay) onNew;

  @override
  State<_TimeGrid> createState() => _TimeGridState();
}

class _TimeGridState extends State<_TimeGrid> {
  static const _hourH = 52.0;
  static const _gutter = 44.0;
  late final _scroll = ScrollController(initialScrollOffset: _startOffset());

  /// Al abrir: desde un poco antes del primer evento con hora; si no hay, desde
  /// ahora (si es de día y hoy se ve) o desde las 8.
  double _startOffset() {
    final days = widget.days;
    final occ = widget.store
        .agenda(
          days.first,
          days.last.add(const Duration(days: 1)),
          space: widget.space,
        )
        .where((o) => !o.allDay && !o.isTask);
    final now = DateTime.now();
    double hour = 8;
    if (occ.isNotEmpty) {
      hour = occ
          .map((o) => o.start.hour + o.start.minute / 60)
          .reduce(math.min);
    } else if (days.contains(dayOf(now)) && now.hour >= 7 && now.hour <= 20) {
      hour = now.hour.toDouble();
    }
    return _hourH * math.max(0, hour - 1);
  }

  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // La línea de «ahora» se mueve.
    _tick = Timer.periodic(
      const Duration(minutes: 1),
      (_) => mounted ? setState(() {}) : null,
    );
  }

  @override
  void dispose() {
    _tick?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final days = widget.days;
    final from = days.first, to = days.last.add(const Duration(days: 1));
    final occ = widget.store.agenda(from, to, space: widget.space);
    final today = dayOf(DateTime.now());
    final now = DateTime.now();

    return LayoutBuilder(
      builder: (context, c) {
        final colW = (c.maxWidth - 32 - _gutter) / days.length;
        final allDay = [
          for (final d in days)
            occ.where((o) => (o.allDay || o.isTask) && o.on(d)).toList(),
        ];
        final rows = allDay.fold(0, (m, l) => math.max(m, l.length));

        Widget dayHeader(DateTime d) {
          final isToday = d == today;
          final isSel = d == dayOf(widget.selected);
          return InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => widget.onPickDay(d),
            child: SizedBox(
              width: colW,
              child: Column(
                children: [
                  Text(
                    days.length == 1
                        ? _wdLong[d.weekday - 1]
                        : _wdShort[d.weekday - 1],
                    style: TextStyle(fontSize: 11, color: C.muted),
                  ),
                  const SizedBox(height: 2),
                  Container(
                    width: 28,
                    height: 28,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: isToday ? C.accent : null,
                      shape: BoxShape.circle,
                      border: isSel && !isToday
                          ? Border.all(color: C.borderAccent)
                          : null,
                    ),
                    child: Text(
                      '${d.day}',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: isToday ? C.bg : C.text,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const SizedBox(width: _gutter),
                  for (final d in days) dayHeader(d),
                ],
              ),
              const SizedBox(height: 6),
              // Fila de «todo el día»: eventos de día entero y tareas.
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: _gutter,
                    child: Padding(
                      padding: EdgeInsets.only(top: 4),
                      child: Text(
                        'giorno',
                        style: TextStyle(fontSize: 10, color: C.faint),
                      ),
                    ),
                  ),
                  for (var i = 0; i < days.length; i++)
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onLongPress: () => widget.onNew(days[i], 9, true),
                      child: Container(
                        width: colW,
                        constraints: BoxConstraints(
                          minHeight: 26,
                          maxHeight: math.min(rows, 3) * 24.0 + 4,
                        ),
                        padding: const EdgeInsets.symmetric(horizontal: 1),
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              for (final o in allDay[i])
                                _Chip(occ: o, store: widget.store),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Divider(height: 8, color: C.divider),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: EdgeInsets.only(bottom: widget.bottom),
                  child: SizedBox(
                    height: _hourH * 24,
                    child: Stack(
                      children: [
                        // Horas y líneas.
                        for (var h = 0; h < 24; h++)
                          Positioned(
                            top: h * _hourH,
                            left: 0,
                            right: 0,
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                  width: _gutter,
                                  child: Transform.translate(
                                    offset: const Offset(0, -7),
                                    child: Text(
                                      h == 0
                                          ? ''
                                          : '${h.toString().padLeft(2, '0')}:00',
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: C.faint,
                                      ),
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: Divider(height: 1, color: C.divider),
                                ),
                              ],
                            ),
                          ),
                        // Tocar un hueco: evento nuevo a esa hora.
                        for (var i = 0; i < days.length; i++)
                          Positioned(
                            left: _gutter + i * colW,
                            width: colW,
                            top: 0,
                            bottom: 0,
                            child: GestureDetector(
                              behavior: HitTestBehavior.translucent,
                              onLongPressStart: (d) => widget.onNew(
                                days[i],
                                (d.localPosition.dy ~/ _hourH).clamp(0, 23),
                                false,
                              ),
                              onDoubleTapDown: (d) => widget.onNew(
                                days[i],
                                (d.localPosition.dy ~/ _hourH).clamp(0, 23),
                                false,
                              ),
                              child: const SizedBox.expand(),
                            ),
                          ),
                        // Los eventos con hora, en carriles si se solapan.
                        for (var i = 0; i < days.length; i++)
                          ..._timed(occ, days[i], i, colW),
                        // Ahora.
                        for (var i = 0; i < days.length; i++)
                          if (days[i] == today)
                            Positioned(
                              left: _gutter + i * colW - 4,
                              width: colW + 4,
                              top: (now.hour + now.minute / 60) * _hourH - 4,
                              child: IgnorePointer(
                                child: Row(
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: C.danger,
                                        shape: BoxShape.circle,
                                      ),
                                    ),
                                    Expanded(
                                      child: Container(
                                        height: 1.5,
                                        color: C.danger,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _timed(
    List<Occurrence> occ,
    DateTime day,
    int col,
    double colW,
  ) {
    final d0 = day, d1 = day.add(const Duration(days: 1));
    final items = occ.where((o) => !o.allDay && !o.isTask && o.on(day)).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    // Carriles: cada uno en el primero libre; el ancho se reparte entre los que
    // coinciden en el mismo grupo.
    final lanes = <DateTime>[];
    final laneOf = <Occurrence, int>{};
    final groups = <List<Occurrence>>[];
    DateTime? groupEnd;
    for (final o in items) {
      final s = o.start.isBefore(d0) ? d0 : o.start;
      var e = o.end.isAfter(d1) ? d1 : o.end;
      if (e.difference(s).inMinutes < 20) {
        e = s.add(const Duration(minutes: 20));
      }
      if (groupEnd == null || !s.isBefore(groupEnd)) {
        groups.add([]);
        lanes.clear();
        groupEnd = e;
      } else if (e.isAfter(groupEnd)) {
        groupEnd = e;
      }
      var lane = lanes.indexWhere((end) => !s.isBefore(end));
      if (lane < 0) {
        lanes.add(e);
        lane = lanes.length - 1;
      } else {
        lanes[lane] = e;
      }
      laneOf[o] = lane;
      groups.last.add(o);
    }
    final out = <Widget>[];
    for (final g in groups) {
      final n = g.map((o) => laneOf[o]!).fold(0, math.max) + 1;
      for (final o in g) {
        final s = o.start.isBefore(d0) ? d0 : o.start;
        final e = o.end.isAfter(d1) ? d1 : o.end;
        final top = s.difference(d0).inMinutes / 60 * _hourH;
        final h = math.max(e.difference(s).inMinutes / 60 * _hourH, 22.0);
        final w = colW / n;
        out.add(
          Positioned(
            left: _gutter + col * colW + laneOf[o]! * w + 1,
            width: w - 2,
            top: top + 1,
            height: h - 2,
            child: _Block(occ: o),
          ),
        );
      }
    }
    return out;
  }
}

class _Block extends StatelessWidget {
  const _Block({required this.occ});
  final Occurrence occ;

  @override
  Widget build(BuildContext context) => Material(
    color: Color.alphaBlend(C.accent.withValues(alpha: 0.22), C.surface),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(6),
      side: BorderSide(color: C.accent.withValues(alpha: 0.5)),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: () => openObject(context, occ.obj.id),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(5, 3, 4, 2),
        child: Text.rich(
          TextSpan(
            children: [
              TextSpan(
                text: occ.obj.title.isEmpty ? 'Senza titolo' : occ.obj.title,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              TextSpan(
                text: '\n${_hm(occ.start)}',
                style: TextStyle(color: C.text3),
              ),
            ],
          ),
          // En columnas estrechas se corta, no se parte letra a letra.
          softWrap: false,
          overflow: TextOverflow.clip,
          style: TextStyle(fontSize: 11, color: C.text, height: 1.25),
        ),
      ),
    ),
  );
}

class _Chip extends StatelessWidget {
  const _Chip({required this.occ, required this.store});
  final Occurrence occ;
  final Store store;

  @override
  Widget build(BuildContext context) {
    final o = occ.obj;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: occ.isTask
            ? C.surface2
            : Color.alphaBlend(C.accent.withValues(alpha: 0.22), C.surface),
        borderRadius: BorderRadius.circular(5),
        child: InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () => openObject(context, o.id),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
            child: Row(
              children: [
                if (occ.isTask) ...[
                  GestureDetector(
                    onTap: () => store.updateObj(o.id, {'done': !o.done}),
                    child: Ico(
                      o.done
                          ? Ic.checkBoxRounded
                          : Ic.checkBoxOutlineBlankRounded,
                      size: 13,
                      color: C.text3,
                    ),
                  ),
                  const SizedBox(width: 3),
                ],
                Expanded(
                  child: Text(
                    o.title.isEmpty ? 'Senza titolo' : o.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: o.done ? C.faint : C.text,
                      decoration: o.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------- agenda

class _Agenda extends StatelessWidget {
  const _Agenda({
    required this.store,
    required this.space,
    required this.from,
    required this.days,
    required this.bottom,
    required this.onMore,
  });
  final Store store;
  final String? space;
  final DateTime from;
  final int days;
  final double bottom;
  final VoidCallback onMore;

  @override
  Widget build(BuildContext context) {
    final start = dayOf(from);
    final items = store.agenda(
      start,
      start.add(Duration(days: days)),
      space: space,
    );
    // Tareas sin hacer de días anteriores: arriba, como «In ritardo».
    final today = dayOf(DateTime.now());
    final late = start.isAfter(today)
        ? const <Occurrence>[]
        : store
              .agenda(DateTime(2000), start, space: space)
              .where((o) => o.isTask && !o.obj.done)
              .toList();
    final byDay = <DateTime, List<Occurrence>>{};
    for (final o in items) {
      // Un evento de varios días sale en cada uno de ellos.
      var d = dayOf(o.start).isBefore(start) ? start : dayOf(o.start);
      while (d.isBefore(o.end) || d == dayOf(o.start)) {
        if (!d.isBefore(start.add(Duration(days: days)))) break;
        (byDay[d] ??= []).add(o);
        d = d.add(const Duration(days: 1));
        if (!o.allDay) break;
      }
    }
    final keys = byDay.keys.toList()..sort();
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 0, 16, bottom),
      children: [
        if (late.isNotEmpty) ...[
          const Eyebrow('In ritardo'),
          const SizedBox(height: 8),
          for (final o in late) OccTile(store: store, occ: o),
          const SizedBox(height: 12),
        ],
        if (keys.isEmpty && late.isEmpty)
          StateView(
            title: 'Nessun evento nei prossimi giorni',
            subtitle: 'Usa «+» o detta «Venerdì alle 11 medico».',
            minHeight: MediaQuery.sizeOf(context).height * 0.55,
          ),
        for (final d in keys) ...[
          Eyebrow(dayTitle(d)),
          const SizedBox(height: 8),
          for (final o in byDay[d]!) OccTile(store: store, occ: o),
          const SizedBox(height: 12),
        ],
        Center(child: Pill('Mostra altri giorni', onTap: onMore)),
      ],
    );
  }
}

// ---------------------------------------------------------------------------- en la nota

/// Las filas de un evento en su pantalla: cuándo, todo el día y repetición.
class EventFields extends StatelessWidget {
  const EventFields({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final o = obj;
    final start = o.start ?? DateTime.now();
    final end =
        o.end ?? (o.allDay ? start : start.add(const Duration(hours: 1)));
    const v = TextStyle(fontSize: 13);

    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: TextStyle(fontSize: 13, color: C.muted)),
          ),
          Expanded(child: value),
        ],
      ),
    );

    Future<DateTime?> pickDate(DateTime initial) => showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1970),
      lastDate: DateTime(2200),
    );
    Future<TimeOfDay?> pickTime(DateTime initial) => showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(initial),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );

    void save(DateTime s, DateTime e, {bool? allDay}) {
      final all = allDay ?? o.allDay;
      if (all) {
        if (dayOf(e).isBefore(dayOf(s))) e = s;
      } else if (!e.isAfter(s)) {
        e = s.add(const Duration(hours: 1));
      }
      store.updateObj(o.id, {
        'allDay': all,
        'start': formatLocal(s, time: !all),
        'end': formatLocal(e, time: !all),
      });
    }

    Widget dateTime(DateTime d, ValueChanged<DateTime> onChanged) => Row(
      children: [
        GestureDetector(
          onTap: () async {
            final p = await pickDate(d);
            if (p != null) {
              onChanged(DateTime(p.year, p.month, p.day, d.hour, d.minute));
            }
          },
          child: Text(formatDate(d), style: v),
        ),
        if (!o.allDay) ...[
          const SizedBox(width: 12),
          GestureDetector(
            onTap: () async {
              final t = await pickTime(d);
              if (t != null) {
                onChanged(DateTime(d.year, d.month, d.day, t.hour, t.minute));
              }
            },
            child: Text(_hm(d), style: v),
          ),
        ],
      ],
    );

    return Column(
      children: [
        row(
          'Tutto il giorno',
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: 28,
              child: FittedBox(
                child: Switch(
                  value: o.allDay,
                  activeThumbColor: C.bg,
                  activeTrackColor: C.accent,
                  onChanged: (all) => save(
                    all
                        ? dayOf(start)
                        : DateTime(start.year, start.month, start.day, 9),
                    all
                        ? dayOf(end)
                        : DateTime(start.year, start.month, start.day, 10),
                    allDay: all,
                  ),
                ),
              ),
            ),
          ),
        ),
        row(
          'Inizio',
          dateTime(start, (s) {
            // Mover el inicio mueve el evento entero (conserva la duración).
            save(s, s.add(end.difference(start)));
          }),
        ),
        row('Fine', dateTime(end, (e) => save(start, e))),
        row(
          'Ripeti',
          Align(
            alignment: Alignment.centerLeft,
            child: PopupMenuButton<String>(
              color: C.surface2,
              initialValue: o.repeat,
              onSelected: (r) => store.updateObj(o.id, {'repeat': r}),
              itemBuilder: (_) => [
                for (final r in Repeat.all)
                  PopupMenuItem(value: r, child: Text(Repeat.label(r))),
              ],
              child: Text(
                Repeat.label(o.repeat),
                style: v.copyWith(
                  color: o.repeat == Repeat.none ? C.faint : C.text,
                ),
              ),
            ),
          ),
        ),
        if (o.repeat != Repeat.none)
          row(
            'Fino al',
            GestureDetector(
              onTap: () async {
                final p = await pickDate(o.until ?? start);
                if (p != null) {
                  store.updateObj(o.id, {'until': formatLocal(p, time: false)});
                }
              },
              onLongPress: () => store.updateObj(o.id, {'until': null}),
              child: Text(
                o.until == null ? 'Per sempre' : formatDate(o.until!),
                style: v.copyWith(color: o.until == null ? C.faint : C.text),
              ),
            ),
          ),
      ],
    );
  }
}

/// «Domani · 10:00 – 11:00», para la tarjeta del evento.
String eventSummary(Obj o) {
  final s = o.start;
  if (s == null) return '';
  final occ = occurrencesOf(o, s, s.add(const Duration(days: 1)));
  final when = formatDue(formatLocal(s, time: false));
  if (occ.isEmpty) return when;
  final t = occTime(occ.first);
  return [
    when,
    t,
    if (o.repeat != Repeat.none) Repeat.label(o.repeat).toLowerCase(),
  ].join(' · ');
}
