import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../data/projects.dart';
import '../data/store.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'shell.dart' show askText, openObject;
import 'theme.dart';

Widget _row(String label, Widget value) => Padding(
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

/// La barra de avance: lo hecho sobre el total.
class ProjectProgressBar extends StatelessWidget {
  const ProjectProgressBar({super.key, required this.progress});
  final ProjectProgress progress;

  @override
  Widget build(BuildContext context) {
    final f = progress.fraction;
    return Row(
      children: [
        Expanded(
          flex: 2,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: f ?? 0,
              minHeight: 5,
              color: progress.total > 0 && progress.done == progress.total
                  ? C.accent
                  : C.text2,
              backgroundColor: C.border,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Flexible(
          child: Text(
            f == null
                ? 'Nessun passo'
                : '${(f * 100).round()}% · ${progress.done}/${progress.total}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: C.muted),
          ),
        ),
      ],
    );
  }
}

/// Elegir el tipo de proyecto (o escribir otro). `''` para quitarlo, `null`
/// si se cierra.
Future<String?> pickProjectType(BuildContext context, {String? current}) =>
    showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Eyebrow('Tipo di progetto'),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in {...projectTypes, ?current})
                    Pill(
                      t,
                      selected: t == current,
                      onTap: () => Navigator.pop(context, t),
                    ),
                  Pill(
                    'Altro…',
                    icon: Ic.add,
                    onTap: () async {
                      final t = await askText(
                        context,
                        title: 'Tipo di progetto',
                        hint: 'Giardino',
                      );
                      if (context.mounted && t != null && t.trim().isNotEmpty) {
                        Navigator.pop(context, t.trim());
                      }
                    },
                  ),
                  if (current != null)
                    Pill('Nessuno', onTap: () => Navigator.pop(context, '')),
                ],
              ),
            ],
          ),
        ),
      ),
    );

/// Las propiedades de un proyecto: tipo, estado, fecha límite y avance.
class ProjectFields extends StatelessWidget {
  const ProjectFields({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final o = obj;
    const v = TextStyle(fontSize: 13);
    return Column(
      children: [
        _row(
          'Tipo',
          Align(
            alignment: Alignment.centerLeft,
            child: Pill(
              o.projectType ?? 'Scegli',
              height: 26,
              fontSize: 13,
              onTap: () async {
                final t = await pickProjectType(
                  context,
                  current: o.projectType,
                );
                if (t != null) store.updateObj(o.id, {'ptype': t});
              },
            ),
          ),
        ),
        _row(
          'Stato',
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in projectStatuses)
                Pill(
                  projectStatusLabel(s),
                  height: 26,
                  fontSize: 12,
                  selected: o.projectStatus == s,
                  onTap: () => store.updateObj(o.id, {'pstatus': s}),
                ),
            ],
          ),
        ),
        _row(
          'Scadenza',
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () async {
              final now = DateTime.now();
              final d = await showDatePicker(
                context: context,
                initialDate: parseLocal(o.deadline) ?? now,
                firstDate: DateTime(now.year - 5),
                lastDate: DateTime(now.year + 30),
              );
              if (d != null) {
                store.updateObj(o.id, {
                  'deadline': formatLocal(d, time: false),
                });
              }
            },
            onLongPress: () => store.updateObj(o.id, {'deadline': null}),
            child: Text(
              o.deadline == null
                  ? 'Nessuna · tocca per sceglierla'
                  : '${formatDue(o.deadline!)} · ${deadlineLabel(o.deadline!)}',
              style: v.copyWith(
                color: o.deadline == null
                    ? C.faint
                    : o.projectStatus != 'fatto' &&
                          deadlineLabel(o.deadline!).startsWith('Scaduto')
                    ? C.danger
                    : C.text,
              ),
            ),
          ),
        ),
        _row(
          'Avanzamento',
          ProjectProgressBar(progress: store.projectProgress(o)),
        ),
      ],
    );
  }
}

/// Debajo de los bloques de un proyecto: lo que se le ha vinculado, y botones
/// para crear dentro una tarea, una nota o una lista, o vincular algo que ya
/// existe.
class ProjectItems extends StatelessWidget {
  const ProjectItems({super.key, required this.store, required this.project});
  final Store store;
  final Obj project;

  Future<void> _new(BuildContext context, String kind) async {
    final o = store.createInProject(project, kind);
    await openObject(context, o.id);
  }

  Future<void> _link(BuildContext context) async {
    final candidates =
        store.objects
            .where(
              (o) =>
                  o.id != project.id &&
                  o.project != project.id &&
                  !const {
                    Kind.widget,
                    Kind.progetto,
                    Kind.diario,
                  }.contains(o.kind),
            )
            .toList()
          ..sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
    final id = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: ListView(
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Eyebrow('Aggiungi al progetto'),
              ),
              for (final o in candidates)
                ListTile(
                  title: Text(o.title.isEmpty ? 'Senza titolo' : o.title),
                  subtitle: Text(
                    [
                      Kind.label(o.kind),
                      if (o.project case final p? when store.obj(p) != null)
                        'ora in «${store.obj(p)!.title}»',
                    ].join(' · '),
                    style: TextStyle(color: C.muted, fontSize: 12),
                  ),
                  onTap: () => Navigator.pop(context, o.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (id != null) store.setProject(id, project.id);
  }

  @override
  Widget build(BuildContext context) {
    final items = store.projectItems(project.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(vertical: 14),
          child: Divider(height: 1, color: C.divider),
        ),
        Eyebrow(
          items.isEmpty ? 'Nel progetto' : 'Nel progetto · ${items.length}',
        ),
        const SizedBox(height: 8),
        for (final o in items)
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => openObject(context, o.id),
            onLongPress: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (context) => AlertDialog(
                  backgroundColor: C.surface,
                  content: Text(
                    'Togliere «${o.title.isEmpty ? 'Senza titolo' : o.title}» '
                    'dal progetto? La nota resta.',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: Text('Annulla', style: TextStyle(color: C.muted)),
                    ),
                    TextButton(
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Togli'),
                    ),
                  ],
                ),
              );
              if (ok == true) store.setProject(o.id, null);
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  if (o.kind == Kind.task)
                    CheckSquare(
                      checked: o.done,
                      size: 16,
                      onTap: () => store.updateObj(o.id, {'done': !o.done}),
                    )
                  else
                    Padding(
                      padding: EdgeInsets.all(6),
                      child: Ico(Ic.notes, size: 16, color: C.muted),
                    ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      o.title.isEmpty ? 'Senza titolo' : o.title,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        color: o.done ? C.faint : C.text,
                        decoration: o.done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                  Text(
                    [
                      Kind.label(o.kind),
                      if (o.kind == Kind.task && o.due != null)
                        formatDue(o.due!),
                    ].join(' · '),
                    style: TextStyle(fontSize: 12, color: C.faint),
                  ),
                ],
              ),
            ),
          ),
        if (items.isEmpty)
          Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              'Aggiungi task, note e liste a questo progetto: '
              'le task fatte contano nell\'avanzamento.',
              style: TextStyle(fontSize: 13, color: C.faint, height: 1.4),
            ),
          ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            Pill(
              'Task',
              icon: Ic.checkBoxOutlined,
              height: 30,
              onTap: () => _new(context, Kind.task),
            ),
            Pill(
              'Nota',
              icon: Ic.notes,
              height: 30,
              onTap: () => _new(context, Kind.nota),
            ),
            Pill(
              'Lista',
              icon: Ic.checklist,
              height: 30,
              onTap: () => _new(context, Kind.lista),
            ),
            Pill(
              'Collega esistente',
              icon: Ic.add,
              height: 30,
              onTap: () => _link(context),
            ),
          ],
        ),
      ],
    );
  }
}

/// En las propiedades de cualquier otra nota: a qué proyecto pertenece.
class ProjectRow extends StatelessWidget {
  const ProjectRow({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final p = obj.project == null ? null : store.obj(obj.project!);
    final projects = store.projects;
    if (p == null && projects.isEmpty) return const SizedBox.shrink();
    return _row(
      'Progetto',
      GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () async {
          if (p != null) {
            await openObject(context, p.id);
            return;
          }
          final id = await showModalBottomSheet<String>(
            context: context,
            builder: (context) => SafeArea(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 12),
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Eyebrow('Aggiungi a un progetto'),
                  ),
                  for (final pr in projects)
                    ListTile(
                      leading: Ico(Ic.project, size: 20, color: C.text2),
                      title: Text(pr.title.isEmpty ? 'Senza titolo' : pr.title),
                      subtitle: Text(
                        [
                          ?pr.projectType,
                          projectStatusLabel(pr.projectStatus),
                        ].join(' · '),
                        style: TextStyle(color: C.muted, fontSize: 12),
                      ),
                      onTap: () => Navigator.pop(context, pr.id),
                    ),
                ],
              ),
            ),
          );
          if (id != null) store.setProject(obj.id, id);
        },
        onLongPress: () => store.setProject(obj.id, null),
        child: Row(
          children: [
            Ico(Ic.project, size: 14, color: p == null ? C.faint : C.accent),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                p == null
                    ? '+ aggiungi a un progetto'
                    : (p.title.isEmpty ? 'Senza titolo' : p.title),
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  color: p == null ? C.faint : C.accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// En la tarjeta de Home: tipo y estado, avance y fecha límite.
class ProjectCardInfo extends StatelessWidget {
  const ProjectCardInfo({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final items = store.projectItems(obj.id).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          [
            ?obj.projectType,
            projectStatusLabel(obj.projectStatus),
            if (items > 0) items == 1 ? '1 nota' : '$items note',
          ].join(' · '),
          style: TextStyle(fontSize: 12, color: C.muted),
        ),
        const SizedBox(height: 8),
        ProjectProgressBar(progress: store.projectProgress(obj)),
        if (obj.deadline != null && obj.projectStatus != 'fatto') ...[
          const SizedBox(height: 6),
          Row(
            children: [
              Ico(Ic.flag, size: 13, color: C.accent),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  deadlineLabel(obj.deadline!),
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Crear un proyecto: nombre y tipo, y se abre.
Future<void> createProjectFlow(BuildContext context, {String? space}) async {
  final store = context.store;
  final name = TextEditingController();
  String? type;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            16,
            20,
            16 + MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Eyebrow('Nuovo progetto'),
              const SizedBox(height: 10),
              TextField(
                controller: name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(
                  hintText: 'Ristrutturare il bagno',
                ),
                onSubmitted: (_) => Navigator.pop(context, true),
              ),
              const SizedBox(height: 16),
              Text('Tipo', style: TextStyle(fontSize: 13, color: C.muted)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in projectTypes)
                    Pill(
                      t,
                      selected: t == type,
                      onTap: () => setState(() => type = type == t ? null : t),
                    ),
                ],
              ),
              const SizedBox(height: 20),
              WideButton('Crea', onTap: () => Navigator.pop(context, true)),
            ],
          ),
        ),
      ),
    ),
  );
  // Sin dispose: la hoja aún se está cerrando y usa el controlador.
  final title = name.text.trim();
  if (ok != true || !context.mounted) return;
  final o = store.createProject(title, space: space, type: type);
  await openObject(context, o.id);
}
