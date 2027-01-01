import 'notes.dart';
import 'projects.dart';
import 'store.dart';

/// A qué hora sale el aviso de la fecha límite de un objetivo.
const goalAlertHour = 9;

/// Con cuántos días de antelación se puede avisar (0 = el mismo día).
const goalAlerts = [0, 1, 7, 30];

String goalAlertLabel(int days) => switch (days) {
  0 => 'Il giorno stesso',
  1 => 'Un giorno prima',
  7 => 'Una settimana prima',
  30 => 'Un mese prima',
  _ => '$days giorni prima',
};

/// Objetivos ([Kind.obiettivo]): fecha límite (`deadline`), pasos (su checklist),
/// en pausa (`paused`) o alcanzado (`done`, y cuándo en `doneAt`). El aviso es el
/// de cualquier nota (`remind`): en pausa o alcanzado no suena.
extension Goals on Store {
  Obj createGoal(
    String title, {
    String? space,
    DateTime? deadline,
    int? alertDays,
  }) {
    final o = createObj(
      Kind.obiettivo,
      title: title,
      space: space,
      extra: {'done': false},
    );
    // Los pasos, de entrada vacíos.
    addBlock(o.id, BlockKind.checklist, data: {'items': const []});
    if (deadline != null) setGoalDeadline(o.id, deadline);
    if (alertDays != null) setGoalAlert(o.id, alertDays);
    return obj(o.id)!;
  }

  /// Los objetivos: en curso, en pausa y alcanzados; dentro, por fecha límite
  /// (los alcanzados, el último primero).
  List<Obj> goals({String? space}) {
    int rank(Obj o) => o.done ? 2 : (o.paused ? 1 : 0);
    return objects
        .where(
          (o) =>
              o.kind == Kind.obiettivo && (space == null || o.space == space),
        )
        .toList()
      ..sort((a, b) {
        final r = rank(a).compareTo(rank(b));
        if (r != 0) return r;
        final d = a.done
            ? (b.doneAt ?? '').compareTo(a.doneAt ?? '')
            : (a.deadline ?? '9999').compareTo(b.deadline ?? '9999');
        return d != 0 ? d : Notes.compareObjs(a, b);
      });
  }

  /// Los pasos hechos sobre el total.
  ProjectProgress goalProgress(Obj o) {
    var done = 0, total = 0;
    for (final b in blocksOf(o.id)) {
      if (b.kind != BlockKind.checklist) continue;
      for (final i in b.items) {
        if (i.text.trim().isEmpty) continue;
        total++;
        if (i.done) done++;
      }
    }
    return ProjectProgress(done, total);
  }

  void setGoalDone(String id, bool done, {DateTime? now}) => put(id, {
    'done': done,
    'doneAt': done ? formatLocal(now ?? DateTime.now(), time: false) : null,
    'paused': false,
  });

  void setGoalPaused(String id, bool paused) =>
      put(id, {'paused': paused, 'done': false, 'doneAt': null});

  /// Cambia la fecha límite. Si el aviso iba ligado a la de antes («un día
  /// antes»), se mueve con ella; uno puesto a mano se queda como estaba.
  void setGoalDeadline(String id, DateTime? day) {
    final o = obj(id);
    if (o == null) return;
    final alert = goalAlert(o);
    put(id, {'deadline': day == null ? null : formatLocal(day, time: false)});
    if (alert != null) setGoalAlert(id, day == null ? null : alert);
  }

  /// Avisar [days] días antes de la fecha límite (`null`: sin aviso).
  void setGoalAlert(String id, int? days) {
    final o = obj(id);
    if (o == null) return;
    final at = days == null ? null : goalAlertTime(o.deadline, days);
    setReminder(id, at);
    setReminderRepeat(id, Repeat.none);
  }
}

/// La hora del aviso de una fecha límite, [days] días antes.
DateTime? goalAlertTime(String? deadline, int days) {
  final d = parseLocal(deadline);
  return d == null
      ? null
      : DateTime(d.year, d.month, d.day - days, goalAlertHour);
}

/// Con cuántos días de antelación avisa [o], si su aviso es uno de
/// [goalAlerts]; `null` si no tiene o se puso a mano.
int? goalAlert(Obj o) {
  final at = o.remind;
  if (at == null || o.remindRepeat != Repeat.none) return null;
  for (final d in goalAlerts) {
    if (goalAlertTime(o.deadline, d) == at) return d;
  }
  return null;
}
