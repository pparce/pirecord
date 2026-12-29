import 'package:flutter/material.dart';

import '../data/habits.dart';
import '../data/notes.dart';
import '../data/store.dart';
import 'common.dart';
import 'icons.dart';
import 'reminder_ui.dart';
import 'theme.dart';

/// Las propiedades de un hábito: qué días toca, si hoy está hecho, la serie y
/// el historial de las últimas semanas (se toca un día para marcarlo).
class HabitFields extends StatelessWidget {
  const HabitFields({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final o = obj;
    final today = dayOf(DateTime.now());
    final due = habitDue(o, today);
    final done = habitDone(o, today);
    final streak = habitStreak(o, today);
    final best = habitBestStreak(o);
    final rate = habitRate(o, today);
    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        row(
          'Giorni',
          Align(
            alignment: Alignment.centerLeft,
            child: WeekdayToggles(
              days: o.habitDays,
              size: 28,
              onChanged: (d) {
                if (d.isNotEmpty) store.setHabitDays(o.id, d);
              },
            ),
          ),
        ),
        row(
          'Oggi',
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => store.toggleHabit(o.id, today),
            child: Row(
              children: [
                CheckSquare(checked: done, size: 16),
                const SizedBox(width: 8),
                Text(
                  done
                      ? 'Fatto'
                      : due
                      ? 'Da fare'
                      : 'Oggi non tocca',
                  style: TextStyle(
                    fontSize: 13,
                    color: done || due ? C.text : C.faint,
                  ),
                ),
              ],
            ),
          ),
        ),
        row(
          'Serie',
          Row(
            children: [
              Ico(Ic.fire, size: 14, color: streak > 0 ? C.accent : C.faint),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  [
                    streak == 1 ? '1 giorno' : '$streak giorni',
                    if (best > streak) 'record $best',
                    if (rate != null) '${(rate * 100).round()}% in 30 giorni',
                  ].join(' · '),
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        HabitHistory(store: store, obj: o, today: today),
      ],
    );
  }
}

/// Las últimas [weeks] semanas, una columna por semana (de lunes a domingo):
/// lleno si se hizo, con borde si tocaba, apagado si no tocaba.
class HabitHistory extends StatelessWidget {
  const HabitHistory({
    super.key,
    required this.store,
    required this.obj,
    required this.today,
    this.weeks = 16,
  });
  final Store store;
  final Obj obj;
  final DateTime today;
  final int weeks;

  @override
  Widget build(BuildContext context) {
    final monday = DateTime(
      today.year,
      today.month,
      today.day - today.weekday + 1,
    );
    final first = DateTime(
      monday.year,
      monday.month,
      monday.day - 7 * (weeks - 1),
    );
    return LayoutBuilder(
      builder: (context, box) {
        const gap = 4.0;
        final cell = ((box.maxWidth - gap * (weeks - 1)) / weeks).clamp(
          8.0,
          22.0,
        );
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var w = 0; w < weeks; w++)
              Padding(
                padding: EdgeInsets.only(right: w < weeks - 1 ? gap : 0),
                child: Column(
                  children: [
                    for (var d = 0; d < 7; d++)
                      () {
                        final day = DateTime(
                          first.year,
                          first.month,
                          first.day + w * 7 + d,
                        );
                        final future = day.isAfter(today);
                        final done = habitDone(obj, day);
                        final due = habitDue(obj, day);
                        return Padding(
                          padding: EdgeInsets.only(bottom: d < 6 ? gap : 0),
                          child: GestureDetector(
                            onTap: future
                                ? null
                                : () => store.toggleHabit(obj.id, day),
                            child: Tooltip(
                              message: formatDate(day),
                              child: Container(
                                width: cell,
                                height: cell,
                                decoration: BoxDecoration(
                                  color: done
                                      ? C.accent
                                      : future
                                      ? Colors.transparent
                                      : due
                                      ? C.surface3
                                      : C.surface,
                                  borderRadius: BorderRadius.circular(
                                    cell * 0.3,
                                  ),
                                  border: day == today
                                      ? Border.all(color: C.text2)
                                      : null,
                                ),
                              ),
                            ),
                          ),
                        );
                      }(),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}

/// En la tarjeta de Home: los últimos siete días (se tocan para marcarlos) y
/// la serie.
class HabitWeekStrip extends StatelessWidget {
  const HabitWeekStrip({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final today = dayOf(DateTime.now());
    final streak = habitStreak(obj, today);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            for (var i = 6; i >= 0; i--)
              () {
                final d = DateTime(today.year, today.month, today.day - i);
                final done = habitDone(obj, d);
                final due = habitDue(obj, d);
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => store.toggleHabit(obj.id, d),
                    child: Column(
                      children: [
                        Text(
                          weekdayShort[d.weekday - 1],
                          style: TextStyle(
                            fontSize: 10.5,
                            color: i == 0 ? C.text : C.faint,
                            fontWeight: i == 0 ? FontWeight.w600 : null,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Container(
                          width: 20,
                          height: 20,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: done ? C.accent : Colors.transparent,
                            border: done
                                ? null
                                : Border.all(
                                    color: due ? C.borderAccent : C.border,
                                  ),
                          ),
                          child: done
                              ? Ico(Ic.check, size: 13, color: C.bg)
                              : null,
                        ),
                      ],
                    ),
                  ),
                );
              }(),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Ico(Ic.fire, size: 13, color: streak > 0 ? C.accent : C.faint),
            const SizedBox(width: 5),
            Expanded(
              child: Text(
                [
                  streak == 1 ? '1 giorno di fila' : '$streak giorni di fila',
                  weekdaysLabel(obj.habitDays).toLowerCase(),
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
