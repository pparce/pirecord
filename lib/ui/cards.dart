import 'dart:convert';

import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../data/projects.dart' show deadlineLabel;
import '../data/store.dart';
import 'calendar_screen.dart' show eventSummary;
import 'audio.dart';
import 'common.dart';
import 'copy_block.dart';
import 'habit_ui.dart';
import 'drawing.dart';
import 'icons.dart';
import 'folder_ui.dart' show FolderCard;
import 'note_lock.dart';
import 'share_ui.dart' show ShareBadge;
import 'payment_ui.dart';
import 'project_ui.dart' show ProjectCardInfo;
import 'reminder_ui.dart' show reminderSummary;
import 'theme.dart';

/// Tarjeta de un objeto en la rejilla de la pantalla principal.
class ObjCard extends StatelessWidget {
  const ObjCard({
    super.key,
    required this.store,
    required this.obj,
    required this.onOpen,
  });
  final Store store;
  final Obj obj;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<Set<String>>(
    // Al desbloquear (una nota, una categoría o un widget) se destapan solas.
    valueListenable: NoteLock.session,
    builder: (context, _, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final hidden = NoteLock.hidden(store, obj);
    if (obj.kind == Kind.cartella) {
      final card = FolderCard(store: store, obj: obj, onOpen: onOpen);
      return hidden
          ? LockedCard(obj: obj, onOpen: onOpen, preview: card)
          : card;
    }
    if (obj.kind == Kind.widget) {
      final card = WidgetCard(store: store, widgetObj: obj, onOpen: onOpen);
      return hidden
          ? LockedCard(obj: obj, onOpen: onOpen, preview: card)
          : card;
    }
    final blocks = store.blocksOf(obj.id);
    if (hidden) {
      final lines = _preview(blocks).skip(1).toList();
      return LockedCard(
        obj: obj,
        onOpen: onOpen,
        preview: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: lines.isNotEmpty
              ? lines
              : [
                  // Sin texto que enseñar: unas líneas de relleno.
                  for (final w in const [1.0, 0.8, 0.55])
                    FractionallySizedBox(
                      alignment: Alignment.centerLeft,
                      widthFactor: w,
                      child: Container(
                        height: 10,
                        margin: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          color: C.surface3,
                          borderRadius: BorderRadius.circular(5),
                        ),
                      ),
                    ),
                ],
        ),
      );
    }
    final image = blocks.where(
      (b) => b.kind == BlockKind.image && b.image != null,
    );
    if (obj.kind == Kind.immagine ||
        (image.isNotEmpty && blocks.first.kind == BlockKind.image)) {
      return _ImageCard(
        obj: obj,
        images: [for (final b in image) b.image!],
        onOpen: onOpen,
      );
    }

    return Panel(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Eyebrow(Kind.label(obj.kind)),
              if (ShareBadge.labelOf(obj) != null) ...[
                const SizedBox(width: 6),
                Tooltip(
                  message: ShareBadge.labelOf(obj)!,
                  child: Ico(Ic.share, size: 13, color: C.accent),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (obj.kind == Kind.task) ...[
                CheckSquare(
                  checked: obj.done,
                  size: 16,
                  onTap: () => store.updateObj(obj.id, {'done': !obj.done}),
                ),
                const SizedBox(width: 2),
              ],
              Expanded(
                child: Padding(
                  padding: EdgeInsets.only(top: obj.kind == Kind.task ? 4 : 0),
                  child: Text(
                    obj.title.isEmpty ? 'Senza titolo' : obj.title,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: obj.done ? C.faint : C.text,
                      decoration: obj.done ? TextDecoration.lineThrough : null,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (obj.kind == Kind.evento && obj.start != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Ico(Ic.eventOutlined, size: 13, color: C.accent),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    eventSummary(obj),
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                ),
              ],
            ),
          ],
          if (obj.kind == Kind.progetto) ...[
            const SizedBox(height: 8),
            ProjectCardInfo(store: store, obj: obj),
          ],
          if (obj.project case final p? when store.obj(p) != null) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Ico(Ic.project, size: 13, color: C.muted),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    store.obj(p)!.title.isEmpty
                        ? 'Progetto'
                        : store.obj(p)!.title,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                ),
              ],
            ),
          ],
          if (obj.kind == Kind.abitudine) ...[
            const SizedBox(height: 10),
            HabitWeekStrip(store: store, obj: obj),
          ],
          if (obj.kind == Kind.obiettivo &&
              obj.deadline != null &&
              !obj.done) ...[
            const SizedBox(height: 6),
            Text(
              deadlineLabel(obj.deadline!),
              style: TextStyle(fontSize: 12, color: C.muted),
            ),
          ],
          if (reminderSummary(obj) case final r?) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Ico(
                  obj.remindRepeat == Repeat.none ? Ic.bell : Ic.repeatRounded,
                  size: 13,
                  color: r.active ? C.accent : C.faint,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    r.text,
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                ),
              ],
            ),
          ],
          if (obj.kind == Kind.pagamento) ...[
            const SizedBox(height: 6),
            Row(
              children: [
                Ico(Ic.paymentsOutlined, size: 13, color: C.accent),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    paymentSummary(store, obj),
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                ),
              ],
            ),
          ],
          if (obj.kind == Kind.task &&
              (obj.due != null || obj.priority != 1)) ...[
            const SizedBox(height: 6),
            Text(
              [
                if (obj.due != null) formatDue(obj.due!),
                'Priorità ${priorityLabels[obj.priority.clamp(0, 2)].toLowerCase()}',
              ].join(' · '),
              style: TextStyle(fontSize: 12, color: C.muted),
            ),
          ],
          ..._preview(blocks),
        ],
      ),
    );
  }

  List<Widget> _preview(List<Block> blocks) {
    if (blocks.isEmpty) return const [];
    final b = blocks.first;
    final out = <Widget>[const SizedBox(height: 10)];
    switch (b.kind) {
      case BlockKind.text:
        if (b.text.trim().isEmpty) return const [];
        out.add(
          Text(
            b.text,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 13, color: C.text3, height: 1.45),
          ),
        );
      case BlockKind.checklist:
        final items = b.items;
        // Lo pendiente primero: en la vista previa se ve lo que queda por hacer.
        final order = checklistDisplayOrder(items);
        for (var k = 0; k < order.length && k < 5; k++) {
          final i = order[k];
          final it = items[i];
          out.add(
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                final next = [...items];
                next[i] = CheckItem(it.text, done: !it.done);
                store.updateBlock(b.id, {
                  'items': next.map((e) => e.toJson()).toList(),
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    CheckSquare(checked: it.done),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        it.text,
                        // Vista previa: una línea; entera, al abrir la nota.
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: it.done ? C.faint : C.text3,
                          decoration: it.done
                              ? TextDecoration.lineThrough
                              : null,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        if (items.length > 5) {
          out.add(
            Text(
              '+ ${items.length - 5}',
              style: TextStyle(fontSize: 12, color: C.muted),
            ),
          );
        }
      case BlockKind.copy:
        if (b.text.trim().isEmpty) return const [];
        out.add(CopyBlockPreview(store: store, block: b));
      case BlockKind.table:
        out.add(MiniTable(rows: b.rows.take(4).toList(), maxCols: 3));
      case BlockKind.drawing:
        // Tocar la miniatura abre la nota, no el lienzo.
        out.add(IgnorePointer(child: DrawingView(block: b)));
      case BlockKind.audio:
        if (b.audio == null) return const [];
        out.add(AudioBlockView(block: b, compact: true));
      default:
        return const [];
    }
    return out;
  }
}

class _ImageCard extends StatelessWidget {
  const _ImageCard({
    required this.obj,
    required this.images,
    required this.onOpen,
  });
  final Obj obj;
  final List<String> images;
  final VoidCallback onOpen;

  Widget _img(String data) => Image.memory(
    base64Decode(data),
    fit: BoxFit.cover,
    gaplessPlayback: true,
    cacheWidth: 600,
  );

  /// Una imagen, o un mosaico de hasta cuatro con «+N» si hay más.
  Widget _preview() {
    if (images.isEmpty) {
      return ColoredBox(
        color: C.surface3,
        child: Ico(Ic.imageOutlined, color: C.faint, size: 28),
      );
    }
    if (images.length == 1) return _img(images.first);
    final shown = images.take(4).toList();
    final more = images.length - shown.length;
    Widget cell(int i) => Stack(
      fit: StackFit.expand,
      children: [
        _img(shown[i]),
        if (i == shown.length - 1 && more > 0)
          ColoredBox(
            color: const Color(0x99000000),
            child: Center(
              child: Text(
                '+$more',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
      ],
    );
    const g = SizedBox(width: 2, height: 2);
    if (shown.length == 2) {
      return Row(
        children: [
          Expanded(child: cell(0)),
          g,
          Expanded(child: cell(1)),
        ],
      );
    }
    return Row(
      children: [
        Expanded(child: cell(0)),
        g,
        Expanded(
          child: Column(
            children: [
              Expanded(child: cell(1)),
              g,
              Expanded(
                child: shown.length == 3
                    ? cell(2)
                    : Row(
                        children: [
                          Expanded(child: cell(2)),
                          g,
                          Expanded(child: cell(3)),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Panel(
    onTap: onOpen,
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: images.length > 1 ? 140 : 96, child: _preview()),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: Text(
            [
              obj.title.isEmpty ? 'Immagine' : obj.title,
              if (images.length > 1) '${images.length} foto',
            ].join(' · '),
            style: TextStyle(fontSize: 13, color: C.text3),
          ),
        ),
      ],
    ),
  );
}

/// Tabla compacta (en tarjetas y vista previa).
class MiniTable extends StatelessWidget {
  const MiniTable({
    super.key,
    required this.rows,
    this.maxCols = 3,
    this.fontSize = 12,
  });
  final List<List<String>> rows;
  final int maxCols;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    if (rows.isEmpty) return const SizedBox.shrink();
    final cols = rows
        .map((r) => r.length)
        .reduce((a, b) => a > b ? a : b)
        .clamp(1, maxCols);
    return Container(
      decoration: BoxDecoration(
        color: C.border,
        border: Border.all(color: C.border),
        borderRadius: BorderRadius.circular(8),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var r = 0; r < rows.length; r++)
            Padding(
              padding: EdgeInsets.only(top: r == 0 ? 0 : 1),
              child: Row(
                children: [
                  for (var c = 0; c < cols; c++)
                    Expanded(
                      child: Container(
                        margin: EdgeInsets.only(left: c == 0 ? 0 : 1),
                        color: r == 0 ? C.surface2 : C.bg,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 6,
                        ),
                        child: Text(
                          c < rows[r].length ? rows[r][c] : '',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: fontSize,
                            color: r == 0 ? C.muted : C.text,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Un widget guardado, pintado a partir de su descripción (fuente, filtros, orden, vista).
class WidgetCard extends StatelessWidget {
  const WidgetCard({
    super.key,
    required this.store,
    required this.widgetObj,
    this.onOpen,
    this.compact = true,
  });
  final Store store;
  final Obj widgetObj;
  final VoidCallback? onOpen;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final w = widgetObj;
    final items = store.runWidget(w);
    final ofSource = store.objects.where((o) => o.kind == w.source).toList();
    final isTask = w.source == Kind.task;

    Widget body;
    if (w.source == Kind.pagamento) {
      // Pagos: lo que falta este mes y cuánto (filtro de espacio, si lo hay).
      body = PaymentsDueBody(
        store: store,
        compact: compact,
        space: w.filters
            .where((f) => f.field == 'space' && f.op == 'is')
            .firstOrNull
            ?.value,
      );
    } else if (w.view == 'count') {
      // Conteo: hechos sobre el total de lo que cumple los filtros (sin el de estado).
      final base = isTask ? store.runWidget(w, ignoreDone: true) : ofSource;
      final total = base.length;
      final done = isTask ? base.where((o) => o.done).length : items.length;
      final next = (isTask ? base : items).where((o) => !o.done).firstOrNull;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text.rich(
            TextSpan(
              text: '$done',
              children: [
                TextSpan(
                  text: ' / $total',
                  style: TextStyle(
                    fontSize: 14,
                    color: C.muted,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ],
            ),
            style: const TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : done / total,
              minHeight: 4,
              color: C.text,
              backgroundColor: C.border,
            ),
          ),
          if (next != null) ...[
            const SizedBox(height: 10),
            Text(
              'Prossimo: ${next.title.isEmpty ? 'senza titolo' : next.title}',
              maxLines: compact ? 1 : null,
              overflow: compact ? TextOverflow.ellipsis : null,
              style: TextStyle(fontSize: 13, color: C.text3),
            ),
          ],
        ],
      );
    } else {
      final shown = compact ? items.take(5).toList() : items;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (shown.isEmpty)
            Text(
              'Niente da mostrare',
              style: TextStyle(fontSize: 13, color: C.muted),
            ),
          for (final o in shown)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Row(
                children: [
                  if (isTask)
                    CheckSquare(
                      checked: o.done,
                      size: 16,
                      onTap: () => store.updateObj(o.id, {'done': !o.done}),
                    )
                  else
                    const SizedBox(width: 4),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      o.title.isEmpty ? 'Senza titolo' : o.title,
                      maxLines: compact ? 1 : null,
                      overflow: compact ? TextOverflow.ellipsis : null,
                      style: TextStyle(
                        fontSize: 14,
                        color: o.done ? C.faint : C.text,
                        decoration: o.done ? TextDecoration.lineThrough : null,
                      ),
                    ),
                  ),
                  if (isTask)
                    Text(
                      priorityLabels[o.priority.clamp(0, 2)],
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
                ],
              ),
            ),
          if (compact && items.length > shown.length)
            Text(
              '+ ${items.length - shown.length}',
              style: TextStyle(fontSize: 12, color: C.muted),
            ),
        ],
      );
    }

    return Panel(
      onTap: onOpen,
      borderColor: C.borderAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Eyebrow('Widget · ${Kind.label(w.source)}', color: C.accent),
          const SizedBox(height: 10),
          Text(
            w.title.isEmpty ? 'Widget' : w.title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 10),
          body,
        ],
      ),
    );
  }
}
