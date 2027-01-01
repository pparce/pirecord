import 'package:flutter/material.dart';

import '../data/comments.dart';
import '../data/notes.dart';
import '../data/store.dart';
import 'icons.dart';
import 'inbox_ui.dart' show dayLabel;
import 'scope.dart';
import 'theme.dart';

/// El comentario al que hay que llevar a la persona (desde una notificación o
/// la bandeja): la nota, al abrirse, va a lo comentado y lo enseña.
abstract final class CommentFocus {
  static final pending = ValueNotifier<String?>(null);
}

/// Quién firma lo que escribo y con qué ids me reconozco.
({String id, String name, Set<String> mine}) commentAuthor(
  BuildContext context,
) {
  final app = context.app;
  final store = context.store;
  final p = app.sync?.person;
  return (
    id: p?.id ?? store.nodeId,
    name: p?.name ?? '',
    mine: {?p?.id, store.nodeId},
  );
}

/// «Tu», o el nombre de quien lo escribió (el que le di yo, si es un contacto).
String commentWho(BuildContext context, Comment c) {
  final me = commentAuthor(context);
  if (me.mine.contains(c.by)) return 'Tu';
  final share = context.app.sync?.share;
  for (final p in share?.contacts ?? const []) {
    if (p.id == c.by && p.display.trim().isNotEmpty) return p.display.trim();
  }
  return c.byName.trim().isEmpty ? 'Qualcuno' : c.byName.trim();
}

String _time(DateTime d) {
  final now = DateTime.now();
  final hm =
      '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
  return '${dayLabel(d, now)} · $hm';
}

/// La hoja de comentarios de [note]. Con [anchor], el campo de abajo ya está
/// listo para comentar esa parte; con [block], solo los de ese bloque (con un
/// botón para verlos todos); con [highlight], ese comentario resaltado.
/// [onJump] lleva a lo comentado (cierra la hoja antes).
Future<void> showCommentsSheet(
  BuildContext context,
  String note, {
  CommentAnchor? anchor,
  String? block,
  String? highlight,
  void Function(Comment c)? onJump,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  backgroundColor: C.bg,
  builder: (_) => FractionallySizedBox(
    heightFactor: 0.85,
    child: CommentsPanel(
      note: note,
      anchor: anchor,
      block: block,
      highlight: highlight,
      onJump: onJump,
    ),
  ),
);

class CommentsPanel extends StatefulWidget {
  const CommentsPanel({
    super.key,
    required this.note,
    this.anchor,
    this.block,
    this.highlight,
    this.onJump,
  });
  final String note;
  final CommentAnchor? anchor;
  final String? block;
  final String? highlight;
  final void Function(Comment c)? onJump;

  @override
  State<CommentsPanel> createState() => _CommentsPanelState();
}

class _CommentsPanelState extends State<CommentsPanel> {
  final _text = TextEditingController();
  late CommentAnchor? _anchor = widget.anchor;
  late String? _block = widget.block ?? widget.anchor?.block;
  bool _showResolved = false;

  /// Si lo que se escribe es una respuesta: a qué comentario.
  Comment? _replyTo;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final t = _text.text.trim();
    if (t.isEmpty) return;
    final me = commentAuthor(context);
    final reply = _replyTo;
    context.store.addComment(
      widget.note,
      t,
      anchor: reply == null
          ? _anchor ?? const CommentAnchor.note()
          : const CommentAnchor.note(),
      by: me.id,
      byName: me.name,
      replyTo: reply?.id,
    );
    _text.clear();
    setState(() {
      _anchor = null;
      _replyTo = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // Los hilos: cada comentario con sus respuestas debajo.
        final all = store
            .commentsOf(widget.note)
            .where((c) => c.replyTo == null)
            .toList();
        final shown = [
          for (final c in all)
            if (_block == null || c.block == _block) c,
        ];
        final hl =
            widget.highlight == null || store.get(widget.highlight!) == null
            ? null
            : store.rootOf(Comment(store.get(widget.highlight!)!)).id;
        Widget tile(Comment c) => _CommentTile(
          key: ValueKey(c.id),
          comment: c,
          replies: store.repliesOf(c.id),
          highlighted: c.id == hl,
          highlightReply: widget.highlight,
          onJump: widget.onJump,
          onReply: () => setState(() {
            _replyTo = c;
            _anchor = null;
          }),
        );
        final open = shown.where((c) => !c.resolved).toList();
        final done = shown.where((c) => c.resolved).toList();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Commenti',
                      style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (_block != null)
                    TextButton(
                      onPressed: () => setState(() => _block = null),
                      child: Text('Mostra tutti (${all.length})'),
                    ),
                ],
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          _block == null
                              ? 'Nessun commento. Scrivi qui sotto per commentare '
                                    'tutta la nota, o tieni premuto su un testo, un '
                                    'elemento o un blocco per commentare quella parte.'
                              : 'Nessun commento su questa parte.',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 14, color: C.muted),
                        ),
                      ),
                    )
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                      children: [
                        for (final c in open) tile(c),
                        if (done.isNotEmpty)
                          TextButton(
                            onPressed: () =>
                                setState(() => _showResolved = !_showResolved),
                            child: Text(
                              '${_showResolved ? 'Nascondi' : 'Mostra'} risolti · ${done.length}',
                            ),
                          ),
                        if (_showResolved || done.any((c) => c.id == hl))
                          for (final c in done) tile(c),
                      ],
                    ),
            ),
            _Composer(
              controller: _text,
              replyTo: _replyTo == null ? null : commentWho(context, _replyTo!),
              onClearReply: () => setState(() => _replyTo = null),
              anchor: _anchor,
              place: _anchor == null ? null : _anchorPlace(store, _anchor!),
              onClearAnchor: () => setState(() => _anchor = null),
              onSend: _send,
            ),
          ],
        );
      },
    );
  }

  static String _anchorPlace(Store store, CommentAnchor a) {
    if (a.block == null) return 'Tutta la nota';
    final kind = store.get(a.block!)?['kind'];
    return switch (kind) {
      BlockKind.checklist => 'Elemento',
      BlockKind.table => 'Cella',
      BlockKind.copy => 'Campo da copiare',
      BlockKind.image => 'Immagine',
      BlockKind.drawing => 'Disegno',
      BlockKind.audio => 'Audio',
      BlockKind.widget => 'Widget',
      _ => 'Testo',
    };
  }
}

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    this.replyTo,
    this.onClearReply,
    required this.anchor,
    required this.place,
    required this.onClearAnchor,
    required this.onSend,
  });
  final TextEditingController controller;

  /// A quién se responde (su nombre), si es una respuesta.
  final String? replyTo;
  final VoidCallback? onClearReply;
  final CommentAnchor? anchor;
  final String? place;
  final VoidCallback onClearAnchor;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final a = anchor;
    return Container(
      padding: EdgeInsets.fromLTRB(
        16,
        10,
        8,
        10 + MediaQuery.of(context).viewInsets.bottom,
      ),
      decoration: BoxDecoration(
        color: C.surface,
        border: Border(top: BorderSide(color: C.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (replyTo != null)
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Rispondi a $replyTo',
                    style: TextStyle(fontSize: 12, color: C.accent),
                  ),
                ),
                IconButton(
                  tooltip: 'Non rispondere',
                  onPressed: onClearReply,
                  icon: Ico(Ic.close, size: 16, color: C.muted),
                ),
              ],
            ),
          if (a != null && replyTo == null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: _Quote(label: place ?? '', quote: a.quote),
                  ),
                  IconButton(
                    tooltip: 'Commenta tutta la nota',
                    onPressed: onClearAnchor,
                    icon: Ico(Ic.close, size: 16, color: C.muted),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: controller,
                  autofocus: a != null || replyTo != null,
                  minLines: 1,
                  maxLines: 5,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    hintText: replyTo != null
                        ? 'Scrivi una risposta…'
                        : a == null
                        ? 'Commenta tutta la nota…'
                        : 'Scrivi un commento…',
                  ),
                  onSubmitted: (_) => onSend(),
                ),
              ),
              IconButton(
                tooltip: 'Invia',
                onPressed: onSend,
                icon: Ico(Ic.send, size: 20, color: C.accent),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Lo comentado: dónde y, si hay, el trozo citado.
class _Quote extends StatelessWidget {
  const _Quote({required this.label, required this.quote, this.onTap});
  final String label;
  final String quote;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      decoration: BoxDecoration(
        color: C.accent.withValues(alpha: 0.08),
        border: Border(left: BorderSide(color: C.accent, width: 3)),
        borderRadius: BorderRadius.circular(4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            onTap == null ? label : '$label · vai',
            style: TextStyle(fontSize: 11, color: C.accent),
          ),
          if (quote.isNotEmpty)
            Text(
              '«$quote»',
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: C.text2, height: 1.35),
            ),
        ],
      ),
    ),
  );
}

class _CommentTile extends StatelessWidget {
  const _CommentTile({
    super.key,
    required this.comment,
    this.replies = const [],
    this.highlighted = false,
    this.highlightReply,
    this.onJump,
    this.onReply,
  });
  final Comment comment;
  final List<Comment> replies;
  final bool highlighted;

  /// La respuesta a la que se llegó (resaltada dentro del hilo).
  final String? highlightReply;
  final void Function(Comment c)? onJump;
  final VoidCallback? onReply;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final c = comment;
    final who = commentWho(context, c);
    final mine = who == 'Tu';
    final jump = onJump;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
      decoration: BoxDecoration(
        color: highlighted ? C.accent.withValues(alpha: 0.12) : C.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: highlighted ? C.accent : C.border),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Opacity(
              opacity: c.resolved ? 0.6 : 1,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          who,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _time(c.at),
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  _Quote(
                    label: store.commentPlace(c),
                    quote: c.quote,
                    onTap: c.block == null || jump == null
                        ? null
                        : () {
                            Navigator.of(context).pop();
                            jump(c);
                          },
                  ),
                  const SizedBox(height: 6),
                  Text(
                    c.text,
                    style: const TextStyle(fontSize: 15, height: 1.4),
                  ),
                  for (final r in replies)
                    _Reply(
                      key: ValueKey(r.id),
                      reply: r,
                      highlighted: r.id == highlightReply,
                    ),
                  if (onReply != null)
                    TextButton(
                      onPressed: onReply,
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        visualDensity: VisualDensity.compact,
                      ),
                      child: Text(
                        replies.isEmpty
                            ? 'Rispondi'
                            : 'Rispondi · ${replies.length} '
                                  '${replies.length == 1 ? 'risposta' : 'risposte'}',
                      ),
                    ),
                ],
              ),
            ),
          ),
          PopupMenuButton<String>(
            tooltip: 'Opzioni',
            color: C.surface2,
            icon: Ico(Ic.moreVert, size: 18, color: C.muted),
            onSelected: (v) {
              if (v == 'resolve') store.setCommentResolved(c.id, !c.resolved);
              if (v == 'delete') {
                // Con sus respuestas: sin él no tendrían sentido.
                for (final r in replies) {
                  store.delete(r.id);
                }
                store.delete(c.id);
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'resolve',
                child: Text(c.resolved ? 'Riapri' : 'Segna come risolto'),
              ),
              if (mine)
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Elimina', style: TextStyle(color: C.danger)),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Una respuesta dentro del hilo: quién, cuándo y qué.
class _Reply extends StatelessWidget {
  const _Reply({super.key, required this.reply, this.highlighted = false});
  final Comment reply;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final r = reply;
    final who = commentWho(context, r);
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 0, 6),
      decoration: BoxDecoration(
        color: highlighted ? C.accent.withValues(alpha: 0.12) : null,
        border: Border(left: BorderSide(color: C.border, width: 2)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '$who · ${_time(r.at)}',
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
                const SizedBox(height: 2),
                Text(r.text, style: const TextStyle(fontSize: 14, height: 1.4)),
              ],
            ),
          ),
          if (who == 'Tu')
            IconButton(
              tooltip: 'Elimina risposta',
              visualDensity: VisualDensity.compact,
              onPressed: () => context.store.delete(r.id),
              icon: Ico(Ic.close, size: 14, color: C.faint),
            ),
        ],
      ),
    );
  }
}

/// El botón de arriba en la nota: el bocadillo con cuántos comentarios abiertos.
class CommentsButton extends StatelessWidget {
  const CommentsButton({super.key, required this.note, required this.onTap});
  final String note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final n = context.store
        .commentsOf(note)
        .where((c) => !c.resolved && c.replyTo == null)
        .length;
    return Semantics(
      button: true,
      label: n == 0 ? 'Commenti' : 'Commenti, $n aperti',
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Material(
            color: C.bg,
            shape: CircleBorder(side: BorderSide(color: C.border)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: SizedBox.square(
                dimension: 44,
                child: Center(
                  child: Ico(
                    Ic.comment,
                    size: 20,
                    color: n == 0 ? C.text2 : C.accent,
                  ),
                ),
              ),
            ),
          ),
          if (n > 0)
            Positioned(
              top: -4,
              right: -4,
              child: IgnorePointer(
                child: Container(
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
                    '$n',
                    style: TextStyle(
                      fontSize: 10,
                      height: 1,
                      fontWeight: FontWeight.w700,
                      color: C.bg,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Debajo de un bloque comentado: «2 commenti», que abre los de ese bloque.
class BlockCommentsChip extends StatelessWidget {
  const BlockCommentsChip({
    super.key,
    required this.count,
    required this.onTap,
  });
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Ico(Ic.comment, size: 14, color: C.accent),
            const SizedBox(width: 4),
            Text(
              count == 1 ? '1 commento' : '$count commenti',
              style: TextStyle(fontSize: 12, color: C.accent),
            ),
          ],
        ),
      ),
    ),
  );
}

/// Todos los comentarios (los de todas las notas), para la bandeja.
class AllCommentsList extends StatelessWidget {
  const AllCommentsList({super.key, required this.onOpen});

  /// Abre la nota del comentario en él.
  final void Function(Comment c) onOpen;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        // Los hilos abiertos; una respuesta nueva sube su hilo.
        final latest = <String, Comment>{};
        for (final c in store.allComments) {
          final root = store.rootOf(c);
          if (root.resolved) continue;
          latest.putIfAbsent(root.id, () => c);
        }
        final list = latest.values.toList();
        if (list.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Ico(Ic.comment, size: 36, color: C.muted),
                  const SizedBox(height: 12),
                  Text(
                    'Qui trovi i commenti aperti di tutte le note: i tuoi e '
                    'quelli di chi condivide le note con te.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: C.muted),
                  ),
                ],
              ),
            ),
          );
        }
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
          children: [
            for (final c in list)
              InkWell(
                key: ValueKey(c.id),
                borderRadius: BorderRadius.circular(14),
                onTap: () => onOpen(c),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: 8,
                    horizontal: 4,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              _noteTitle(store, c.note),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          Text(
                            _time(c.at),
                            style: TextStyle(fontSize: 12, color: C.muted),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      _Quote(
                        label: store.commentPlace(store.rootOf(c)),
                        quote: store.rootOf(c).quote,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${commentWho(context, c)}'
                        '${c.replyTo == null ? '' : ' (risposta)'}: ${c.text}',
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, color: C.text2),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  static String _noteTitle(Store store, String id) {
    final o = store.obj(id);
    if (o == null) return '';
    return o.title.trim().isEmpty ? Kind.label(o.kind) : o.title.trim();
  }
}
