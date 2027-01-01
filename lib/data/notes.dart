import 'payments.dart';
import 'record.dart';
import 'store.dart';

/// Tipos de objeto que se ven en la pantalla principal.
abstract final class Kind {
  static const nota = 'nota';
  static const lista = 'lista';
  static const task = 'task';
  static const tabella = 'tabella';
  static const immagine = 'immagine';
  static const widget = 'widget';
  static const evento = 'evento';

  /// Suscripción o pago recurrente (lib/data/payments.dart).
  static const pagamento = 'pagamento';

  /// Un dibujo a mano (bloque [BlockKind.drawing]).
  static const disegno = 'disegno';

  /// Una grabación de voz (bloque [BlockKind.audio]).
  static const audio = 'audio';

  /// Un aviso: el título (y el primer texto) salen como notificación a la hora
  /// de [Obj.remind]. Cualquier otra nota también puede llevar uno.
  static const notifica = 'notifica';

  /// Un hábito: se marca cada día que toca ([Obj.habitDays]); los días hechos
  /// van en `log` (ver lib/data/habits.dart).
  static const abitudine = 'abitudine';

  /// Un objetivo: fecha límite, aviso y pasos (checklist). Se ven en la pestaña
  /// Obiettivi, no en Home (lib/data/goals.dart).
  static const obiettivo = 'obiettivo';

  /// Una página del diario que tuvo la app hasta la 4103. Ya no se crean; las
  /// que haya se ven como una nota más.
  static const diario = 'diario';

  /// Un proyecto (de casa, de trabajo, a largo plazo…): tipo, estado, fecha
  /// límite, pasos (checklist) y las notas que se le vinculan (`project`).
  /// Ver lib/data/projects.dart.
  static const progetto = 'progetto';

  /// Una carpeta: agrupa notas (`folder` en cada una). En Home sale como una
  /// tarjeta más; sus notas solo se ven al abrirla.
  static const cartella = 'cartella';

  static const all = [
    nota,
    lista,
    task,
    tabella,
    immagine,
    widget,
    evento,
    pagamento,
    disegno,
    audio,
    notifica,
    abitudine,
    obiettivo,
    diario,
    progetto,
    cartella,
  ];

  static String label(String kind) => switch (kind) {
    nota => 'Nota',
    lista => 'Lista',
    task => 'Task',
    tabella => 'Tabella',
    immagine => 'Immagine',
    widget => 'Widget',
    evento => 'Evento',
    pagamento => 'Pagamento',
    disegno => 'Disegno',
    audio => 'Audio',
    notifica => 'Notifica',
    abitudine => 'Abitudine',
    obiettivo => 'Obiettivo',
    diario => 'Diario',
    progetto => 'Progetto',
    cartella => 'Cartella',
    _ => kind,
  };
}

/// Tipos de bloque dentro de un objeto.
abstract final class BlockKind {
  static const text = 'text';
  static const table = 'table';
  static const checklist = 'checklist';
  static const image = 'image';
  static const widget = 'widget';

  /// Un campo para copiar: `text` tal cual, con su botón, y un nombre (`label`).
  static const copy = 'copy';

  /// Trazos a mano, como vectores: `strokes` (ver lib/ui/drawing.dart) y
  /// `ratio` (alto / ancho del lienzo).
  static const drawing = 'drawing';

  /// Audio grabado: `audio` (base64), `mime` y `ms` (duración).
  static const audio = 'audio';
}

/// El espacio por defecto tiene un id fijo: así, si dos dispositivos lo crean cada
/// uno por su cuenta antes de enlazarse, al sincronizar se funden en uno.
const defaultSpaceId = 'space-personale';

/// Vista tipada de un objeto (registro `type: obj`).
class Obj {
  Obj(this.rec);
  final Rec rec;

  String get id => rec.id;
  String get kind => rec['kind'] as String? ?? Kind.nota;
  String get title => rec['title'] as String? ?? '';
  String get space => rec['space'] as String? ?? defaultSpaceId;
  int get created => (rec['created'] as num?)?.toInt() ?? rec.updatedMillis;
  List<String> get tags => ((rec['tags'] as List?) ?? const []).cast<String>();
  String? get link => rec['link'] as String?;

  /// Posición elegida a mano (índice fraccionario; menor = antes), o `null` en
  /// notas de antes de poder ordenarlas.
  String? get order {
    final o = rec['order'];
    return o is String && o.isNotEmpty ? o : null;
  }

  /// La carpeta en la que está (id de una nota [Kind.cartella]), o `null`.
  String? get folder {
    final f = rec['folder'];
    return f is String && f.isNotEmpty ? f : null;
  }

  /// Protegida: se abre solo con la huella (o el PIN del sistema) o la
  /// contraseña; en la lista, la tarjeta sale difuminada.
  bool get locked => rec['locked'] == true;

  /// Fijada: sale la primera, también dentro de su categoría.
  bool get pinned => rec['pinned'] == true;

  /// Las categorías de la nota (registros `type: category`); puede estar en
  /// varias. `cats` es la lista; las notas de antes solo tienen `cat`.
  List<String> get categories {
    final l = rec['cats'];
    if (l is List) {
      return l.whereType<String>().where((c) => c.isNotEmpty).toList();
    }
    final c = rec['cat'];
    return c is String && c.isNotEmpty ? [c] : const [];
  }

  /// La primera categoría, o `null` si no tiene.
  String? get category {
    final c = categories;
    return c.isEmpty ? null : c.first;
  }

  // Task
  bool get done => rec['done'] == true;
  String? get due => rec['due'] as String?;
  int get priority => (rec['priority'] as num?)?.toInt() ?? 1;

  // Widget
  String get source => rec['source'] as String? ?? Kind.task;
  List<WidgetFilter> get filters => [
    for (final f in (rec['filters'] as List?) ?? const [])
      WidgetFilter.fromJson((f as Map).cast<String, Object?>()),
  ];
  String get sort => rec['sort'] as String? ?? 'priority';
  String get view => rec['view'] as String? ?? 'list';

  // Evento: 'start' y 'end' en hora local, «aaaa-mm-ddThh:mm» (o «aaaa-mm-dd» si
  // es de todo el día); se repite según [repeat] hasta [until] (incluido).
  bool get allDay => rec['allDay'] == true;
  DateTime? get start => parseLocal(rec['start'] as String?);
  DateTime? get end => parseLocal(rec['end'] as String?);
  String get repeat => rec['repeat'] as String? ?? Repeat.none;
  DateTime? get until => parseLocal(rec['until'] as String?);

  /// Cuándo avisar, en hora local («aaaa-mm-ddThh:mm»), en cualquier tipo de
  /// nota. Cada dispositivo enlazado programa su propia notificación.
  DateTime? get remind => parseLocal(rec['remind'] as String?);

  /// Cada cuánto se repite el aviso ([Repeat], o [Repeat.days] con
  /// [remindDays]). [remind] es la primera vez y da la hora.
  String get remindRepeat => rec['remindRepeat'] as String? ?? Repeat.none;

  /// Con [Repeat.days]: los días de la semana (1 = lunes … 7 = domingo).
  List<int> get remindDays => _weekdays(rec['remindDays']);

  // Abitudine: los días de la semana que toca (todos si no se eligió) y los
  // días hechos («aaaa-mm-dd»).
  List<int> get habitDays {
    final d = _weekdays(rec['days']);
    return d.isEmpty ? const [1, 2, 3, 4, 5, 6, 7] : d;
  }

  List<String> get habitLog =>
      ((rec['log'] as List?) ?? const []).whereType<String>().toList();

  /// El proyecto al que pertenece esta nota (id de un [Kind.progetto]).
  String? get project {
    final p = rec['project'];
    return p is String && p.isNotEmpty ? p : null;
  }

  // Progetto: tipo («Casa», «Lavoro»…), estado y fecha límite («aaaa-mm-dd»).
  String? get projectType {
    final t = rec['ptype'];
    return t is String && t.trim().isNotEmpty ? t.trim() : null;
  }

  String get projectStatus => rec['pstatus'] as String? ?? 'attivo';
  String? get deadline => rec['deadline'] as String?;

  // Obiettivo (también `deadline` y `done`): en pausa y qué día se alcanzó.
  bool get paused => rec['paused'] == true;
  String? get doneAt => rec['doneAt'] as String?;
}

List<int> _weekdays(Object? v) => {
  for (final d in (v as List?) ?? const [])
    if (d is num && d >= 1 && d <= 7) d.toInt(),
}.toList()..sort();

/// La próxima vez que avisa [o] después de [after] (`null` si no hay: sin aviso,
/// ya pasó y no se repite, es una tarea hecha o un objetivo en pausa).
DateTime? nextReminder(Obj o, DateTime after) {
  final anchor = o.remind;
  if (anchor == null || o.done || o.paused) return null;
  return nextRepeat(anchor, o.remindRepeat, after, days: o.remindDays);
}

/// La primera repetición de [anchor] (incluida) estrictamente después de
/// [after], según [repeat]. Las mensuales del 31 se saltan los meses sin 31.
DateTime? nextRepeat(
  DateTime anchor,
  String repeat,
  DateTime after, {
  List<int> days = const [],
}) {
  if (repeat == Repeat.none || !Repeat.reminder.contains(repeat)) {
    return anchor.isAfter(after) ? anchor : null;
  }
  if (repeat == Repeat.days && days.isEmpty) {
    return anchor.isAfter(after) ? anchor : null;
  }
  bool fits(DateTime d) => switch (repeat) {
    Repeat.daily => true,
    Repeat.weekdays => d.weekday <= 5,
    Repeat.weekly => d.weekday == anchor.weekday,
    Repeat.days => days.contains(d.weekday),
    Repeat.monthly => d.day == anchor.day,
    Repeat.yearly => d.day == anchor.day && d.month == anchor.month,
    _ => false,
  };
  // Día a día desde el primero posible (como mucho 4 años: el 29 de febrero).
  final first = after.isAfter(anchor) ? after : anchor;
  for (var i = 0; i < 1500; i++) {
    final d = DateTime(
      first.year,
      first.month,
      first.day + i,
      anchor.hour,
      anchor.minute,
    );
    if (fits(d) && d.isAfter(after) && !d.isBefore(anchor)) return d;
  }
  return null;
}

/// Los avisos pendientes después de [now], del más próximo al más lejano (como
/// mucho [limit]: iOS no deja programar más de 64). Las tareas hechas no avisan.
List<(Obj, DateTime)> upcomingReminders(
  Iterable<Obj> objs,
  DateTime now, {
  int limit = 50,
}) {
  final out = [
    for (final o in objs)
      if (nextReminder(o, now) case final at?) (o, at),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return out.length > limit ? out.sublist(0, limit) : out;
}

/// Una notificación que hay que programar en el sistema para el aviso de [obj]:
/// sale en [at] y, con [match], se repite sola (cada día a esa hora, cada
/// semana ese día…). [key] la distingue (un aviso de varios días de la semana
/// es una por día) y da el id de la notificación.
class ReminderSlot {
  const ReminderSlot(this.key, this.obj, this.at, {this.match});
  final String key;
  final Obj obj;
  final DateTime at;

  /// `time`, `weekday`, `monthday` o `date` (como `DateTimeComponents`).
  final String? match;
}

/// Las notificaciones que programar para los avisos de [objs] después de [now].
/// Con [repeating] (el sistema sabe repetirlas) los avisos que se repiten son
/// una notificación que se repite sola (una por día de la semana si son de
/// varios días); sin él (Windows), las próximas [ahead] veces, que se rehacen
/// al abrir la app.
List<ReminderSlot> reminderSlots(
  Iterable<Obj> objs,
  DateTime now, {
  bool repeating = true,
  int ahead = 6,
  int limit = 50,
}) {
  final out = <ReminderSlot>[];
  for (final o in objs) {
    final next = nextReminder(o, now);
    if (next == null) continue;
    final r = o.remindRepeat;
    if (r == Repeat.none || !Repeat.reminder.contains(r)) {
      out.add(ReminderSlot(o.id, o, next));
      continue;
    }
    if (repeating) {
      if (r == Repeat.weekdays || r == Repeat.days) {
        final days = r == Repeat.weekdays
            ? const [1, 2, 3, 4, 5]
            : o.remindDays;
        for (final d in days) {
          final at = nextRepeat(o.remind!, Repeat.days, now, days: [d]);
          if (at != null) {
            out.add(ReminderSlot('${o.id}#$d', o, at, match: 'weekday'));
          }
        }
      } else {
        out.add(
          ReminderSlot(
            o.id,
            o,
            next,
            match: switch (r) {
              Repeat.daily => 'time',
              Repeat.weekly => 'weekday',
              Repeat.monthly => 'monthday',
              _ => 'date',
            },
          ),
        );
      }
      continue;
    }
    var at = next;
    for (var i = 0; i < ahead; i++) {
      out.add(ReminderSlot('${o.id}@${formatLocal(at)}', o, at));
      final n = nextReminder(o, at);
      if (n == null) break;
      at = n;
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  return out.length > limit ? out.sublist(0, limit) : out;
}

/// Id estable de la notificación del aviso de [objId] (FNV-1a, 31 bits), lejos
/// de los ids fijos de otras notificaciones de la app.
int reminderNotificationId(String objId) {
  var h = 0x811c9dc5;
  for (final c in objId.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return 100000 + h % 2000000000;
}

/// Cada cuánto se repite un evento.
abstract final class Repeat {
  static const none = 'none';
  static const daily = 'daily';
  static const weekdays = 'weekdays';
  static const weekly = 'weekly';
  static const monthly = 'monthly';
  static const yearly = 'yearly';

  /// Solo avisos: los días de la semana elegidos (`remindDays`).
  static const days = 'days';

  static const all = [none, daily, weekdays, weekly, monthly, yearly];

  /// Las que puede tener un aviso.
  static const reminder = [
    none,
    daily,
    weekdays,
    weekly,
    days,
    monthly,
    yearly,
  ];

  static String label(String r) => switch (r) {
    days => 'Giorni scelti',
    daily => 'Ogni giorno',
    weekdays => 'Giorni feriali',
    weekly => 'Ogni settimana',
    monthly => 'Ogni mese',
    yearly => 'Ogni anno',
    _ => 'Mai',
  };
}

/// «aaaa-mm-dd» o «aaaa-mm-ddThh:mm» → fecha local (sin zona: un evento a las 10
/// es a las 10 en el dispositivo que lo mire).
DateTime? parseLocal(String? s) {
  if (s == null || s.isEmpty) return null;
  final d = DateTime.tryParse(s);
  if (d == null) return null;
  return DateTime(d.year, d.month, d.day, d.hour, d.minute);
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Fecha local → «aaaa-mm-dd» (o con hora si [time]).
String formatLocal(DateTime d, {bool time = true}) {
  final day =
      '${d.year.toString().padLeft(4, '0')}-${_two(d.month)}-${_two(d.day)}';
  return time ? '${day}T${_two(d.hour)}:${_two(d.minute)}' : day;
}

DateTime dayOf(DateTime d) => DateTime(d.year, d.month, d.day);

/// Una aparición concreta de algo en el calendario: un evento (o una de sus
/// repeticiones) o una tarea con fecha.
class Occurrence {
  const Occurrence(this.obj, this.start, this.end, {required this.allDay});
  final Obj obj;
  final DateTime start;
  final DateTime
  end; // exclusivo; en los de todo el día, el día siguiente al último
  final bool allDay;

  bool get isTask => obj.kind == Kind.task;

  /// ¿Toca el día [day]?
  bool on(DateTime day) {
    final d0 = dayOf(day), d1 = d0.add(const Duration(days: 1));
    return start.isBefore(d1) && end.isAfter(d0) ||
        (start == end && !start.isBefore(d0) && start.isBefore(d1));
  }
}

/// Las apariciones de un evento entre [from] y [to] (fin exclusivo).
List<Occurrence> occurrencesOf(Obj e, DateTime from, DateTime to) {
  final s0 = e.start;
  if (s0 == null) return const [];
  var e0 = e.end;
  if (e.allDay) {
    final first = dayOf(s0);
    final last = e0 == null || e0.isBefore(first) ? first : dayOf(e0);
    e0 = last.add(const Duration(days: 1));
  } else if (e0 == null || !e0.isAfter(s0)) {
    e0 = s0.add(const Duration(hours: 1));
  }
  final start = e.allDay ? dayOf(s0) : s0;
  final length = e0.difference(start);
  final until = e.until;
  final out = <Occurrence>[];

  DateTime? nth(int i) => switch (e.repeat) {
    Repeat.daily => DateTime(
      start.year,
      start.month,
      start.day + i,
      start.hour,
      start.minute,
    ),
    Repeat.weekly => DateTime(
      start.year,
      start.month,
      start.day + 7 * i,
      start.hour,
      start.minute,
    ),
    Repeat.monthly => () {
      final d = DateTime(
        start.year,
        start.month + i,
        start.day,
        start.hour,
        start.minute,
      );
      // El 31 no existe todos los meses: esos meses no hay.
      return d.day == start.day ? d : null;
    }(),
    Repeat.yearly => () {
      final d = DateTime(
        start.year + i,
        start.month,
        start.day,
        start.hour,
        start.minute,
      );
      return d.day == start.day ? d : null;
    }(),
    _ => i == 0 ? start : null,
  };

  if (e.repeat == Repeat.none) {
    if (start.isBefore(to) && start.add(length).isAfter(from) ||
        (length == Duration.zero &&
            !start.isBefore(from) &&
            start.isBefore(to))) {
      out.add(Occurrence(e, start, start.add(length), allDay: e.allDay));
    }
    return out;
  }
  if (e.repeat == Repeat.weekdays) {
    // Día a día, saltando sábado y domingo.
    var d = start;
    final skip = from.difference(start).inDays - length.inDays - 1;
    if (skip > 0) {
      d = DateTime(
        start.year,
        start.month,
        start.day + skip,
        start.hour,
        start.minute,
      );
    }
    while (d.isBefore(to)) {
      if (until != null && dayOf(d).isAfter(dayOf(until))) break;
      if (d.weekday <= 5 && d.add(length).isAfter(from)) {
        out.add(Occurrence(e, d, d.add(length), allDay: e.allDay));
      }
      d = DateTime(d.year, d.month, d.day + 1, d.hour, d.minute);
    }
    return out;
  }
  // Primera repetición que puede caer en el intervalo (sin recorrer los años
  // anteriores uno a uno).
  var i = 0;
  final gap = from.difference(start).inDays - length.inDays - 1;
  if (gap > 0) {
    i = switch (e.repeat) {
      Repeat.daily => gap,
      Repeat.weekly => gap ~/ 7,
      Repeat.monthly => gap ~/ 31,
      Repeat.yearly => gap ~/ 366,
      _ => 0,
    };
  }
  for (var guard = 0; guard < 4000; guard++, i++) {
    final d = nth(i);
    if (d == null) {
      if (e.repeat == Repeat.monthly || e.repeat == Repeat.yearly) continue;
      break;
    }
    if (!d.isBefore(to)) break;
    if (until != null && dayOf(d).isAfter(dayOf(until))) break;
    if (d.add(length).isAfter(from)) {
      out.add(Occurrence(e, d, d.add(length), allDay: e.allDay));
    }
  }
  return out;
}

/// Vista tipada de un bloque (registro `type: block`).
class Block {
  Block(this.rec);
  final Rec rec;

  String get id => rec.id;
  String get parent => rec['parent'] as String? ?? '';
  String get order => rec['order'] as String? ?? '';
  String get kind => rec['kind'] as String? ?? BlockKind.text;
  String get text => rec['text'] as String? ?? '';
  List<List<String>> get rows => [
    for (final r in (rec['rows'] as List?) ?? const [])
      [for (final c in r as List) c as String],
  ];
  List<CheckItem> get items => [
    for (final i in (rec['items'] as List?) ?? const [])
      CheckItem.fromJson((i as Map).cast<String, Object?>()),
  ];

  /// Campo para copiar: su nombre («IBAN»), o vacío.
  String get label => rec['label'] as String? ?? '';
  String? get image => rec['image'] as String?;
  String? get widgetId => rec['widget'] as String?;

  /// Dibujo: los trazos tal cual se guardan (ver lib/ui/drawing.dart).
  List<Object?> get strokes => (rec['strokes'] as List?) ?? const [];

  /// Dibujo: alto / ancho del lienzo (`null` si aún no se ha dibujado).
  double? get ratio => (rec['ratio'] as num?)?.toDouble();

  /// Audio: los bytes en base64, su tipo y su duración.
  String? get audio => rec['audio'] as String?;
  String get mime => rec['mime'] as String? ?? 'audio/mp4';
  int get ms => (rec['ms'] as num?)?.toInt() ?? 0;
}

class CheckItem {
  const CheckItem(this.text, {this.done = false});
  final String text;
  final bool done;

  Map<String, Object?> toJson() => {'t': text, 'd': done};
  static CheckItem fromJson(Map<String, Object?> j) =>
      CheckItem(j['t'] as String? ?? '', done: j['d'] == true);
}

/// Orden en que se enseña una lista: primero lo pendiente y abajo lo hecho, cada
/// grupo en su orden de siempre. Devuelve índices de [items] (los datos no se
/// reordenan: al desmarcar, un elemento vuelve a su sitio).
List<int> checklistDisplayOrder(List<CheckItem> items) => [
  for (var i = 0; i < items.length; i++)
    if (!items[i].done) i,
  for (var i = 0; i < items.length; i++)
    if (items[i].done) i,
];

/// Un filtro de widget: campo, operador y valor (todo texto, para que viaje como dato).
class WidgetFilter {
  const WidgetFilter(this.field, this.op, this.value);
  final String field; // due | done | priority | tag | space
  final String op; // before | is | isNot | contains
  final String value;

  Map<String, Object?> toJson() => {'f': field, 'o': op, 'v': value};
  static WidgetFilter fromJson(Map<String, Object?> j) =>
      WidgetFilter(j['f'] as String, j['o'] as String, j['v'] as String);
}

/// Operaciones de dominio sobre el almacén.
/// Índice de bloques por padre de cada almacén, válido mientras no cambie su
/// [Store.seq].
final _blockIndex = Expando<({int seq, Map<String, List<Block>> byParent})>(
  'blocks',
);

extension Notes on Store {
  /// Lo que hay en el calendario entre [from] y [to]: eventos (con sus
  /// repeticiones) y tareas con fecha, ordenado por inicio (los de todo el día
  /// primero). Con [space], solo los de ese espacio.
  List<Occurrence> agenda(DateTime from, DateTime to, {String? space}) {
    final out = <Occurrence>[];
    for (final o in objects) {
      if (space != null && o.space != space) continue;
      if (o.kind == Kind.evento) {
        out.addAll(occurrencesOf(o, from, to));
      } else if (o.kind == Kind.pagamento) {
        // El día que toca pagar (solo los de suscripciones activas).
        if (!o.active) continue;
        for (final d in paymentDates(o, from, to)) {
          out.add(
            Occurrence(o, d, d.add(const Duration(days: 1)), allDay: true),
          );
        }
      } else if (o.kind == Kind.progetto || o.kind == Kind.obiettivo) {
        // La fecha límite de los que no están acabados.
        final d = parseLocal(o.deadline);
        if (d == null || o.projectStatus == 'fatto' || o.done || o.paused) {
          continue;
        }
        final day = dayOf(d);
        if (day.isBefore(to) && !day.isBefore(dayOf(from))) {
          out.add(
            Occurrence(o, day, day.add(const Duration(days: 1)), allDay: true),
          );
        }
      } else if (o.kind == Kind.task) {
        final d = parseLocal(o.due);
        if (d == null) continue;
        final day = dayOf(d);
        if (day.isBefore(to) && !day.isBefore(dayOf(from))) {
          out.add(
            Occurrence(o, day, day.add(const Duration(days: 1)), allDay: true),
          );
        }
      }
    }
    out.sort((a, b) {
      final c = dayOf(a.start).compareTo(dayOf(b.start));
      if (c != 0) return c;
      if (a.allDay != b.allDay) return a.allDay ? -1 : 1;
      final t = a.start.compareTo(b.start);
      if (t != 0) return t;
      if (a.isTask != b.isTask) return a.isTask ? 1 : -1;
      return a.obj.title.compareTo(b.obj.title);
    });
    return out;
  }

  Iterable<Obj> get objects => ofType('obj').map(Obj.new);

  Obj? obj(String id) {
    final r = get(id);
    return r == null || r.deleted || r.type != 'obj' ? null : Obj(r);
  }

  Block? blockOf(String id) {
    final r = get(id);
    return r == null || r.deleted || r.type != 'block' ? null : Block(r);
  }

  /// Los bloques de un objeto, en orden. Sale de un índice por padre que se
  /// rehace solo cuando cambia algo en el almacén ([seq]): la portada lo pide
  /// para cada nota, y recorrer todos los registros cada vez se nota con muchas.
  List<Block> blocksOf(String parent) {
    var idx = _blockIndex[this];
    if (idx == null || idx.seq != seq) {
      final byParent = <String, List<Block>>{};
      for (final r in ofType('block')) {
        final b = Block(r);
        (byParent[b.parent] ??= []).add(b);
      }
      for (final list in byParent.values) {
        list.sort((a, b) {
          final c = a.order.compareTo(b.order);
          return c != 0 ? c : a.id.compareTo(b.id);
        });
      }
      idx = (seq: seq, byParent: byParent);
      _blockIndex[this] = idx;
    }
    return [...?idx.byParent[parent]];
  }

  List<Rec> get spaces {
    final list = ofType('space').toList()
      ..sort(
        (a, b) =>
            (a['name'] as String? ?? '').compareTo(b['name'] as String? ?? ''),
      );
    return list;
  }

  /// Categorías propias, en el orden en que se crearon.
  List<Rec> get categories {
    final list = ofType('category').toList()
      ..sort((a, b) {
        // Por el sello (reloj lógico) del campo `created`, que se compara como
        // texto: ordena igual en todos los dispositivos y desempata dos creadas
        // en el mismo milisegundo.
        final c = (a.fields['created']?.hlc ?? '').compareTo(
          b.fields['created']?.hlc ?? '',
        );
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    return list;
  }

  String categoryName(String id) => get(id)?['name'] as String? ?? '';

  /// Las categorías de [o] que siguen existiendo: una que se borró (en este o en
  /// otro dispositivo) no cuenta.
  List<String> liveCategories(Obj o) => [
    for (final c in o.categories)
      if (get(c) case final r? when !r.deleted) c,
  ];

  /// La primera categoría viva de [o], o `null`.
  String? liveCategory(Obj o) {
    final c = liveCategories(o);
    return c.isEmpty ? null : c.first;
  }

  String createCategory(String name) {
    final id = newId();
    put(id, {
      'type': 'category',
      'name': name.trim(),
      'created': DateTime.now().millisecondsSinceEpoch,
    });
    return id;
  }

  /// El registro (sincronizado) con el orden de los filtros de Home.
  static const filtersPrefId = 'prefs-filters';

  /// [ids] (los filtros que hay: los fijos y `cat:<id>`) en el orden que eligió
  /// la persona; los que no estaban en ese orden (una categoría nueva), al final
  /// en el orden de [ids].
  List<String> filterOrder(List<String> ids) {
    final saved = (get(filtersPrefId)?['order'] as List?)?.whereType<String>();
    if (saved == null) return ids;
    final have = ids.toSet();
    final ordered = [
      for (final id in saved)
        if (have.remove(id)) id,
    ];
    return [...ordered, ...ids.where(have.contains)];
  }

  void setFilterOrder(List<String> ids) =>
      put(filtersPrefId, {'type': 'prefs', 'order': ids});

  /// Filtros de Home que no se ven en la barra. Mientras no se haya elegido
  /// nada, [byDefault].
  Set<String> hiddenFilters({Set<String> byDefault = const {}}) {
    final saved = get(filtersPrefId)?['hidden'];
    return saved is List ? saved.whereType<String>().toSet() : byDefault;
  }

  void setHiddenFilters(Set<String> ids) =>
      put(filtersPrefId, {'type': 'prefs', 'hidden': ids.toList()..sort()});

  /// El registro (sincronizado y cifrado como el resto) con la IA en línea:
  /// la clave de Gemini y el modelo. Así la usan también los dispositivos
  /// enlazados sin volver a escribirla.
  static const aiPrefId = 'prefs-ai';

  String get geminiKey => (get(aiPrefId)?['geminiKey'] as String? ?? '').trim();
  String? get geminiModel => get(aiPrefId)?['geminiModel'] as String?;

  void setGemini({String? key, String? model}) => put(aiPrefId, {
    'type': 'prefs',
    'geminiKey': ?key?.trim(),
    'geminiModel': ?model,
  });

  void renameCategory(String id, String name) => put(id, {'name': name.trim()});

  /// La carpeta de [o], si sigue existiendo.
  String? liveFolder(Obj o) {
    final f = o.folder;
    if (f == null) return null;
    final c = obj(f);
    return c != null && c.kind == Kind.cartella ? f : null;
  }

  /// Las notas de la carpeta [id].
  List<Obj> folderItems(String id) =>
      objects.where((o) => o.folder == id && o.kind != Kind.cartella).toList()
        ..sort(Notes.compareObjs);

  /// Meter [objId] en la carpeta [folder] (o sacarla, con `null`). Las
  /// carpetas no van dentro de otras.
  void setFolder(String objId, String? folder) {
    if (obj(objId)?.kind == Kind.cartella) return;
    put(objId, {'folder': folder ?? ''});
  }

  /// Las carpetas, por nombre.
  List<Obj> get folders =>
      objects.where((o) => o.kind == Kind.cartella).toList()..sort(
        (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
      );

  /// Categoría protegida: todas sus notas piden huella o contraseña.
  bool categoryLocked(String id) => get(id)?['locked'] == true;

  void setCategoryLocked(String id, bool locked) => put(id, {'locked': locked});

  /// Por qué [o] está protegida: `obj:<id>` (ella misma), `cat:<id>` (una de sus
  /// categorías) o `widget:<id>` (un widget protegido que la muestra, o ella
  /// misma si es ese widget). Vacía si no lo está.
  List<String> lockReasons(Obj o) {
    final out = <String>[
      if (o.locked && o.kind != Kind.widget && o.kind != Kind.cartella)
        'obj:${o.id}',
      if (o.kind == Kind.cartella && o.locked) 'folder:${o.id}',
      if (liveFolder(o) case final f? when obj(f)!.locked) 'folder:$f',
      for (final c in liveCategories(o))
        if (categoryLocked(c)) 'cat:$c',
      if (o.kind == Kind.widget && o.locked) 'widget:${o.id}',
    ];
    if (o.kind != Kind.widget) {
      for (final w in objects) {
        if (w.kind == Kind.widget &&
            w.locked &&
            runWidget(w).any((x) => x.id == o.id)) {
          out.add('widget:${w.id}');
        }
      }
    }
    return out;
  }

  /// Borra la categoría; sus notas se quedan, sin categoría.
  void deleteCategory(String id) {
    for (final o in objects.where((o) => o.categories.contains(id)).toList()) {
      setCategories(o.id, o.categories.where((c) => c != id).toList());
    }
    delete(id);
  }

  /// Orden de la pantalla principal: fijadas primero; luego el orden elegido a
  /// mano; las que no tienen (de antes), widgets primero y lo más reciente antes.
  static int compareObjs(Obj a, Obj b) {
    final p = (b.pinned ? 1 : 0) - (a.pinned ? 1 : 0);
    if (p != 0) return p;
    final ao = a.order, bo = b.order;
    if (ao != null && bo != null) {
      final c = ao.compareTo(bo);
      return c != 0 ? c : a.id.compareTo(b.id);
    }
    if (ao != null) return -1;
    if (bo != null) return 1;
    final w = (b.kind == Kind.widget ? 1 : 0) - (a.kind == Kind.widget ? 1 : 0);
    return w != 0 ? w : b.rec.updatedMillis.compareTo(a.rec.updatedMillis);
  }

  /// Arrastrar [moved] a la posición de [target] dentro de [shown] (lo que se ve,
  /// ya ordenado): si baja queda justo detrás de [target]; si sube, justo delante.
  void moveObj(List<Obj> shown, String moved, String target) {
    if (moved == target) return;
    final ids = [for (final o in shown) o.id];
    final from = ids.indexOf(moved), to = ids.indexOf(target);
    if (from < 0 || to < 0) return;
    ids
      ..removeAt(from)
      ..insert(to, moved);
    placeObj([for (final id in ids) ?obj(id)], moved);
  }

  /// Guarda dónde ha quedado [moved] en [finalOrder] (la lista tal como se ve al
  /// soltarla): su orden pasa a estar entre el de sus vecinas. Entre dos fijadas
  /// queda fijada; entre dos sin fijar, sin fijar; en la frontera, como estaba.
  void placeObj(List<Obj> finalOrder, String moved) {
    var list = finalOrder;
    final at = list.indexWhere((o) => o.id == moved);
    if (at < 0) return;
    // Si alguna de las que se ven no tiene orden (notas de antes), se numeran
    // todas en el orden que tenían antes de mover esta.
    if (list.any((o) => o.order == null)) {
      final before = [...list]..sort(Notes.compareObjs);
      String? prev;
      for (final o in before) {
        prev = orderBetween(prev, null);
        put(o.id, {'order': prev});
      }
      list = [for (final o in list) ?obj(o.id)];
    }
    final me = list[at];
    final prev = at > 0 ? list[at - 1] : null;
    final next = at + 1 < list.length ? list[at + 1] : null;
    final p = prev?.pinned, n = next?.pinned;
    final pinned = p == null
        ? (n ?? me.pinned)
        : n == null
        ? p
        : p == n
        ? p
        : me.pinned;
    // Vecinas del mismo grupo (fijadas o no): las del otro se ordenan aparte.
    final before = prev != null && prev.pinned == pinned ? prev.order : null;
    final after = next != null && next.pinned == pinned ? next.order : null;
    put(moved, {
      'order': before != null && after != null && before.compareTo(after) >= 0
          ? orderBetween(before, null)
          : orderBetween(before, after),
      'pinned': pinned,
    });
  }

  /// Borra varias de una vez. Devuelve lo borrado, para poder deshacerlo.
  List<String> deleteObjs(Iterable<String> ids) {
    final gone = <String>[];
    for (final id in ids) {
      if (obj(id) == null) continue;
      for (final b in blocksOf(id)) {
        delete(b.id);
        gone.add(b.id);
      }
      delete(id);
      gone.add(id);
    }
    return gone;
  }

  /// Deshace [deleteObjs].
  void restore(Iterable<String> ids) {
    for (final id in ids) {
      put(id, {'deleted': false});
    }
  }

  void setPinned(String objId, bool pinned) => put(objId, {'pinned': pinned});

  /// Solo [category] (o ninguna).
  void setCategory(String objId, String? category) =>
      setCategories(objId, [?category]);

  /// Las categorías de la nota. `cat` lleva la primera, para las versiones de
  /// antes que solo conocen una.
  void setCategories(String objId, List<String> categories) {
    final l = categories.toSet().toList();
    put(objId, {'cats': l, 'cat': l.isEmpty ? '' : l.first});
  }

  /// Añade [category] a las que ya tiene la nota.
  void addCategory(String objId, String category) {
    final o = obj(objId);
    if (o == null || o.categories.contains(category)) return;
    setCategories(objId, [...o.categories, category]);
  }

  /// Todos los tags usados en las notas que no están borradas, sin repetir.
  List<String> get allTags {
    final seen = <String, String>{};
    for (final o in objects) {
      for (final t in o.tags) {
        seen.putIfAbsent(t.toLowerCase(), () => t);
      }
    }
    return seen.values.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
  }

  String spaceName(String id) => get(id)?['name'] as String? ?? 'Personale';

  Obj createObj(
    String kind, {
    String title = '',
    String? space,
    Map<String, Object?> extra = const {},
  }) {
    final id = newId();
    // Las nuevas, arriba del todo (antes de la primera ordenada).
    String? first;
    for (final o in objects) {
      final k = o.order;
      if (k != null && (first == null || k.compareTo(first) < 0)) first = k;
    }
    put(id, {
      'type': 'obj',
      'order': orderBetween(null, first),
      'kind': kind,
      'title': title,
      'space': space ?? defaultSpaceId,
      'created': DateTime.now().millisecondsSinceEpoch,
      ...extra,
    });
    return Obj(get(id)!);
  }

  void updateObj(String id, Map<String, Object?> values) => put(id, values);

  /// Pone (o quita, con `null`) el aviso de una nota.
  void setReminder(String id, DateTime? at) =>
      put(id, {'remind': at == null ? null : formatLocal(at)});

  /// Cada cuánto se repite el aviso (con [Repeat.days], en qué días).
  void setReminderRepeat(String id, String repeat, {List<int>? days}) =>
      put(id, {
        'remindRepeat': repeat,
        if (days != null) 'remindDays': ({...days}.toList()..sort()),
      });

  /// El texto de la notificación: el primer bloque de texto, recortado.
  String reminderBody(Obj o) {
    for (final b in blocksOf(o.id)) {
      if (b.kind == BlockKind.text && b.text.trim().isNotEmpty) {
        final t = b.text.trim().replaceAll(RegExp(r'\s+'), ' ');
        return t.length > 180 ? '${t.substring(0, 179)}…' : t;
      }
    }
    return '';
  }

  void deleteObj(String id) {
    for (final b in blocksOf(id)) {
      delete(b.id);
    }
    delete(id);
  }

  Block addBlock(
    String parent,
    String kind, {
    Map<String, Object?> data = const {},
  }) {
    final blocks = blocksOf(parent);
    final id = newId();
    put(id, {
      'type': 'block',
      'parent': parent,
      'order': orderBetween(blocks.isEmpty ? null : blocks.last.order, null),
      'kind': kind,
      ...data,
    });
    return Block(get(id)!);
  }

  void updateBlock(String id, Map<String, Object?> values) => put(id, values);

  void ensureDefaults() {
    if (get(defaultSpaceId) == null) {
      put(defaultSpaceId, {'type': 'space', 'name': 'Personale'});
    }
  }

  /// La lista que se llama [name] o, si no hay, la primera cuyo título lo
  /// contiene (sin distinguir mayúsculas).
  Obj? findList(String name) {
    final q = name.toLowerCase().trim();
    for (final o in objects) {
      if (o.kind == Kind.lista && o.title.toLowerCase().trim() == q) return o;
    }
    for (final o in objects) {
      if (o.kind == Kind.lista && o.title.toLowerCase().contains(q)) return o;
    }
    return null;
  }

  /// La lista de verificación de un objeto `lista` (la crea si no existe).
  Block checklistOf(Obj list) {
    final existing = blocksOf(list.id)
        .where((b) => b.kind == BlockKind.checklist);
    return existing.isNotEmpty
        ? existing.first
        : addBlock(list.id, BlockKind.checklist, data: {'items': const []});
  }

  void addCheckItems(Block checklist, List<String> texts) {
    final items = [
      ...checklist.items.map((i) => i.toJson()),
      for (final t in texts) CheckItem(t).toJson(),
    ];
    updateBlock(checklist.id, {'items': items});
  }

  /// Texto de búsqueda de un objeto: título, etiquetas y contenido de sus bloques.
  String searchText(Obj o) {
    final b = StringBuffer('${o.title} ${o.tags.join(' ')} ');
    for (final bl in blocksOf(o.id)) {
      b.write('${bl.label} ${bl.text} ');
      for (final r in bl.rows) {
        b.write('${r.join(' ')} ');
      }
      for (final i in bl.items) {
        b.write('${i.text} ');
      }
    }
    return b.toString().toLowerCase();
  }

  /// Resultado de un widget: los objetos de su fuente que cumplen los filtros, ordenados.
  ///
  /// Con [ignoreDone] no se aplica el filtro de estado: es la base del conteo
  /// "hechos / total" de la vista de conteo.
  List<Obj> runWidget(Obj w, {DateTime? today, bool ignoreDone = false}) {
    final now = today ?? DateTime.now();
    String day(int add) {
      final d = DateTime(now.year, now.month, now.day + add);
      return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
    }

    String resolve(String v) => switch (v) {
      'oggi' => day(0),
      'domani' => day(1),
      'settimana' => day(7),
      _ => v,
    };

    bool matches(Obj o, WidgetFilter f) {
      switch (f.field) {
        case 'due':
          final due = o.due;
          if (f.op == 'before') {
            return due != null && due.compareTo(resolve(f.value)) <= 0;
          }
          return due == resolve(f.value);
        case 'done':
          final want = f.value == 'true';
          return f.op == 'isNot' ? o.done != want : o.done == want;
        case 'priority':
          final p = int.tryParse(f.value) ?? 1;
          return f.op == 'isNot' ? o.priority != p : o.priority == p;
        case 'tag':
          return o.tags.any(
            (t) => t.toLowerCase().contains(f.value.toLowerCase()),
          );
        case 'space':
          return o.space == f.value;
      }
      return true;
    }

    final list = objects
        .where(
          (o) =>
              o.kind == w.source &&
              w.filters.every(
                (f) => (ignoreDone && f.field == 'done') || matches(o, f),
              ),
        )
        .toList();
    switch (w.sort) {
      case 'priority':
        list.sort((a, b) => b.priority.compareTo(a.priority));
      case 'due':
        list.sort((a, b) => (a.due ?? '9999').compareTo(b.due ?? '9999'));
      case 'title':
        list.sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
      default:
        list.sort((a, b) => b.rec.updatedMillis.compareTo(a.rec.updatedMillis));
    }
    return list;
  }
}
