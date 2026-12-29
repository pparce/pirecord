import 'notes.dart';
import 'store.dart';

/// El diario ([Kind.diario]): una página por día, con umore, texto y audio.
extension Diary on Store {
  /// Las páginas, de la más reciente a la más antigua.
  List<Obj> get diaryEntries {
    final list = objects.where((o) => o.kind == Kind.diario).toList()
      ..sort((a, b) {
        final c = (b.day ?? '').compareTo(a.day ?? '');
        return c != 0 ? c : b.created.compareTo(a.created);
      });
    return list;
  }

  /// La página de [day], si la hay.
  Obj? diaryOf(DateTime day) {
    final key = formatLocal(day, time: false);
    for (final o in objects) {
      if (o.kind == Kind.diario && o.day == key) return o;
    }
    return null;
  }

  /// La página de [day]; si no existe, la crea.
  Obj diaryFor(DateTime day, {String? space}) =>
      diaryOf(day) ??
      createObj(
        Kind.diario,
        title: diaryTitle(day),
        space: space,
        extra: {'day': formatLocal(day, time: false)},
      );

  void setMood(String id, int? mood) => put(id, {'mood': mood});

  /// Todo el texto de una página (para el resumen y la vista previa).
  String diaryText(Obj o) => [
    for (final b in blocksOf(o.id))
      if (b.kind == BlockKind.text && b.text.trim().isNotEmpty) b.text.trim(),
  ].join('\n');

  /// Lo que se ha escrito entre [from] y [to] (inclusive), en orden, para que
  /// el modelo local lo resuma.
  String diaryDigest(DateTime from, DateTime to) {
    final a = formatLocal(from, time: false), b = formatLocal(to, time: false);
    final out = StringBuffer();
    for (final o in diaryEntries.reversed) {
      final d = o.day ?? '';
      if (d.compareTo(a) < 0 || d.compareTo(b) > 0) continue;
      final text = diaryText(o);
      if (text.isEmpty && o.mood == null) continue;
      final flat = text.replaceAll(RegExp(r'\s+'), ' ');
      out.writeln(
        '$d${o.mood == null ? '' : ' (umore ${o.mood}/5)'}'
        '${flat.isEmpty ? '' : ': $flat'}',
      );
    }
    return out.toString().trim();
  }
}

/// Lo que se puede decir de un periodo sin IA: cuántos días se escribió, el
/// umore medio y cómo fue cada día.
class DiarySummary {
  DiarySummary(this.from, this.to, this.entries);
  final DateTime from, to;

  /// Página por día («aaaa-mm-dd»).
  final Map<String, Obj> entries;

  int get days => dayOf(to).difference(dayOf(from)).inDays + 1;
  int get written => entries.length;

  List<int> get moods => [
    for (final o in entries.values)
      if (o.mood != null) o.mood!,
  ];

  double? get averageMood =>
      moods.isEmpty ? null : moods.reduce((a, b) => a + b) / moods.length;

  /// El umore de cada día del periodo, en orden (null si no hay).
  List<(DateTime, int?)> get timeline => [
    for (var i = 0; i < days; i++)
      () {
        final d = DateTime(from.year, from.month, from.day + i);
        return (d, entries[formatLocal(d, time: false)]?.mood);
      }(),
  ];

  /// El mejor y el peor día (por umore), si hay umores distintos.
  (Obj best, Obj worst)? get extremes {
    final rated = entries.values.where((o) => o.mood != null).toList();
    if (rated.length < 2) return null;
    rated.sort((a, b) => a.mood!.compareTo(b.mood!));
    if (rated.first.mood == rated.last.mood) return null;
    return (rated.last, rated.first);
  }
}

DiarySummary diarySummary(Store store, DateTime from, DateTime to) {
  final a = formatLocal(from, time: false), b = formatLocal(to, time: false);
  return DiarySummary(dayOf(from), dayOf(to), {
    for (final o in store.diaryEntries.reversed)
      if (o.day case final d? when d.compareTo(a) >= 0 && d.compareTo(b) <= 0)
        d: o,
  });
}

/// Días seguidos con página, hasta hoy (o ayer, si hoy aún no hay).
int diaryStreak(Store store, DateTime today) {
  final days = {
    for (final o in store.diaryEntries)
      if (o.day != null) o.day!,
  };
  var d = dayOf(today);
  if (!days.contains(formatLocal(d, time: false))) {
    d = DateTime(d.year, d.month, d.day - 1);
  }
  var n = 0;
  while (days.contains(formatLocal(d, time: false))) {
    n++;
    d = DateTime(d.year, d.month, d.day - 1);
  }
  return n;
}

const moodFaces = ['😣', '😕', '😐', '🙂', '😄'];
const moodLabels = ['Pessima', 'Così così', 'Normale', 'Buona', 'Ottima'];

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
const _days = [
  'Lunedì',
  'Martedì',
  'Mercoledì',
  'Giovedì',
  'Venerdì',
  'Sabato',
  'Domenica',
];

/// «Lunedì 14 dicembre».
String diaryTitle(DateTime d) =>
    '${_days[d.weekday - 1]} ${d.day} ${_months[d.month - 1]}';

/// «Dicembre 2026».
String monthTitle(DateTime d) {
  final m = _months[d.month - 1];
  return '${m[0].toUpperCase()}${m.substring(1)} ${d.year}';
}
