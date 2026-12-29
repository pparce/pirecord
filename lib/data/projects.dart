import 'notes.dart';
import 'store.dart';

/// Tipos de proyecto que se ofrecen (se puede escribir otro).
const projectTypes = [
  'Casa',
  'Lavoro',
  'Personale',
  'Lungo termine',
  'Studio',
  'Salute',
  'Viaggio',
];

/// Estados de un proyecto, en orden.
const projectStatuses = ['idea', 'attivo', 'pausa', 'fatto'];

String projectStatusLabel(String s) => switch (s) {
  'idea' => 'Idea',
  'pausa' => 'In pausa',
  'fatto' => 'Completato',
  _ => 'In corso',
};

/// Cuánto va hecho: los pasos (checklists del proyecto) y las tareas
/// vinculadas.
class ProjectProgress {
  const ProjectProgress(this.done, this.total);
  final int done, total;
  double? get fraction => total == 0 ? null : done / total;
}

/// Proyectos ([Kind.progetto]) y lo que se les vincula (campo `project`).
extension Projects on Store {
  Obj createProject(
    String title, {
    String? space,
    String? type,
    String status = 'attivo',
  }) {
    final o = createObj(
      Kind.progetto,
      title: title,
      space: space,
      extra: {'pstatus': status, 'ptype': ?type},
    );
    // Los pasos, de entrada vacíos.
    addBlock(o.id, BlockKind.checklist, data: {'items': const []});
    return o;
  }

  /// Los proyectos: los en curso primero, luego por fecha límite y título.
  List<Obj> get projects {
    int rank(String s) => switch (s) {
      'attivo' => 0,
      'idea' => 1,
      'pausa' => 2,
      _ => 3,
    };
    return objects.where((o) => o.kind == Kind.progetto).toList()..sort((a, b) {
      final r = rank(a.projectStatus).compareTo(rank(b.projectStatus));
      if (r != 0) return r;
      final d = (a.deadline ?? '9999').compareTo(b.deadline ?? '9999');
      return d != 0
          ? d
          : a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
  }

  /// Lo vinculado a [projectId], las tareas primero (sin hacer antes).
  List<Obj> projectItems(String projectId) {
    final list = objects.where((o) => o.project == projectId).toList()
      ..sort((a, b) {
        final ta = a.kind == Kind.task ? 0 : 1,
            tb = b.kind == Kind.task ? 0 : 1;
        if (ta != tb) return ta.compareTo(tb);
        if (a.done != b.done) return a.done ? 1 : -1;
        return Notes.compareObjs(a, b);
      });
    return list;
  }

  /// Vincula (o desvincula, con `null`) [objId] a un proyecto. Va al mismo
  /// espacio que el proyecto si se vincula.
  void setProject(String objId, String? projectId) =>
      put(objId, {'project': projectId ?? ''});

  /// Crea dentro del proyecto una nota de tipo [kind] (tarea, nota, lista…).
  Obj createInProject(Obj project, String kind, {String title = ''}) {
    final o = createObj(
      kind,
      title: title,
      space: project.space,
      extra: {
        'project': project.id,
        if (kind == Kind.task) ...{'done': false, 'priority': 1},
      },
    );
    if (kind == Kind.lista) {
      addBlock(o.id, BlockKind.checklist, data: {'items': const []});
    }
    return o;
  }

  ProjectProgress projectProgress(Obj project) {
    var done = 0, total = 0;
    for (final b in blocksOf(project.id)) {
      if (b.kind != BlockKind.checklist) continue;
      for (final i in b.items) {
        if (i.text.trim().isEmpty) continue;
        total++;
        if (i.done) done++;
      }
    }
    for (final o in projectItems(project.id)) {
      if (o.kind != Kind.task) continue;
      total++;
      if (o.done) done++;
    }
    return ProjectProgress(done, total);
  }

  /// Borrar un proyecto deja sus notas, ya sin proyecto.
  void unlinkProject(String projectId) {
    for (final o in objects.where((o) => o.project == projectId).toList()) {
      put(o.id, {'project': ''});
    }
  }
}

/// «Mancano 5 giorni», «Scade oggi», «Scaduto da 3 giorni».
String deadlineLabel(String iso, {DateTime? now}) {
  final d = parseLocal(iso);
  if (d == null) return iso;
  final days = dayOf(d).difference(dayOf(now ?? DateTime.now())).inDays;
  return switch (days) {
    0 => 'Scade oggi',
    1 => 'Scade domani',
    > 1 => 'Mancano $days giorni',
    -1 => 'Scaduto ieri',
    _ => 'Scaduto da ${-days} giorni',
  };
}
