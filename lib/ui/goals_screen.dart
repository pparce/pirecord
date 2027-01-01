import 'package:flutter/material.dart';

import '../data/goals.dart';
import '../data/notes.dart';
import '../data/projects.dart';
import '../data/store.dart';
import 'common.dart';
import 'icons.dart';
import 'project_ui.dart' show ProjectProgressBar;
import 'reminder_ui.dart' show reminderSummary;
import 'scope.dart';
import 'shell.dart' show openObject;
import 'theme.dart';

bool _late(Obj o) {
  final d = parseLocal(o.deadline);
  return d != null &&
      !o.done &&
      !o.paused &&
      dayOf(d).isBefore(dayOf(DateTime.now()));
}

/// La pestaña Obiettivi: los que están en curso (el que antes vence, primero),
/// en pausa y alcanzados.
class GoalsPage extends StatelessWidget {
  const GoalsPage({super.key, required this.space});

  /// El espacio elegido (null: todos); ahí se crean los nuevos.
  final ValueNotifier<String?> space;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: Listenable.merge([store, space]),
      builder: (context, _) {
        final all = store.goals(space: space.value);
        final active = [
          for (final o in all)
            if (!o.done && !o.paused) o,
        ];
        final groups = [
          ('In corso', active),
          (
            'In pausa',
            [
              for (final o in all)
                if (!o.done && o.paused) o,
            ],
          ),
          (
            'Raggiunti',
            [
              for (final o in all)
                if (o.done) o,
            ],
          ),
        ];
        final late = active.where(_late).length;
        return ListView(
          padding: EdgeInsets.fromLTRB(
            16,
            28,
            16,
            MediaQuery.paddingOf(context).bottom + 24,
          ),
          children: [
            const Text(
              'Obiettivi',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.5,
              ),
            ),
            if (all.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                [
                  '${active.length} in corso',
                  if (late > 0) late == 1 ? '1 scaduto' : '$late scaduti',
                  if (groups.last.$2.isNotEmpty)
                    groups.last.$2.length == 1
                        ? '1 raggiunto'
                        : '${groups.last.$2.length} raggiunti',
                ].join(' · '),
                style: TextStyle(fontSize: 13, color: C.muted),
              ),
            ],
            const SizedBox(height: 18),
            if (all.isEmpty) ...[
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Text(
                  'Scrivi cosa vuoi raggiungere, entro quando, e dividilo in '
                  'passi. Ti avviso prima della scadenza.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: C.faint, height: 1.4),
                ),
              ),
              WideButton(
                'Nuovo obiettivo',
                onTap: () => createGoalFlow(context, space: space.value),
              ),
            ],
            for (final (label, list) in groups)
              if (list.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 6, 4, 10),
                  child: Eyebrow('$label · ${list.length}'),
                ),
                for (final o in list)
                  Padding(
                    key: ValueKey('goal-${o.id}'),
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _GoalTile(store: store, obj: o),
                  ),
                const SizedBox(height: 10),
              ],
          ],
        );
      },
    );
  }
}

class _GoalTile extends StatelessWidget {
  const _GoalTile({required this.store, required this.obj});
  final Store store;
  final Obj obj;

  @override
  Widget build(BuildContext context) {
    final o = obj;
    final progress = store.goalProgress(o);
    final reminder = reminderSummary(o);
    final small = TextStyle(fontSize: 12, color: C.muted);
    final doneAt = parseLocal(o.doneAt);
    return Panel(
      onTap: () => openObject(context, o.id),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            button: true,
            checked: o.done,
            label: 'Raggiunto',
            child: CheckSquare(
              checked: o.done,
              size: 20,
              onTap: () => store.setGoalDone(o.id, !o.done),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  o.title.isEmpty ? 'Senza titolo' : o.title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: o.done ? C.faint : C.text,
                    decoration: o.done ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (o.done && doneAt != null) ...[
                  const SizedBox(height: 4),
                  Text('Raggiunto · ${formatDate(doneAt)}', style: small),
                ] else if (!o.done && o.deadline != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${formatDue(o.deadline!)} · ${deadlineLabel(o.deadline!)}',
                    style: small.copyWith(color: _late(o) ? C.danger : null),
                  ),
                ],
                if (!o.done && progress.total > 0) ...[
                  const SizedBox(height: 10),
                  ProjectProgressBar(progress: progress),
                ],
                if (!o.done && !o.paused && reminder != null) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Ico(
                        Ic.bell,
                        size: 13,
                        color: reminder.active ? C.accent : C.faint,
                      ),
                      const SizedBox(width: 5),
                      Expanded(child: Text(reminder.text, style: small)),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Future<DateTime?> _pickDeadline(BuildContext context, DateTime? current) {
  final now = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: current ?? now,
    firstDate: DateTime(now.year - 5),
    lastDate: DateTime(now.year + 30),
  );
}

/// Las antelaciones que aún están por llegar para esa fecha límite.
List<int> _alertsFor(String? deadline) => [
  for (final d in goalAlerts)
    if (goalAlertTime(deadline, d)?.isAfter(DateTime.now()) ?? false) d,
];

/// Las propiedades de un objetivo: estado, fecha límite, aviso y avance.
class GoalFields extends StatelessWidget {
  const GoalFields({super.key, required this.store, required this.obj});
  final Store store;
  final Obj obj;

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

  @override
  Widget build(BuildContext context) {
    final o = obj;
    final alert = goalAlert(o);
    final alerts = _alertsFor(o.deadline);
    Widget state(String label, bool on, VoidCallback tap) =>
        Pill(label, height: 26, fontSize: 12, selected: on, onTap: tap);
    return Column(
      children: [
        _row(
          'Stato',
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              state(
                'In corso',
                !o.done && !o.paused,
                () => store.setGoalPaused(o.id, false),
              ),
              state(
                'In pausa',
                !o.done && o.paused,
                () => store.setGoalPaused(o.id, true),
              ),
              state('Raggiunto', o.done, () => store.setGoalDone(o.id, true)),
            ],
          ),
        ),
        _row(
          'Scadenza',
          Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    final d = await _pickDeadline(
                      context,
                      parseLocal(o.deadline),
                    );
                    if (d != null) store.setGoalDeadline(o.id, d);
                  },
                  child: Text(
                    o.deadline == null
                        ? 'Nessuna · tocca per sceglierla'
                        : '${formatDue(o.deadline!)} · '
                              '${deadlineLabel(o.deadline!)}',
                    style: TextStyle(
                      fontSize: 13,
                      color: o.deadline == null
                          ? C.faint
                          : _late(o)
                          ? C.danger
                          : C.text,
                    ),
                  ),
                ),
              ),
              if (o.deadline != null)
                IconButton(
                  tooltip: 'Togli la scadenza',
                  visualDensity: VisualDensity.compact,
                  icon: Ico(Ic.close, size: 16, color: C.muted),
                  onPressed: () => store.setGoalDeadline(o.id, null),
                ),
            ],
          ),
        ),
        if (!o.done && !o.paused && alerts.isNotEmpty)
          _row(
            'Avvisami',
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final d in alerts)
                  Pill(
                    goalAlertLabel(d),
                    height: 26,
                    fontSize: 12,
                    selected: alert == d,
                    onTap: () =>
                        store.setGoalAlert(o.id, alert == d ? null : d),
                  ),
              ],
            ),
          ),
        _row(
          'Progressi',
          ProjectProgressBar(progress: store.goalProgress(o)),
        ),
      ],
    );
  }
}

/// Crear un objetivo: qué, para cuándo y con qué aviso; y se abre.
Future<void> createGoalFlow(BuildContext context, {String? space}) async {
  final store = context.store;
  final name = TextEditingController();
  DateTime? deadline;
  int? alert;
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        final iso = deadline == null
            ? null
            : formatLocal(deadline!, time: false);
        final alerts = _alertsFor(iso);
        return SafeArea(
          child: SingleChildScrollView(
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
                const Eyebrow('Nuovo obiettivo'),
                const SizedBox(height: 10),
                TextField(
                  controller: name,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  style: const TextStyle(fontSize: 18),
                  decoration: const InputDecoration(hintText: 'Correre 10 km'),
                ),
                const SizedBox(height: 16),
                Text(
                  'Entro quando',
                  style: TextStyle(fontSize: 13, color: C.muted),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Pill(
                    iso == null ? 'Scegli una data' : formatDue(iso),
                    icon: Ic.flag,
                    selected: iso != null,
                    onTap: () async {
                      final d = await _pickDeadline(context, deadline);
                      if (d == null || !context.mounted) return;
                      setState(() {
                        deadline = d;
                        final can = _alertsFor(formatLocal(d, time: false));
                        // De entrada, un día antes (si aún se puede).
                        alert = can.contains(alert)
                            ? alert
                            : can.contains(1)
                            ? 1
                            : can.firstOrNull;
                      });
                    },
                  ),
                ),
                if (alerts.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  Text(
                    'Avvisami alle $goalAlertHour:00',
                    style: TextStyle(fontSize: 13, color: C.muted),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final d in alerts)
                        Pill(
                          goalAlertLabel(d),
                          selected: alert == d,
                          onTap: () =>
                              setState(() => alert = alert == d ? null : d),
                        ),
                    ],
                  ),
                ],
                const SizedBox(height: 20),
                WideButton('Crea', onTap: () => Navigator.pop(context, true)),
              ],
            ),
          ),
        );
      },
    ),
  );
  // Sin dispose: la hoja aún se está cerrando y usa el controlador.
  if (ok != true || !context.mounted) return;
  final o = store.createGoal(
    name.text.trim(),
    space: space,
    deadline: deadline,
    alertDays: alert,
  );
  await openObject(context, o.id);
}
