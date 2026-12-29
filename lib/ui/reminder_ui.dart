import 'package:flutter/material.dart';

import '../data/habits.dart';
import '../data/notes.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'theme.dart';

String _two(int n) => n.toString().padLeft(2, '0');

/// «Oggi 15:30», «Domani 09:00», «Ieri 10:00» o «12 dic 15:30».
String formatReminder(DateTime at, {DateTime? now}) {
  final today = dayOf(now ?? DateTime.now());
  final time = '${_two(at.hour)}:${_two(at.minute)}';
  final day = switch (dayOf(at).difference(today).inDays) {
    0 => 'Oggi',
    1 => 'Domani',
    -1 => 'Ieri',
    _ => formatDate(at),
  };
  return '$day $time';
}

/// «tra 25 min», «tra 3 h», «tra 2 giorni»; `null` si ya pasó.
String? untilReminder(DateTime at, {DateTime? now}) {
  final d = at.difference(now ?? DateTime.now());
  if (d.isNegative) return null;
  if (d.inMinutes < 1) return 'tra meno di un minuto';
  if (d.inMinutes < 60) return 'tra ${d.inMinutes} min';
  if (d.inHours < 24) {
    final m = d.inMinutes % 60;
    return m == 0 || d.inHours >= 6
        ? 'tra ${d.inHours} h'
        : 'tra ${d.inHours} h $m min';
  }
  final days = (d.inHours / 24).round();
  return days == 1 ? 'tra 1 giorno' : 'tra $days giorni';
}

String _hm(DateTime d) => '${_two(d.hour)}:${_two(d.minute)}';

/// La regla de un aviso que se repite: «Ogni giorno alle 09:00», «Ogni lunedì
/// alle 09:00», «Lun, Mer alle 08:30»… `null` si no se repite.
String? reminderRule(Obj o) {
  final at = o.remind;
  if (at == null) return null;
  final t = 'alle ${_hm(at)}';
  return switch (o.remindRepeat) {
    Repeat.daily => 'Ogni giorno $t',
    Repeat.weekdays => 'Giorni feriali $t',
    Repeat.weekly => 'Ogni ${weekdayNames[at.weekday - 1]} $t',
    Repeat.days when o.remindDays.isNotEmpty =>
      '${weekdaysLabel(o.remindDays)} $t',
    Repeat.monthly => 'Il ${at.day} di ogni mese $t',
    Repeat.yearly => 'Ogni anno il ${at.day}/${_two(at.month)} $t',
    _ => null,
  };
}

/// Lo que se ve de un aviso en una línea: «Oggi 15:30 · tra 2 h», o con la
/// regla si se repite («Ogni giorno alle 09:00 · tra 3 h»). `active` es falso
/// si ya salió y no vuelve.
({String text, bool active})? reminderSummary(Obj o, {DateTime? now}) {
  final at = o.remind;
  if (at == null) return null;
  final t = now ?? DateTime.now();
  final rule = reminderRule(o);
  final next = nextReminder(o, t);
  if (rule != null) {
    return (
      text: [rule, if (next != null) untilReminder(next, now: t)!].join(' · '),
      active: next != null,
    );
  }
  final until = untilReminder(at, now: t);
  return (
    text: [formatReminder(at, now: t), until ?? 'già notificata'].join(' · '),
    active: until != null,
  );
}

/// Lo elegido en [pickReminder]: una hora, o `null` para quitar el aviso.
class ReminderChoice {
  const ReminderChoice(this.at);
  final DateTime? at;
}

/// Cuándo avisar: un temporizador (dentro de 10 min, 1 h…), un momento típico
/// (esta tarde, mañana por la mañana) o una fecha y hora a elegir. `null` si se
/// cierra sin elegir.
Future<ReminderChoice?> pickReminder(
  BuildContext context, {
  DateTime? current,
}) async {
  final now = DateTime.now();
  final timers = [
    (const Duration(minutes: 10), '10 min'),
    (const Duration(minutes: 30), '30 min'),
    (const Duration(hours: 1), '1 ora'),
    (const Duration(hours: 3), '3 ore'),
  ];
  final evening = DateTime(now.year, now.month, now.day, 20);
  final tomorrow = DateTime(now.year, now.month, now.day + 1, 9);
  final choice = await showModalBottomSheet<Object>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Eyebrow('Notificami'),
            if (current != null) ...[
              const SizedBox(height: 6),
              Text(
                'Ora: ${formatReminder(current)}',
                style: TextStyle(fontSize: 13, color: C.muted),
              ),
            ],
            const SizedBox(height: 14),
            Text('Tra', style: TextStyle(fontSize: 13, color: C.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (d, label) in timers)
                  Pill(
                    label,
                    icon: Ic.timer,
                    onTap: () => Navigator.pop(context, d),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            if (now.isBefore(evening.subtract(const Duration(minutes: 30))))
              _Option(
                icon: Ic.bell,
                label: 'Stasera alle 20:00',
                onTap: () => Navigator.pop(context, evening),
              ),
            _Option(
              icon: Ic.bell,
              label: 'Domani alle 09:00',
              onTap: () => Navigator.pop(context, tomorrow),
            ),
            _Option(
              icon: Ic.calendarMonthOutlined,
              label: 'Scegli data e ora…',
              onTap: () => Navigator.pop(context, 'pick'),
            ),
            if (current != null)
              _Option(
                icon: Ic.bellOff,
                label: 'Togli la notifica',
                color: C.danger,
                onTap: () => Navigator.pop(context, 'remove'),
              ),
          ],
        ),
      ),
    ),
  );
  switch (choice) {
    case Duration d:
      return ReminderChoice(DateTime.now().add(d));
    case DateTime at:
      return ReminderChoice(at);
    case 'remove':
      return const ReminderChoice(null);
    case 'pick' when context.mounted:
      final at = await pickDateTime(
        context,
        current ?? DateTime(now.year, now.month, now.day, now.hour + 1),
      );
      return at == null ? null : ReminderChoice(at);
  }
  return null;
}

/// Fecha y luego hora (en 24 h).
Future<DateTime?> pickDateTime(BuildContext context, DateTime initial) async {
  final now = DateTime.now();
  final d = await showDatePicker(
    context: context,
    initialDate: initial.isBefore(now) ? now : initial,
    firstDate: dayOf(now),
    lastDate: DateTime(now.year + 10),
  );
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initial),
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// Elegir el aviso de [o] y guardarlo.
Future<void> editReminder(BuildContext context, Obj o) async {
  final store = context.store;
  final r = await pickReminder(context, current: o.remind);
  if (r == null) return;
  store.setReminder(o.id, r.at);
  if (r.at == null) {
    store.setReminderRepeat(o.id, Repeat.none);
  } else if (o.kind == Kind.abitudine && o.remindRepeat == Repeat.none) {
    // Un hábito avisa los días que toca.
    final days = o.habitDays;
    days.length == 7
        ? store.setReminderRepeat(o.id, Repeat.daily)
        : store.setReminderRepeat(o.id, Repeat.days, days: days);
  }
  final rule = reminderRule(store.obj(o.id) ?? o);
  if (rule != null && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Ti avviso: ${rule.toLowerCase()}'),
          duration: const Duration(seconds: 2),
        ),
      );
    return;
  }
  if (r.at != null && context.mounted) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Ti avviso ${formatReminder(r.at!).toLowerCase()}'
            '${switch (untilReminder(r.at!)) {
              final u? => ' ($u)',
              null => '',
            }}',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    required this.icon,
    required this.label,
    required this.onTap,
    this.color,
  });
  final IconGlyph icon;
  final String label;
  final VoidCallback onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(10),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        children: [
          Ico(icon, size: 20, color: color ?? C.text2),
          const SizedBox(width: 12),
          Text(label, style: TextStyle(fontSize: 15, color: color ?? C.text)),
        ],
      ),
    ),
  );
}

/// Las filas «Notifica» y, si hay aviso, «Ripeti» en las propiedades de una
/// nota (en las de tipo Notifica, «Quando», y las primeras).
class ReminderRow extends StatelessWidget {
  const ReminderRow({super.key, required this.obj});
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final sum = reminderSummary(obj);
    final at = obj.remind;
    Widget row(String label, Widget child, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          SizedBox(
            width: 84,
            child: Text(label, style: TextStyle(fontSize: 13, color: C.muted)),
          ),
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onTap,
              child: child,
            ),
          ),
        ],
      ),
    );
    final off = sum == null || !sum.active;
    return Column(
      children: [
        row(
          obj.kind == Kind.notifica ? 'Quando' : 'Notifica',
          Row(
            children: [
              Ico(
                at != null && off ? Ic.bellOff : Ic.bell,
                size: 14,
                color: off ? C.faint : C.accent,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  sum?.text ?? 'Nessuna · tocca per aggiungerla',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: off ? C.faint : C.text),
                ),
              ),
            ],
          ),
          () => editReminder(context, obj),
        ),
        if (at != null)
          row(
            'Ripeti',
            Row(
              children: [
                Ico(
                  Ic.repeatRounded,
                  size: 14,
                  color: obj.remindRepeat == Repeat.none ? C.faint : C.accent,
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    obj.remindRepeat == Repeat.days
                        ? weekdaysLabel(obj.remindDays)
                        : Repeat.label(obj.remindRepeat),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      color: obj.remindRepeat == Repeat.none ? C.faint : C.text,
                    ),
                  ),
                ),
              ],
            ),
            () => editReminderRepeat(context, obj),
          ),
      ],
    );
  }
}

/// Elegir cada cuánto se repite el aviso de [o] y guardarlo.
Future<void> editReminderRepeat(BuildContext context, Obj o) async {
  final store = context.store;
  final at = o.remind;
  if (at == null) return;
  String hint(String r) => switch (r) {
    Repeat.weekly => 'Ogni ${weekdayNames[at.weekday - 1]}',
    Repeat.monthly => 'Il ${at.day} di ogni mese',
    Repeat.yearly => 'Ogni anno il ${at.day}/${_two(at.month)}',
    Repeat.days => 'Scegli i giorni della settimana…',
    _ => Repeat.label(r),
  };
  final choice = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Eyebrow('Ripeti alle ${_hm(at)}'),
            const SizedBox(height: 8),
            for (final r in Repeat.reminder)
              _Option(
                icon: r == o.remindRepeat
                    ? Ic.radioButtonChecked
                    : Ic.radioButtonOff,
                label: hint(r),
                color: r == o.remindRepeat ? C.accent : C.text,
                onTap: () => Navigator.pop(context, r),
              ),
          ],
        ),
      ),
    ),
  );
  if (choice == null || !context.mounted) return;
  if (choice == Repeat.days) {
    final days = await pickWeekdays(
      context,
      title: 'Avvisami nei giorni',
      initial: o.remindDays.isNotEmpty
          ? o.remindDays
          : (o.kind == Kind.abitudine ? o.habitDays : [at.weekday]),
    );
    if (days == null || days.isEmpty) return;
    store.setReminderRepeat(o.id, Repeat.days, days: days);
    return;
  }
  store.setReminderRepeat(o.id, choice);
}

/// Elegir días de la semana (al menos uno). `null` si se cancela.
Future<List<int>?> pickWeekdays(
  BuildContext context, {
  required String title,
  required List<int> initial,
}) {
  var days = {...initial};
  return showDialog<List<int>>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        backgroundColor: C.surface,
        title: Text(title, style: const TextStyle(fontSize: 17)),
        content: WeekdayToggles(
          days: days.toList(),
          onChanged: (d) => setState(() => days = {...d}),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text('Annulla', style: TextStyle(color: C.muted)),
          ),
          TextButton(
            onPressed: days.isEmpty
                ? null
                : () => Navigator.pop(context, days.toList()..sort()),
            child: const Text('OK'),
          ),
        ],
      ),
    ),
  );
}

/// Los siete días (L M M G V S D), cada uno se enciende o se apaga.
class WeekdayToggles extends StatelessWidget {
  const WeekdayToggles({
    super.key,
    required this.days,
    required this.onChanged,
    this.size = 34,
  });
  final List<int> days;
  final ValueChanged<List<int>> onChanged;
  final double size;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var d = 1; d <= 7; d++)
        Padding(
          padding: EdgeInsets.only(right: d < 7 ? 6 : 0),
          child: Semantics(
            button: true,
            selected: days.contains(d),
            label: weekdayNames[d - 1],
            excludeSemantics: true,
            child: GestureDetector(
              onTap: () {
                final next = {...days};
                next.contains(d) ? next.remove(d) : next.add(d);
                onChanged(next.toList()..sort());
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: size,
                height: size,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: days.contains(d) ? C.accent : Colors.transparent,
                  border: Border.all(
                    color: days.contains(d) ? C.accent : C.borderStrong,
                  ),
                ),
                child: Text(
                  weekdayShort[d - 1],
                  style: TextStyle(
                    fontSize: size * 0.38,
                    fontWeight: FontWeight.w600,
                    color: days.contains(d) ? C.bg : C.text2,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

/// Un aviso que llega con la app abierta: alerta en el centro, con «Apri».
Future<bool> showReminderAlert(BuildContext context, Obj o) async {
  final body = context.store.reminderBody(o);
  final open = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      backgroundColor: C.surface,
      icon: Ico(Ic.bell, size: 28, color: C.accent),
      title: Text(
        o.title.trim().isEmpty ? Kind.label(o.kind) : o.title.trim(),
        textAlign: TextAlign.center,
        style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      ),
      content: body.isEmpty
          ? null
          : Text(
              body,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, color: C.text2),
            ),
      actionsAlignment: MainAxisAlignment.center,
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Chiudi'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Apri'),
        ),
      ],
    ),
  );
  return open ?? false;
}
