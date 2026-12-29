import 'notes.dart';
import 'store.dart';

/// Hábitos ([Kind.abitudine]): los días que toca son [Obj.habitDays] y los
/// hechos, [Obj.habitLog] («aaaa-mm-dd»).
extension Habits on Store {
  Obj createHabit(String title, {String? space, List<int>? days}) => createObj(
    Kind.abitudine,
    title: title,
    space: space,
    extra: {
      'days': days ?? const [1, 2, 3, 4, 5, 6, 7],
      'log': const <String>[],
    },
  );

  /// Marca o desmarca [day] como hecho.
  void toggleHabit(String id, DateTime day, {bool? done}) {
    final o = obj(id);
    if (o == null) return;
    final key = formatLocal(day, time: false);
    final log = o.habitLog.toSet();
    final on = done ?? !log.contains(key);
    on ? log.add(key) : log.remove(key);
    put(id, {'log': log.toList()..sort()});
  }

  void setHabitDays(String id, List<int> days) => put(id, {
    'days': ({...days}.toList()..sort()),
  });
}

bool habitDue(Obj o, DateTime day) => o.habitDays.contains(day.weekday);

bool habitDone(Obj o, DateTime day) =>
    o.habitLog.contains(formatLocal(day, time: false));

/// Días seguidos que toca y se han hecho, hasta hoy. Si hoy toca y aún no está
/// hecho, no rompe la serie (todavía hay tiempo): se cuenta desde ayer.
int habitStreak(Obj o, DateTime today) {
  final log = o.habitLog.toSet();
  if (log.isEmpty) return 0;
  var d = dayOf(today);
  if (!log.contains(formatLocal(d, time: false))) {
    d = DateTime(d.year, d.month, d.day - 1);
  }
  var n = 0;
  for (var i = 0; i < 3660; i++) {
    final due = o.habitDays.contains(d.weekday);
    final done = log.contains(formatLocal(d, time: false));
    if (done) {
      n++;
    } else if (due) {
      break;
    }
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return n;
}

/// La serie más larga de la historia.
int habitBestStreak(Obj o) {
  final log = o.habitLog.map(parseLocal).whereType<DateTime>().toList()..sort();
  if (log.isEmpty) return 0;
  final done = {for (final d in log) formatLocal(d, time: false)};
  var best = 0, cur = 0;
  for (var d = log.first; !d.isAfter(log.last);) {
    if (done.contains(formatLocal(d, time: false))) {
      cur++;
      if (cur > best) best = cur;
    } else if (o.habitDays.contains(d.weekday)) {
      cur = 0;
    }
    d = DateTime(d.year, d.month, d.day + 1);
  }
  return best;
}

/// De los últimos [days] días (hoy incluido) que tocaban, cuántos se hicieron
/// (0–1). `null` si no tocaba ninguno.
double? habitRate(Obj o, DateTime today, {int days = 30}) {
  var due = 0, done = 0;
  final t = dayOf(today);
  for (var i = 0; i < days; i++) {
    final d = DateTime(t.year, t.month, t.day - i);
    if (!habitDue(o, d)) continue;
    due++;
    if (habitDone(o, d)) done++;
  }
  return due == 0 ? null : done / due;
}

const weekdayShort = ['L', 'M', 'M', 'G', 'V', 'S', 'D'];
const weekdayNames = [
  'lunedì',
  'martedì',
  'mercoledì',
  'giovedì',
  'venerdì',
  'sabato',
  'domenica',
];

/// «Ogni giorno», «Giorni feriali», «Lun, Mer, Ven».
String weekdaysLabel(List<int> days) {
  final s = {...days};
  if (s.length == 7) return 'Ogni giorno';
  if (s.length == 5 && s.every((d) => d <= 5)) return 'Giorni feriali';
  if (s.length == 2 && s.containsAll(const [6, 7])) return 'Nel weekend';
  if (s.isEmpty) return 'Nessun giorno';
  final sorted = s.toList()..sort();
  return [
    for (final d in sorted)
      '${weekdayNames[d - 1][0].toUpperCase()}${weekdayNames[d - 1].substring(1, 3)}',
  ].join(', ');
}
