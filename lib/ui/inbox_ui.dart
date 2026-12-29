import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../notify/inbox.dart';
import 'comments_ui.dart';
import 'icons.dart';
import 'scope.dart';
import 'shell.dart' show openObject;
import 'theme.dart';

/// Arriba, junto a la lupa: la campanita con las alertas sin ver.
class InboxButton extends StatelessWidget {
  const InboxButton({super.key});

  @override
  Widget build(BuildContext context) {
    final inbox = context.app.reminders.inbox;
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final n = inbox.unread;
        return Semantics(
          button: true,
          label: n == 0 ? 'Notifiche' : 'Notifiche, $n da leggere',
          excludeSemantics: true,
          // El número va fuera del botón y encima: el borde del círculo se
          // pinta por delante de lo que hay dentro y lo tapaba.
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Material(
                color: Colors.transparent,
                shape: CircleBorder(side: BorderSide(color: C.borderAccent)),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => openInbox(context),
                  child: SizedBox.square(
                    dimension: 40,
                    child: Center(
                      child: Ico(
                        Ic.bell,
                        size: 20,
                        color: n == 0 ? C.text2 : C.text,
                      ),
                    ),
                  ),
                ),
              ),
              if (n > 0)
                Positioned(
                  top: -5,
                  right: -5,
                  child: IgnorePointer(child: _Badge(n)),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge(this.n);
  final int n;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minWidth: 17),
    height: 17,
    padding: const EdgeInsets.symmetric(horizontal: 4),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: C.accent,
      borderRadius: BorderRadius.circular(9),
      border: Border.all(color: C.bg, width: 1.5),
    ),
    child: Text(
      n > 99 ? '99+' : '$n',
      style: TextStyle(
        fontSize: 10,
        height: 1,
        fontWeight: FontWeight.w700,
        color: C.bg,
      ),
    ),
  );
}

/// La bandeja de alertas, en una hoja por encima de lo que se estaba viendo.
Future<void> openInbox(BuildContext context) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: C.bg,
  builder: (context) =>
      const FractionallySizedBox(heightFactor: 0.9, child: InboxPage()),
);

class InboxPage extends StatefulWidget {
  const InboxPage({super.key});

  @override
  State<InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<InboxPage> {
  /// 0: notificaciones; 1: todos los comentarios abiertos.
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final inbox = context.app.reminders.inbox;
    return ListenableBuilder(
      listenable: inbox,
      builder: (context, _) {
        final list = inbox.entries;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Notifiche',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          list.isEmpty
                              ? 'Nessuna notifica'
                              : inbox.unread == 0
                              ? 'Tutte lette'
                              : inbox.unread == 1
                              ? '1 da leggere'
                              : '${inbox.unread} da leggere',
                          style: TextStyle(fontSize: 13, color: C.muted),
                        ),
                      ],
                    ),
                  ),
                  if (inbox.unread > 0)
                    IconButton(
                      tooltip: 'Segna tutte come lette',
                      onPressed: inbox.readAll,
                      icon: Ico(Ic.readAll, size: 22, color: C.text2),
                    ),
                  if (list.isNotEmpty)
                    PopupMenuButton<String>(
                      tooltip: 'Altro',
                      color: C.surface2,
                      icon: Ico(Ic.moreVert, size: 22, color: C.text2),
                      onSelected: (v) => switch (v) {
                        'read' => inbox.clearRead(),
                        _ => _confirmClear(context, inbox),
                      },
                      itemBuilder: (_) => [
                        if (list.any((e) => e.read))
                          const PopupMenuItem(
                            value: 'read',
                            child: Text('Elimina le lette'),
                          ),
                        const PopupMenuItem(
                          value: 'all',
                          child: Text('Elimina tutte'),
                        ),
                      ],
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 0, label: Text('Notifiche')),
                  ButtonSegment(value: 1, label: Text('Commenti')),
                ],
                selected: {_tab},
                onSelectionChanged: (v) => setState(() => _tab = v.first),
              ),
            ),
            if (_tab == 1)
              Expanded(
                child: AllCommentsList(
                  onOpen: (c) async {
                    Navigator.of(context).pop();
                    CommentFocus.pending.value = c.id;
                    await openObject(context, c.note);
                  },
                ),
              )
            else
              Expanded(
                child: list.isEmpty
                    ? const _Empty()
                    : ListView(
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          for (final (i, e) in list.indexed) ...[
                            if (i == 0 || !_sameDay(list[i - 1].at, e.at))
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  20,
                                  16,
                                  20,
                                  6,
                                ),
                                child: Eyebrow(dayLabel(e.at, DateTime.now())),
                              ),
                            _EntryTile(key: ValueKey(e.key), entry: e),
                          ],
                        ],
                      ),
              ),
          ],
        );
      },
    );
  }

  Future<void> _confirmClear(BuildContext context, ReminderInbox inbox) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: C.surface2,
        title: const Text(
          'Eliminare tutte le notifiche?',
          style: TextStyle(fontSize: 17),
        ),
        content: Text(
          'Si svuota solo questo elenco: le note e i loro promemoria restano.',
          style: TextStyle(fontSize: 14, color: C.text3),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Annulla'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Elimina'),
          ),
        ],
      ),
    );
    if (yes ?? false) inbox.clear();
  }
}

bool _sameDay(DateTime a, DateTime b) =>
    a.year == b.year && a.month == b.month && a.day == b.day;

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

/// «Oggi», «Ieri» o «3 dicembre» (con el año si no es este).
String dayLabel(DateTime d, DateTime now) {
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Oggi';
  if (diff == 1) return 'Ieri';
  final s = '${d.day} ${_months[d.month - 1]}';
  return d.year == now.year ? s : '$s ${d.year}';
}

String _hhmm(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Ico(Ic.bell, size: 36, color: C.muted),
          SizedBox(height: 12),
          Text(
            'Qui trovi i promemoria che sono già suonati e i commenti che '
            'ti lasciano sulle note condivise.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: C.muted),
          ),
        ],
      ),
    ),
  );
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({super.key, required this.entry});
  final InboxEntry entry;

  @override
  Widget build(BuildContext context) {
    final inbox = context.app.reminders.inbox;
    final store = context.store;
    final o = store.obj(entry.id);
    final title = o == null
        ? entry.title
        : (o.title.trim().isEmpty ? Kind.label(o.kind) : o.title.trim());
    final isComment = entry.comment != null;
    final body = o == null
        ? 'Nota eliminata'
        : isComment
        ? entry.text
        : store.reminderBody(o);
    final read = entry.read;
    return Dismissible(
      key: ValueKey('d${entry.key}'),
      direction: DismissDirection.endToStart,
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 24),
        color: C.danger.withValues(alpha: 0.18),
        child: Ico(Ic.deleteOutline, size: 22, color: C.danger),
      ),
      onDismissed: (_) => _delete(context, inbox),
      child: InkWell(
        onTap: () async {
          inbox.setRead(entry, true);
          if (o == null) return;
          Navigator.of(context).pop();
          if (isComment) CommentFocus.pending.value = entry.comment;
          await openObject(context, entry.id);
        },
        onLongPress: () => _menu(context, inbox),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 4, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: read ? C.surface2 : C.accent.withValues(alpha: 0.16),
                  shape: BoxShape.circle,
                ),
                child: Ico(
                  isComment ? Ic.comment : Ic.bell,
                  size: 18,
                  color: read ? C.muted : C.accent,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isComment ? '${entry.who} · $title' : title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: read
                                  ? FontWeight.w400
                                  : FontWeight.w600,
                              color: read ? C.text3 : C.text,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _hhmm(entry.at),
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                        if (!read) ...[
                          const SizedBox(width: 6),
                          Container(
                            width: 8,
                            height: 8,
                            decoration: BoxDecoration(
                              color: C.accent,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (body.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          body,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13, color: C.muted),
                        ),
                      ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: 'Opzioni',
                color: C.surface2,
                icon: Ico(Ic.moreVert, size: 18, color: C.muted),
                onSelected: (v) => _act(context, inbox, v),
                itemBuilder: (_) => _items(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<PopupMenuEntry<String>> _items() => [
    PopupMenuItem(
      value: 'read',
      child: Text(entry.read ? 'Segna come da leggere' : 'Segna come letta'),
    ),
    const PopupMenuItem(value: 'delete', child: Text('Elimina')),
  ];

  void _act(BuildContext context, ReminderInbox inbox, String v) {
    if (v == 'read') {
      inbox.setRead(entry, !entry.read);
    } else {
      _delete(context, inbox);
    }
  }

  Future<void> _menu(BuildContext context, ReminderInbox inbox) async {
    final box = context.findRenderObject() as RenderBox?;
    final at = box == null
        ? Offset.zero
        : box.localToGlobal(box.size.centerRight(Offset.zero));
    final v = await showMenu<String>(
      context: context,
      color: C.surface2,
      position: RelativeRect.fromLTRB(at.dx, at.dy, at.dx, at.dy),
      items: _items(),
    );
    if (v != null && context.mounted) _act(context, inbox, v);
  }

  void _delete(BuildContext context, ReminderInbox inbox) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    inbox.remove(entry);
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Notifica eliminata'),
          // Con acción, un SnackBar se queda fijo hasta tocarlo; este se va solo.
          persist: false,
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'Annulla',
            onPressed: () => inbox.restore(entry),
          ),
        ),
      );
  }
}
