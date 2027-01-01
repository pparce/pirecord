import 'dart:async';
import 'dart:convert';

import 'dart:io' show File;

import 'package:cunning_document_scanner/cunning_document_scanner.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

import '../app_state.dart';
import '../data/comments.dart';
import '../data/notes.dart';
import '../data/projects.dart';
import '../data/record.dart';
import '../data/store.dart';
import 'calendar_screen.dart' show EventFields;
import 'reminder_ui.dart';
import 'payment_ui.dart' show PaymentFields;
import 'cards.dart';
import 'audio.dart';
import 'comments_ui.dart';
import 'common.dart';
import 'copy_block.dart';
import 'goals_screen.dart' show GoalFields;
import 'habit_ui.dart';
import 'drawing.dart';
import 'icons.dart';
import 'note_lock.dart';
import 'obj_actions.dart';
import 'project_ui.dart';
import 'scope.dart';
import 'share_ui.dart';
import 'shell.dart';
import 'theme.dart';
import 'transcribe_ui.dart';
import 'voice_screen.dart';

/// Un objeto abierto: propiedades arriba y bloques debajo (diseño «Oggetto a blocchi»).
class ObjectScreen extends StatefulWidget {
  const ObjectScreen({super.key, required this.id, this.onClose});
  final String id;

  /// Abierta en el panel de la derecha (escritorio ancho): «atrás» y borrar la
  /// cierran así en lugar de volver de pantalla.
  final VoidCallback? onClose;

  @override
  State<ObjectScreen> createState() => _ObjectScreenState();
}

class _ObjectScreenState extends State<ObjectScreen> {
  final _composer = TextEditingController();
  final _composerFocus = FocusNode();
  bool _blockMenu = false;

  /// Bloque de texto recién añadido desde la barra: se abre con el teclado.
  String? _focusBlock;

  @override
  void initState() {
    super.initState();
    _composer.addListener(() {
      final open = _composer.text.startsWith('/');
      if (open != _blockMenu) setState(() => _blockMenu = open);
    });
    CommentFocus.pending.addListener(_onCommentFocus);
    WidgetsBinding.instance.addPostFrameCallback((_) => _onCommentFocus());
  }

  @override
  void dispose() {
    CommentFocus.pending.removeListener(_onCommentFocus);
    _flashTimer?.cancel();
    _composer.dispose();
    _composerFocus.dispose();
    super.dispose();
  }

  Store get _store => context.store;

  // --- Comentarios ---------------------------------------------------------

  /// Un sitio por bloque, para llevar la vista a lo comentado.
  final _blockKeys = <String, GlobalKey>{};
  GlobalKey _keyOf(String block) => _blockKeys[block] ??= GlobalKey();

  /// Lo que se está enseñando desde un comentario: el bloque (y el elemento)
  /// resaltados un momento, y el comentario en una tarjeta abajo.
  String? _flashBlock;
  int? _flashItem;
  Timer? _flashTimer;
  Comment? _shown;

  /// Comentar [a] (o la nota entera): la hoja con el campo ya preparado.
  void _comment(CommentAnchor a) => unawaited(
    showCommentsSheet(context, widget.id, anchor: a, onJump: _jumpTo),
  );

  void _openComments({String? block, String? highlight}) => unawaited(
    showCommentsSheet(
      context,
      widget.id,
      block: block,
      highlight: highlight,
      onJump: _jumpTo,
    ),
  );

  /// Si se pidió ir a un comentario de esta nota (notificación, bandeja), se va.
  void _onCommentFocus() {
    final id = CommentFocus.pending.value;
    if (id == null || !mounted) return;
    final r = _store.get(id);
    if (r == null || r.type != 'comment' || r['parent'] != widget.id) return;
    CommentFocus.pending.value = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _jumpTo(Comment(r));
    });
  }

  /// Lleva la vista a lo comentado, lo resalta y deja el comentario a la vista.
  void _jumpTo(Comment c) {
    final store = _store;
    // Una respuesta lleva a lo que comenta su hilo.
    final root = store.rootOf(c);
    final b = root.block == null ? null : store.blockOf(root.block!);
    int? item;
    if (b != null && b.kind == BlockKind.checklist) {
      item = store.commentedItem(root, b.items);
    }
    setState(() {
      _shown = c;
      _flashBlock = b?.id;
      _flashItem = item;
    });
    final ctx = b == null ? null : _blockKeys[b.id]?.currentContext;
    if (ctx != null) {
      unawaited(
        Scrollable.ensureVisible(
          ctx,
          alignment: 0.25,
          duration: const Duration(milliseconds: 350),
          curve: Curves.easeOutCubic,
        ),
      );
    }
    _flashTimer?.cancel();
    _flashTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _flashBlock = _flashItem = null);
    });
  }

  void _submitComposer(String text) {
    final t = text.trim();
    if (t.isEmpty || t.startsWith('/')) return;
    _store.addBlock(widget.id, BlockKind.text, data: {'text': t});
    _composer.clear();
    _composerFocus.requestFocus();
  }

  Future<void> _addBlock(String kind) async {
    _composer.clear();
    switch (kind) {
      case BlockKind.table:
        _store.addBlock(
          widget.id,
          BlockKind.table,
          data: {
            'rows': [
              ['', '', ''],
              ['', '', ''],
            ],
          },
        );
      case BlockKind.checklist:
        _store.addBlock(
          widget.id,
          BlockKind.checklist,
          data: {
            'items': [const CheckItem('').toJson()],
          },
        );
      case BlockKind.image:
        await addImages(context, widget.id);
      case 'camera':
        await addImages(context, widget.id, camera: true);
      case 'documento':
        await addImages(context, widget.id, document: true);
      case BlockKind.drawing:
        final b = _store.addBlock(widget.id, BlockKind.drawing);
        await openDrawing(context, b.id);
        // Si se sale sin dibujar, el bloque vacío no se queda.
        if (_store.blockOf(b.id)?.strokes.isEmpty ?? true) {
          _store.delete(b.id);
        }
      case BlockKind.audio:
        final data = await recordAudio(context);
        if (data != null) {
          final b = _store.addBlock(widget.id, BlockKind.audio, data: data);
          if (mounted) autoTranscribe(context, _store, b.id);
        }
      case BlockKind.widget:
        if (!mounted) return;
        final wId = await _pickWidget(context);
        if (wId != null) {
          _store.addBlock(widget.id, BlockKind.widget, data: {'widget': wId});
        }
      case BlockKind.copy:
        final b = _store.addBlock(
          widget.id,
          BlockKind.copy,
          data: {'label': '', 'text': ''},
        );
        setState(() => _focusBlock = b.id);
      default:
        final b = _store.addBlock(
          widget.id,
          BlockKind.text,
          data: {'text': ''},
        );
        setState(() => _focusBlock = b.id);
    }
  }

  /// Bloques en orden, con las imágenes seguidas juntas (se ven en galería).
  static List<List<Block>> _groups(List<Block> blocks) {
    final out = <List<Block>>[];
    for (final b in blocks) {
      final isImg = b.kind == BlockKind.image && b.image != null;
      if (isImg &&
          out.isNotEmpty &&
          out.last.first.kind == BlockKind.image &&
          out.last.first.image != null) {
        out.last.add(b);
      } else {
        out.add([b]);
      }
    }
    return out;
  }

  void _close() {
    final close = widget.onClose;
    if (close != null) {
      close();
    } else {
      Navigator.of(context).pop();
    }
  }

  Future<void> _dictate() async {
    final r = await Navigator.of(context).push<VoiceResult>(
      MaterialPageRoute(builder: (_) => VoiceScreen(targetObject: widget.id)),
    );
    if (r?.search != null && mounted) _close();
  }

  Future<void> _menu() async {
    final o = _store.obj(widget.id);
    if (o == null) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              ListTile(
                leading: Ico(
                  o.pinned ? Ic.pushPin : Ic.pushPinOutlined,
                  size: 20,
                  color: C.text2,
                ),
                title: Text(o.pinned ? 'Togli da fissate' : 'Fissa in alto'),
                onTap: () => Navigator.pop(context, 'pin'),
              ),
              ListTile(
                leading: Ico(Ic.bell, size: 20, color: C.text2),
                title: Text(
                  o.remind == null ? 'Notificami…' : 'Cambia notifica',
                ),
                onTap: () => Navigator.pop(context, 'remind'),
              ),
              ListTile(
                leading: Ico(Ic.labelOutline, size: 20, color: C.text2),
                title: Text(
                  _store.liveCategories(o).isEmpty
                      ? 'Aggiungi a una categoria'
                      : 'Categorie…',
                ),
                onTap: () => Navigator.pop(context, 'cat'),
              ),
              if (o.kind != Kind.widget)
                ListTile(
                  leading: Ico(
                    o.locked ? Ic.lockOpen : Ic.lockOutline,
                    size: 20,
                    color: C.text2,
                  ),
                  title: Text(
                    o.locked ? 'Togli la protezione' : 'Proteggi la nota',
                  ),
                  subtitle: o.locked
                      ? null
                      : Text(
                          'Si apre solo con impronta, volto, PIN o password',
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                  onTap: () => Navigator.pop(context, 'lock'),
                ),
              if (NoteLock.isOpen(_store, o))
                ListTile(
                  leading: Ico(Ic.lockOutline, size: 20, color: C.text2),
                  title: const Text('Blocca ora'),
                  subtitle: Text(
                    'Già vista: torna nascosta finché non la sblocchi',
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                  onTap: () => Navigator.pop(context, 'lockNow'),
                ),
              ListTile(
                leading: Ico(Ic.hexagonOutlined, size: 20, color: C.text2),
                title: const Text('Sposta in un altro spazio'),
                onTap: () => Navigator.pop(context, 'space'),
              ),
              if (AppState.isHub && o.kind != Kind.widget)
                ListTile(
                  leading: Ico(Ic.share, size: 20, color: C.text2),
                  title: Text(
                    ShareBadge.labelOf(o) == null
                        ? 'Condividi con…'
                        : 'Condivisione',
                  ),
                  onTap: () => Navigator.pop(context, 'share'),
                ),
              if (o.kind != Kind.task)
                ListTile(
                  leading: Ico(Ic.swapHoriz, size: 20, color: C.text2),
                  title: const Text('Cambia tipo'),
                  onTap: () => Navigator.pop(context, 'kind'),
                ),
              ListTile(
                leading: Ico(Ic.deleteOutline, size: 20, color: C.danger),
                title: Text('Elimina', style: TextStyle(color: C.danger)),
                onTap: () => Navigator.pop(context, 'delete'),
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted) return;
    switch (choice) {
      case 'pin':
        _store.setPinned(o.id, !o.pinned);
      case 'remind':
        await editReminder(context, o);
      case 'lock':
        await NoteLock.toggle(context, o);
      case 'lockNow':
        NoteLock.lockNow(_store, [o]);
        _close();
      case 'share':
        await showShareSheet(context, o.id);
      case 'cat':
        final c = await pickCategories(
          context,
          current: _store.liveCategories(o),
        );
        if (c != null) _store.setCategories(o.id, c);
      case 'delete':
        if (o.kind == Kind.progetto) _store.unlinkProject(o.id);
        _store.deleteObj(widget.id);
        _close();
      case 'space':
        final id = await _pickSpace(context, o.space);
        if (id != null) _store.updateObj(o.id, {'space': id});
      case 'kind':
        final k = await _pickKind(context);
        if (k != null) _store.updateObj(o.id, {'kind': k});
    }
  }

  /// [child] con lo de los comentarios: resaltado si se acaba de llevar a él
  /// (y no es un elemento de lista, que se resalta solo) y «N commenti» debajo.
  Widget _commented(List<Block> g, List<Comment> open, Widget child) {
    final id = g.first.id;
    final n = open.where((c) => g.any((b) => b.id == c.block)).length;
    final flash = _flashBlock == id && _flashItem == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: flash ? const EdgeInsets.all(6) : EdgeInsets.zero,
          decoration: BoxDecoration(
            color: flash
                ? C.accent.withValues(alpha: 0.14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: child,
        ),
        if (n > 0)
          BlockCommentsChip(
            count: n,
            onTap: () => _openComments(block: id),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    return Scaffold(
      body: ListenableBuilder(
        listenable: Listenable.merge([store, NoteLock.session]),
        builder: (context, _) {
          final o = store.obj(widget.id);
          if (o == null) {
            return SafeArea(
              child: Center(
                child: Text('Eliminato', style: TextStyle(color: C.muted)),
              ),
            );
          }
          // Protegida y otra vez bloqueada (la app se cerró o «Blocca ora»)
          // con ella abierta: tapada hasta desbloquear.
          if (NoteLock.hidden(store, o)) {
            return LockedCover(
              title: o.title.isEmpty ? 'Nota protetta' : o.title,
              onUnlock: () => NoteLock.unlock(context, o),
              onClose: _close,
            );
          }
          final blocks = store.blocksOf(o.id);
          final open = store
              .commentsOf(o.id)
              .where((c) => !c.resolved && c.replyTo == null)
              .toList();
          final shown = _shown == null ? null : store.get(_shown!.id);
          return SafeArea(
            child: Constrained(
              child: Stack(
                children: [
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                        child: Row(
                          children: [
                            RoundButton(
                              icon: Ic.chevronLeft,
                              tooltip: widget.onClose == null
                                  ? 'Indietro'
                                  : 'Chiudi',
                              onTap: _close,
                            ),
                            Expanded(
                              child: Text(
                                '${Kind.label(o.kind)} · ${store.spaceName(o.space)}',
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 13, color: C.muted),
                              ),
                            ),
                            CommentsButton(note: o.id, onTap: _openComments),
                            const SizedBox(width: 8),
                            RoundButton(
                              icon: Ic.moreHoriz,
                              tooltip: 'Altro',
                              onTap: _menu,
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: ListView(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
                          children: [
                            SyncedTextField(
                              key: ValueKey('title-${o.id}'),
                              value: o.title,
                              hint: 'Senza titolo',
                              style: const TextStyle(
                                fontSize: 30,
                                fontWeight: FontWeight.w600,
                                letterSpacing: -0.6,
                              ),
                              onChanged: (v) =>
                                  store.updateObj(o.id, {'title': v}),
                            ),
                            if (ShareBadge.labelOf(o) != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: ShareBadge(
                                    obj: o,
                                    onTap: () => showShareSheet(context, o.id),
                                  ),
                                ),
                              ),
                            const SizedBox(height: 14),
                            _Properties(obj: o),
                            Padding(
                              padding: EdgeInsets.symmetric(vertical: 18),
                              child: Divider(height: 1, color: C.divider),
                            ),
                            for (final g in _groups(blocks))
                              Padding(
                                key: ValueKey(g.first.id),
                                padding: const EdgeInsets.only(bottom: 16),
                                child: KeyedSubtree(
                                  key: _keyOf(g.first.id),
                                  child: _commented(
                                    g,
                                    open,
                                    g.length > 1
                                        ? ImageGallery(
                                            blocks: g,
                                            siblings: blocks,
                                          )
                                        : _BlockView(
                                            block: g.first,
                                            siblings: blocks,
                                            autofocus:
                                                g.first.id == _focusBlock,
                                            onComment: _comment,
                                            onOpenComments: () => _openComments(
                                              block: g.first.id,
                                            ),
                                            onOpenComment: (id) =>
                                                _openComments(
                                                  block: g.first.id,
                                                  highlight: id,
                                                ),
                                            flashItem: g.first.id == _flashBlock
                                                ? _flashItem
                                                : null,
                                          ),
                                  ),
                                ),
                              ),
                            if (blocks.isEmpty)
                              GestureDetector(
                                onTap: () => _addBlock(BlockKind.text),
                                child: Text(
                                  'Scrivi qualcosa, o aggiungi un blocco con i '
                                  'pulsanti qui sotto.',
                                  style: TextStyle(
                                    fontSize: 15,
                                    color: C.faint,
                                  ),
                                ),
                              ),
                            if (o.kind == Kind.progetto)
                              ProjectItems(store: store, project: o),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (shown != null && !shown.deleted && !_blockMenu)
                    Positioned(
                      left: 16,
                      right: 16,
                      bottom: 90,
                      child: _ShownComment(
                        comment: Comment(shown),
                        onAll: () {
                          final id = shown.id;
                          setState(() => _shown = null);
                          _openComments(highlight: id);
                        },
                        onClose: () => setState(() => _shown = null),
                      ),
                    ),
                  if (_blockMenu)
                    Positioned(
                      left: 20,
                      right: 20,
                      bottom: 90,
                      child: _BlockMenu(
                        filter: _composer.text.substring(1).toLowerCase(),
                        onPick: _addBlock,
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: _Composer(
                      controller: _composer,
                      focus: _composerFocus,
                      onSubmit: _submitComposer,
                      onMic: _dictate,
                      onAdd: _addBlock,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Lo que se puede añadir dentro de una nota: la barra rápida, el menú de «/» y la
/// cuadrícula del «+» salen de aquí, así no se desincronizan. (tipo, nombre, icono)
List<(String, String, IconGlyph)> blockTools() => [
  (BlockKind.text, 'Testo', Ic.notes),
  (BlockKind.checklist, 'Checklist', Ic.checkBoxOutlined),
  (BlockKind.copy, 'Da copiare', Ic.copy),
  (BlockKind.table, 'Tabella', Ic.tableChartOutlined),
  (BlockKind.image, 'Immagini', Ic.photoLibraryOutlined),
  if (ImagePicker().supportsImageSource(ImageSource.camera))
    ('camera', 'Foto', Ic.photoCameraOutlined),
  if (canScanDocuments) ('documento', 'Documento', Ic.documentScan),
  (BlockKind.drawing, 'Disegno', Ic.drawing),
  if (canRecordAudio) (BlockKind.audio, 'Audio', Ic.voice),
  (BlockKind.widget, 'Widget', Ic.gridViewOutlined),
];

/// El «+» de dentro de una nota: la misma cuadrícula que «nueva nota», con lo que
/// se puede añadir a esta. Devuelve el tipo elegido (null si se cierra).
Future<String?> showAddBlockSheet(
  BuildContext context,
) => showModalBottomSheet<String>(
  context: context,
  isScrollControlled: true,
  builder: (context) => SafeArea(
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 4, 4, 12),
            child: Eyebrow('Aggiungi alla nota'),
          ),
          GridView.extent(
            // Casillas de ~96 px: 4 por fila en el móvil, más y más pequeñas en
            // escritorio.
            maxCrossAxisExtent: 96,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 0.95,
            children: [
              for (final (kind, label, icon) in blockTools())
                NewTile(
                  icon: icon,
                  label: label,
                  onTap: () => Navigator.pop(context, kind),
                ),
            ],
          ),
        ],
      ),
    ),
  ),
);

class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.focus,
    required this.onSubmit,
    required this.onMic,
    required this.onAdd,
  });
  final TextEditingController controller;
  final FocusNode focus;
  final ValueChanged<String> onSubmit;
  final VoidCallback onMic;
  final ValueChanged<String> onAdd;

  // Solo el campo, «+» y el micrófono: todo lo que se puede añadir está en el «+»
  // (antes, además, una barra de accesos rápidos encima).
  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: C.bg,
      border: Border(top: BorderSide(color: C.divider)),
    ),
    child: _input(context),
  );

  Widget _input(BuildContext context) => Container(
    height: 76,
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Row(
      children: [
        Expanded(
          child: Container(
            height: 48,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.centerLeft,
            decoration: BoxDecoration(
              color: C.surface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: C.border),
            ),
            child: TextField(
              controller: controller,
              focusNode: focus,
              style: const TextStyle(fontSize: 15),
              textInputAction: TextInputAction.done,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'Scrivi qui (o / per i blocchi)',
              ),
              onSubmitted: onSubmit,
            ),
          ),
        ),
        const SizedBox(width: 10),
        // Todo lo que se puede añadir, en la misma cuadrícula que «nueva nota»;
        // junto al micrófono, a mano del pulgar.
        Tooltip(
          message: 'Aggiungi',
          child: Material(
            color: C.surface,
            shape: CircleBorder(side: BorderSide(color: C.border)),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: () async {
                final kind = await showAddBlockSheet(context);
                if (kind != null) onAdd(kind);
              },
              child: SizedBox(
                width: 48,
                height: 48,
                child: Ico(Ic.add, size: 22, color: C.text),
              ),
            ),
          ),
        ),
        const SizedBox(width: 10),
        MicButton(onTap: onMic, label: 'Detta'),
      ],
    ),
  );
}

class _BlockMenu extends StatelessWidget {
  const _BlockMenu({required this.filter, required this.onPick});
  final String filter;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final items = blockTools()
        .map((t) => (t.$1, t.$2, t.$3))
        .where((i) => i.$2.toLowerCase().startsWith(filter))
        .toList();
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: C.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: C.borderStrong),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(10, 8, 10, 4),
            child: Eyebrow('Aggiungi blocco'),
          ),
          for (var i = 0; i < items.length; i++)
            Material(
              color: i == 0 ? C.surface3 : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              child: InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => onPick(items[i].$1),
                child: SizedBox(
                  height: 44,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Row(
                      children: [
                        Ico(
                          items[i].$3,
                          size: 18,
                          color: i == 0 ? C.text : C.text2,
                        ),
                        const SizedBox(width: 12),
                        Text(
                          items[i].$2,
                          style: TextStyle(
                            fontSize: 14,
                            color: i == 0 ? C.text : C.text2,
                          ),
                        ),
                      ],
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

// ---------------------------------------------------------------------------- propiedades

class _Properties extends StatelessWidget {
  const _Properties({required this.obj});
  final Obj obj;

  Future<void> _editCategories(BuildContext context) async {
    final store = context.store;
    final picked = await pickCategories(
      context,
      current: store.liveCategories(obj),
    );
    if (picked != null) store.setCategories(obj.id, picked);
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final o = obj;
    final linked = o.link == null ? null : store.obj(o.link!);
    Widget row(String label, Widget value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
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
    const v = TextStyle(fontSize: 13);

    return Column(
      children: [
        if (o.kind == Kind.notifica) ReminderRow(obj: o),
        if (o.kind == Kind.evento) EventFields(store: store, obj: o),
        if (o.kind == Kind.pagamento) PaymentFields(store: store, obj: o),
        if (o.kind == Kind.abitudine) HabitFields(store: store, obj: o),
        if (o.kind == Kind.obiettivo) GoalFields(store: store, obj: o),
        if (o.kind == Kind.progetto) ProjectFields(store: store, obj: o),
        if (o.kind != Kind.progetto)
          ProjectRow(store: store, obj: o),
        if (o.kind == Kind.task) ...[
          row(
            'Stato',
            GestureDetector(
              onTap: () => store.updateObj(o.id, {'done': !o.done}),
              child: Row(
                children: [
                  CheckSquare(checked: o.done, size: 16),
                  const SizedBox(width: 8),
                  Text(o.done ? 'Fatto' : 'Da fare', style: v),
                ],
              ),
            ),
          ),
          row(
            'Scadenza',
            GestureDetector(
              onTap: () async {
                final now = DateTime.now();
                final d = await showDatePicker(
                  context: context,
                  initialDate: DateTime.tryParse(o.due ?? '') ?? now,
                  firstDate: DateTime(now.year - 5),
                  lastDate: DateTime(now.year + 10),
                );
                if (d != null) store.updateObj(o.id, {'due': isoDay(d)});
              },
              onLongPress: () => store.updateObj(o.id, {'due': null}),
              child: Text(
                o.due == null ? 'Nessuna' : formatDue(o.due!),
                style: v.copyWith(color: o.due == null ? C.faint : C.text),
              ),
            ),
          ),
          row(
            'Priorità',
            Align(
              alignment: Alignment.centerLeft,
              child: Pill(
                priorityLabels[o.priority.clamp(0, 2)],
                height: 24,
                fontSize: 13,
                onTap: () =>
                    store.updateObj(o.id, {'priority': (o.priority + 1) % 3}),
              ),
            ),
          ),
        ],
        if (o.kind != Kind.notifica) ReminderRow(obj: o),
        row(
          'Data',
          Text(
            formatDate(DateTime.fromMillisecondsSinceEpoch(o.created)),
            style: v,
          ),
        ),
        row(
          'Categorie',
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final c in store.liveCategories(o))
                GestureDetector(
                  key: ValueKey('cat-$c'),
                  onTap: () => _editCategories(context),
                  onLongPress: () => store.setCategories(
                    o.id,
                    o.categories.where((x) => x != c).toList(),
                  ),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: C.surface2,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(store.categoryName(c), style: v),
                  ),
                ),
              GestureDetector(
                onTap: () => _editCategories(context),
                child: Text(
                  '+ categoria',
                  style: TextStyle(fontSize: 13, color: C.faint),
                ),
              ),
            ],
          ),
        ),
        row(
          'Tag',
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in o.tags)
                GestureDetector(
                  onLongPress: () => store.updateObj(o.id, {
                    'tags': o.tags.where((x) => x != t).toList(),
                  }),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      border: Border.all(color: C.borderStrong),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(t, style: v),
                  ),
                ),
              GestureDetector(
                onTap: () async {
                  final t = await pickTag(context, exclude: o.tags);
                  if (t != null && t.isNotEmpty && !o.tags.contains(t)) {
                    store.updateObj(o.id, {
                      'tags': [...o.tags, t],
                    });
                  }
                },
                child: Text(
                  '+ tag',
                  style: TextStyle(fontSize: 13, color: C.faint),
                ),
              ),
            ],
          ),
        ),
        row(
          'Collegato',
          GestureDetector(
            onTap: () async {
              if (linked != null) {
                await openObject(context, linked.id);
                return;
              }
              final id = await _pickObject(context, exclude: o.id);
              if (id != null) store.updateObj(o.id, {'link': id});
            },
            onLongPress: () => store.updateObj(o.id, {'link': null}),
            child: Text(
              linked == null
                  ? '+ collega'
                  : (linked.title.isEmpty ? 'Senza titolo' : linked.title),
              style: v.copyWith(color: linked == null ? C.faint : C.accent),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------- bloques

class _BlockView extends StatelessWidget {
  const _BlockView({
    required this.block,
    required this.siblings,
    this.autofocus = false,
    this.onComment,
    this.onOpenComments,
    this.onOpenComment,
    this.flashItem,
  });
  final Block block;
  final List<Block> siblings;
  final bool autofocus;

  /// Comentar una parte de este bloque (abre la hoja de comentarios).
  final void Function(CommentAnchor a)? onComment;

  /// Los comentarios de este bloque.
  final VoidCallback? onOpenComments;

  /// Un comentario concreto (se tocó el texto marcado).
  final ValueChanged<String>? onOpenComment;
  final int? flashItem;

  Future<void> _actions(BuildContext context) async {
    final store = context.store;
    final i = siblings.indexWhere((b) => b.id == block.id);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            if (i > 0)
              ListTile(
                leading: Ico(Ic.arrowUpward, size: 20, color: C.text2),
                title: const Text('Sposta su'),
                onTap: () => Navigator.pop(context, 'up'),
              ),
            if (i < siblings.length - 1)
              ListTile(
                leading: Ico(Ic.arrowDownward, size: 20, color: C.text2),
                title: const Text('Sposta giù'),
                onTap: () => Navigator.pop(context, 'down'),
              ),
            if (onComment != null)
              ListTile(
                leading: Ico(Ic.comment, size: 20, color: C.text2),
                title: const Text('Commenta questo blocco'),
                onTap: () => Navigator.pop(context, 'comment'),
              ),
            ListTile(
              leading: Ico(Ic.deleteOutline, size: 20, color: C.danger),
              title: Text('Elimina blocco', style: TextStyle(color: C.danger)),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    switch (choice) {
      case 'comment':
        onComment?.call(CommentAnchor(block: block.id, quote: _snippet(block)));
      case 'delete':
        store.delete(block.id);
      case 'up':
        final before = i - 2 >= 0 ? siblings[i - 2].order : null;
        store.updateBlock(block.id, {
          'order': orderBetween(before, siblings[i - 1].order),
        });
      case 'down':
        final after = i + 2 < siblings.length ? siblings[i + 2].order : null;
        store.updateBlock(block.id, {
          'order': orderBetween(siblings[i + 1].order, after),
        });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final child = switch (block.kind) {
      BlockKind.table => _TableBlock(
        block: block,
        onComment: onComment,
        onOpenComment: onOpenComment,
      ),
      BlockKind.checklist => _ChecklistBlock(
        block: block,
        onComment: onComment,
        onOpenComments: onOpenComments,
        onOpenComment: onOpenComment,
        flashItem: flashItem,
      ),
      BlockKind.image =>
        block.image == null
            ? const SizedBox.shrink()
            : GestureDetector(
                onTap: () => showImages(context, [block], 0),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.memory(
                    base64Decode(block.image!),
                    gaplessPlayback: true,
                  ),
                ),
              ),
      BlockKind.copy => CopyBlockView(
        store: store,
        block: block,
        autofocus: autofocus,
      ),
      BlockKind.drawing => DrawingView(block: block),
      BlockKind.audio =>
        block.audio == null
            ? const SizedBox.shrink()
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AudioBlockView(block: block),
                  TranscribeBar(block: block),
                ],
              ),
      BlockKind.widget => Builder(
        builder: (context) {
          final w = block.widgetId == null ? null : store.obj(block.widgetId!);
          if (w == null) {
            return Text('Widget eliminato', style: TextStyle(color: C.faint));
          }
          return WidgetCard(
            store: store,
            widgetObj: w,
            compact: false,
            onOpen: () => openObject(context, w.id),
          );
        },
      ),
      _ => SyncedTextField(
        key: ValueKey('text-${block.id}'),
        value: block.text,
        hint: 'Testo',
        autofocus: autofocus,
        maxLines: null,
        style: TextStyle(fontSize: 15, height: 1.5, color: C.text2),
        onChanged: (v) => store.updateBlock(block.id, {'text': v}),
        marks: [
          for (final c in store.commentsOf(block.parent))
            if (c.block == block.id &&
                !c.resolved &&
                c.replyTo == null &&
                c.quote.isNotEmpty)
              (quote: c.quote, start: c.start, comment: c.id),
        ],
        onMarkTap: onOpenComment,
        onComment: onComment == null
            ? null
            : (q, start) => onComment!(
                CommentAnchor(
                  block: block.id,
                  quote: q.isEmpty ? _snippet(block) : q,
                  start: q.isEmpty ? null : start,
                ),
              ),
      ),
    };
    return GestureDetector(onLongPress: () => _actions(context), child: child);
  }
}

/// Lo comentado en un campo: el trozo citado (cerca de [start] si se repite)
/// o, con `quote: null`, todo el texto (un elemento, una celda).
typedef TextMark = ({String? quote, int? start, String comment});

/// Pinta lo comentado resaltado, como un marcador, y dice qué hay bajo un toque.
class _MarkedController extends TextEditingController {
  _MarkedController({super.text});

  List<TextMark> marks = const [];

  List<(int, int, String)> _ranges() {
    final t = text;
    final out = <(int, int, String)>[];
    for (final m in marks) {
      final r = m.quote == null
          ? (t.trim().isEmpty ? null : (0, t.length))
          : findQuote(t, m.quote!, m.start);
      if (r != null) out.add((r.$1, r.$2, m.comment));
    }
    out.sort((a, b) => a.$1.compareTo(b.$1));
    return out;
  }

  /// El comentario marcado en la posición [offset], si hay.
  String? markAt(int offset) {
    for (final (a, b, id) in _ranges()) {
      if (offset >= a && offset <= b) return id;
    }
    return null;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final ranges = _ranges();
    // Mientras el teclado compone una palabra, lo de siempre (su subrayado).
    if (ranges.isEmpty || (withComposing && value.isComposingRangeValid)) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final t = text;
    final marked = TextStyle(
      backgroundColor: C.accent.withValues(alpha: 0.24),
      decorationColor: C.accent,
    );
    final children = <TextSpan>[];
    var at = 0;
    for (final (a, b, _) in ranges) {
      if (b <= at) continue;
      final from = a < at ? at : a;
      if (from > at) children.add(TextSpan(text: t.substring(at, from)));
      children.add(TextSpan(text: t.substring(from, b), style: marked));
      at = b;
    }
    if (at < t.length) children.add(TextSpan(text: t.substring(at)));
    return TextSpan(style: style, children: children);
  }
}

/// Un trozo para citar un bloque entero: el principio de su texto, si tiene.
String _snippet(Block b) {
  final t = b.text.trim().replaceAll(RegExp(r'\s+'), ' ');
  return t.length > 120 ? '${t.substring(0, 120)}…' : t;
}

class _ChecklistBlock extends StatefulWidget {
  const _ChecklistBlock({
    required this.block,
    this.onComment,
    this.onOpenComments,
    this.onOpenComment,
    this.flashItem,
  });
  final Block block;
  final void Function(CommentAnchor a)? onComment;
  final VoidCallback? onOpenComments;

  /// Abre un comentario concreto (se tocó lo marcado).
  final ValueChanged<String>? onOpenComment;

  /// El elemento al que se acaba de llevar (desde un comentario): resaltado.
  final int? flashItem;

  @override
  State<_ChecklistBlock> createState() => _ChecklistBlockState();
}

class _ChecklistBlockState extends State<_ChecklistBlock> {
  /// Un foco por posición en los datos (los campos van por posición también).
  final _nodes = <int, FocusNode>{};
  FocusNode _node(int i) => _nodes[i] ??= FocusNode();

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  /// Lleva el cursor al elemento [i] en cuanto esté en pantalla.
  void _focusSoon(int i) => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _node(i).requestFocus();
  });

  @override
  Widget build(BuildContext context) {
    final block = widget.block;
    final store = context.store;
    final items = block.items;
    void save(List<CheckItem> next) => store.updateBlock(block.id, {
      'items': next.map((e) => e.toJson()).toList(),
    });

    /// «Siguiente» en el teclado: un elemento nuevo justo debajo, con el cursor.
    /// En uno vacío, se acaba la lista (se cierra el teclado).
    void submitted(int i) {
      final current = Block(store.get(block.id)!).items;
      if (i >= current.length || current[i].text.trim().isEmpty) {
        _node(i).unfocus();
        return;
      }
      save([...current]..insert(i + 1, const CheckItem('')));
      _focusSoon(i + 1);
    }

    /// Quita el elemento [i]. Si tenía el cursor, este pasa al de encima (tal como
    /// se ve: pendientes y luego hechos) y el teclado sigue abierto.
    Future<void> remove(int i) async {
      final hadFocus = _node(i).hasFocus;
      if (hadFocus) {
        // Primero se guarda lo que se estaba escribiendo (al perder el foco):
        // los campos van por posición y, si no, iría a parar al de debajo.
        _node(i).unfocus();
        await Future<void>.delayed(Duration.zero);
      }
      final current = Block(store.get(block.id)!).items;
      if (i >= current.length) return;
      final shown = checklistDisplayOrder(current);
      final at = shown.indexOf(i);
      final above = at > 0 ? shown[at - 1] : null;
      save([...current]..removeAt(i));
      if (hadFocus && above != null) _focusSoon(above > i ? above - 1 : above);
    }

    void add() {
      final current = Block(store.get(block.id)!).items;
      save([...current, const CheckItem('')]);
      _focusSoon(current.length);
    }

    // Pendientes arriba y hechas abajo (solo al enseñarlas; los datos no se mueven).
    final order = checklistDisplayOrder(items);
    // Los elementos con comentarios abiertos llevan un bocadillo y van marcados.
    final itemComments = <int, List<Comment>>{};
    for (final c in store.commentsOf(block.parent)) {
      if (c.block != block.id || c.resolved || c.replyTo != null) continue;
      final at = store.commentedItem(c, items);
      if (at != null) (itemComments[at] ??= []).add(c);
    }
    final commented = itemComments.keys.toSet();
    final doneCount = items.where((e) => e.done).length;
    final pendingCount = items.length - doneCount;

    Widget row(int i) => AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        color: widget.flashItem == i
            ? C.accent.withValues(alpha: 0.16)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          CheckSquare(
            checked: items[i].done,
            size: 18,
            onTap: () {
              final next = [...items];
              next[i] = CheckItem(items[i].text, done: !items[i].done);
              save(next);
            },
          ),
          const SizedBox(width: 4),
          Expanded(
            child: SyncedTextField(
              key: ValueKey('${block.id}-$i'),
              focusNode: _node(i),
              value: items[i].text,
              hint: 'Elemento',
              style: TextStyle(
                fontSize: 15,
                color: items[i].done ? C.faint : C.text,
                decoration: items[i].done ? TextDecoration.lineThrough : null,
              ),
              onChanged: (v) {
                final current = Block(store.get(block.id)!).items;
                if (i >= current.length) return;
                final next = [...current];
                next[i] = CheckItem(v, done: current[i].done);
                save(next);
              },
              onSubmitted: (_) => submitted(i),
              marks: [
                for (final c in itemComments[i] ?? const <Comment>[])
                  (quote: null, start: null, comment: c.id),
              ],
              onMarkTap: widget.onOpenComment,
              onComment: widget.onComment == null
                  ? null
                  : (_, _) => widget.onComment!(
                      CommentAnchor(
                        block: block.id,
                        item: i,
                        quote: items[i].text,
                      ),
                    ),
            ),
          ),
          if (commented.contains(i))
            Semantics(
              button: true,
              label: 'Commenti su questo elemento',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: widget.onOpenComments,
                child: SizedBox(
                  width: 28,
                  height: 36,
                  child: Center(
                    child: Ico(Ic.comment, size: 15, color: C.accent),
                  ),
                ),
              ),
            ),
          // La X: con el elemento vacío o con el cursor en él (aunque tenga texto).
          ListenableBuilder(
            listenable: _node(i),
            builder: (context, _) => items[i].text.isEmpty || _node(i).hasFocus
                // Parte del campo para los toques: tocarla no le quita el foco antes
                // (en escritorio, un clic fuera lo quitaría y la X desaparecería).
                ? TextFieldTapRegion(
                    child: Semantics(
                      button: true,
                      label: 'Elimina elemento',
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => remove(i),
                        child: SizedBox(
                          width: 36,
                          height: 36,
                          child: Center(
                            child: Ico(Ic.close, size: 16, color: C.faint),
                          ),
                        ),
                      ),
                    ),
                  )
                : const SizedBox(width: 36, height: 36),
          ),
        ],
      ),
    );

    void deleteDone() {
      final before = [...items];
      save(items.where((e) => !e.done).toList());
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(
              doneCount == 1
                  ? '1 elemento completato eliminato'
                  : '$doneCount elementi completati eliminati',
            ),
            persist: false,
            duration: const Duration(seconds: 5),
            action: SnackBarAction(
              label: 'Annulla',
              onPressed: () => save(before),
            ),
          ),
        );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in order.take(pendingCount)) row(i),
        GestureDetector(
          onTap: add,
          child: Padding(
            padding: EdgeInsets.only(left: 6, top: 6),
            child: Text(
              '+ Aggiungi',
              style: TextStyle(fontSize: 14, color: C.faint),
            ),
          ),
        ),
        if (doneCount > 0) ...[
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Completati · $doneCount',
                  style: TextStyle(
                    fontSize: 12,
                    color: C.muted,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              TextButton(
                onPressed: deleteDone,
                style: TextButton.styleFrom(
                  foregroundColor: C.danger,
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Elimina'),
              ),
            ],
          ),
          for (final i in order.skip(pendingCount)) row(i),
        ],
      ],
    );
  }
}

class _TableBlock extends StatelessWidget {
  const _TableBlock({required this.block, this.onComment, this.onOpenComment});
  final Block block;
  final void Function(CommentAnchor a)? onComment;
  final ValueChanged<String>? onOpenComment;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final rows = block.rows;
    final comments = [
      for (final c in store.commentsOf(block.parent))
        if (c.block == block.id && !c.resolved && c.replyTo == null) c,
    ];
    final cols = rows.isEmpty
        ? 0
        : rows.map((r) => r.length).reduce((a, b) => a > b ? a : b);
    void save(List<List<String>> next) =>
        store.updateBlock(block.id, {'rows': next});
    List<List<String>> current() => Block(store.get(block.id)!).rows;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final cellW = cols == 0
                ? 0.0
                : (c.maxWidth / cols).clamp(96.0, 400.0);
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Container(
                decoration: BoxDecoration(
                  color: C.border,
                  border: Border.all(color: C.border),
                  borderRadius: BorderRadius.circular(10),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var r = 0; r < rows.length; r++)
                      Padding(
                        padding: EdgeInsets.only(top: r == 0 ? 0 : 1),
                        child: Row(
                          children: [
                            for (var col = 0; col < cols; col++)
                              Container(
                                width: cellW - (col == 0 ? 2 : 1),
                                margin: EdgeInsets.only(left: col == 0 ? 0 : 1),
                                color: r == 0 ? C.surface2 : C.bg,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 10,
                                ),
                                child: SyncedTextField(
                                  key: ValueKey('${block.id}-$r-$col'),
                                  value: col < rows[r].length
                                      ? rows[r][col]
                                      : '',
                                  hint: r == 0 ? 'Colonna' : '',
                                  marks: [
                                    for (final c in comments)
                                      if (c.cell == '$r:$col')
                                        (
                                          quote: null,
                                          start: null,
                                          comment: c.id,
                                        ),
                                  ],
                                  onMarkTap: onOpenComment,
                                  onComment: onComment == null
                                      ? null
                                      : (_, _) => onComment!(
                                          CommentAnchor(
                                            block: block.id,
                                            cell: '$r:$col',
                                            quote: col < rows[r].length
                                                ? rows[r][col]
                                                : '',
                                          ),
                                        ),
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: r == 0 ? C.muted : C.text,
                                  ),
                                  onChanged: (v) {
                                    final next = current()
                                        .map((x) => [...x])
                                        .toList();
                                    if (r >= next.length) return;
                                    while (next[r].length <= col) {
                                      next[r].add('');
                                    }
                                    next[r][col] = v;
                                    save(next);
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            GestureDetector(
              onTap: () =>
                  save([...rows, List.filled(cols == 0 ? 1 : cols, '')]),
              child: Text(
                '+ riga',
                style: TextStyle(fontSize: 13, color: C.faint),
              ),
            ),
            const SizedBox(width: 16),
            GestureDetector(
              onTap: () => save([
                for (final r in rows) [...r, ''],
                if (rows.isEmpty) [''],
              ]),
              child: Text(
                '+ colonna',
                style: TextStyle(fontSize: 13, color: C.faint),
              ),
            ),
            if (rows.length > 1) ...[
              const SizedBox(width: 16),
              GestureDetector(
                onTap: () => save(rows.sublist(0, rows.length - 1)),
                child: Text(
                  '− riga',
                  style: TextStyle(fontSize: 13, color: C.faint),
                ),
              ),
            ],
            if (cols > 1) ...[
              const SizedBox(width: 16),
              GestureDetector(
                onTap: () => save([
                  for (final r in rows)
                    r.length >= cols ? r.sublist(0, cols - 1) : r,
                ]),
                child: Text(
                  '− colonna',
                  style: TextStyle(fontSize: 13, color: C.faint),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

/// Campo de texto ligado a un valor del almacén. Mientras se escribe, los cambios se
/// guardan con un pequeño retraso; si llega un cambio de otro dispositivo, solo se
/// aplica cuando el campo no tiene el foco (para no mover el cursor a nadie).
class SyncedTextField extends StatefulWidget {
  const SyncedTextField({
    super.key,
    required this.value,
    required this.onChanged,
    this.onSubmitted,
    this.hint = '',
    this.style,
    this.maxLines = 1,
    this.autofocus = false,
    this.focusNode,
    this.onComment,
    this.marks = const [],
    this.onMarkTap,
    this.raw = false,
  });

  /// Código, claves…: sin mayúscula automática ni correcciones.
  final bool raw;

  final bool autofocus;

  /// Si se da, el menú del texto (mantener pulsado, seleccionar) trae
  /// «Commenta», con lo seleccionado ('' si no hay selección) y dónde empieza.
  final void Function(String quote, int start)? onComment;

  /// Lo comentado, marcado en el texto; tocarlo (sin estar escribiendo en el
  /// campo) llama a [onMarkTap] con el comentario.
  final List<TextMark> marks;
  final ValueChanged<String>? onMarkTap;

  /// Foco de fuera (para que quien lo usa pueda llevar el cursor a este campo).
  final FocusNode? focusNode;
  final String value;
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;
  final String hint;
  final TextStyle? style;
  final int? maxLines;

  @override
  State<SyncedTextField> createState() => _SyncedTextFieldState();
}

class _SyncedTextFieldState extends State<SyncedTextField> {
  late final _ctrl = _MarkedController(text: widget.value)
    ..marks = widget.marks;

  /// Si el campo ya tenía el foco al tocarlo: entonces el toque es para
  /// escribir, no para abrir el comentario.
  bool _focusedAtDown = false;
  final _own = FocusNode();
  FocusNode get _focus => widget.focusNode ?? _own;
  Timer? _debounce;

  void _onFocus() {
    if (!_focus.hasFocus) _flush();
  }

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocus);
  }

  @override
  void didUpdateWidget(SyncedTextField old) {
    super.didUpdateWidget(old);
    final was = old.focusNode ?? _own;
    if (!identical(was, _focus)) {
      was.removeListener(_onFocus);
      _focus.addListener(_onFocus);
    }
    if (!_focus.hasFocus && _debounce == null && widget.value != _ctrl.text) {
      _ctrl.text = widget.value;
    }
    _ctrl.marks = widget.marks;
  }

  void _flush() {
    if (_debounce == null) return;
    _debounce!.cancel();
    _debounce = null;
    if (_ctrl.text != widget.value) widget.onChanged(_ctrl.text);
  }

  @override
  void dispose() {
    // Lo pendiente se guarda fuera del desmontaje (el árbol está bloqueado aquí).
    if (_debounce != null) {
      _debounce!.cancel();
      final text = _ctrl.text;
      final changed = text != widget.value;
      final cb = widget.onChanged;
      if (changed) scheduleMicrotask(() => cb(text));
    }
    _focus.removeListener(_onFocus);
    _ctrl.dispose();
    _own.dispose();
    super.dispose();
  }

  void _onTap() {
    final tap = widget.onMarkTap;
    if (tap == null || _focusedAtDown || widget.marks.isEmpty) return;
    final id = _ctrl.markAt(_ctrl.selection.baseOffset);
    if (id == null) return;
    _focus.unfocus();
    tap(id);
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _focusedAtDown = _focus.hasFocus,
    child: _field(context),
  );

  Widget _field(BuildContext context) => TextField(
    onTap: _onTap,
    controller: _ctrl,
    focusNode: _focus,
    autofocus: widget.autofocus,
    maxLines: widget.maxLines,
    minLines: 1,
    style: widget.style,
    keyboardType: widget.maxLines == 1
        ? TextInputType.text
        : TextInputType.multiline,
    // Primera letra en mayúscula (título, texto, elementos de lista).
    textCapitalization: widget.raw
        ? TextCapitalization.none
        : TextCapitalization.sentences,
    autocorrect: !widget.raw,
    enableSuggestions: !widget.raw,
    textInputAction: widget.onSubmitted != null ? TextInputAction.next : null,
    // Al escribir, la lista se desplaza para que el cursor quede a la vista por
    // encima de la barra de abajo de la nota (76 px, flota sobre la lista);
    // con los 20 px de serie, la línea nueva quedaba tapada por ella.
    scrollPadding: const EdgeInsets.fromLTRB(20, 20, 20, 76 + 24),
    decoration: InputDecoration(hintText: widget.hint),
    // Con «siguiente», quien usa el campo decide adónde va el cursor (una lista
    // crea el elemento nuevo y lo enfoca); si no, Flutter saltaría al campo que
    // haya debajo en la pantalla, antes de que exista el nuevo.
    onEditingComplete: widget.onSubmitted == null ? null : () {},
    contextMenuBuilder: (context, state) {
      final onComment = widget.onComment;
      if (onComment == null) {
        return AdaptiveTextSelectionToolbar.editableText(
          editableTextState: state,
        );
      }
      final v = state.textEditingValue;
      final sel = v.selection;
      final raw = sel.isValid && !sel.isCollapsed ? sel.textInside(v.text) : '';
      final quote = raw.trim();
      final start = sel.isValid
          ? sel.start + (raw.length - raw.trimLeft().length)
          : 0;
      return AdaptiveTextSelectionToolbar.buttonItems(
        anchors: state.contextMenuAnchors,
        buttonItems: [
          ...state.contextMenuButtonItems,
          ContextMenuButtonItem(
            label: 'Commenta',
            onPressed: () {
              state.hideToolbar();
              onComment(quote, start);
            },
          ),
        ],
      );
    },
    onChanged: (_) {
      _debounce?.cancel();
      _debounce = Timer(const Duration(milliseconds: 350), _flush);
    },
    onSubmitted: widget.onSubmitted == null
        ? null
        : (v) {
            _flush();
            widget.onSubmitted!(v);
          },
  );
}

// ---------------------------------------------------------------------------- selectores

/// Elige una o varias imágenes de la galería (o hace una foto) y las devuelve en
/// base64, reducidas para que viajen bien cifradas.
Future<List<String>> pickImagesBase64({bool camera = false}) async {
  final picker = ImagePicker();
  const side = 1600.0, quality = 80;
  final files = camera
      ? [
          ?await picker.pickImage(
            source: ImageSource.camera,
            maxWidth: side,
            maxHeight: side,
            imageQuality: quality,
          ),
        ]
      : await picker.pickMultiImage(
          maxWidth: side,
          maxHeight: side,
          imageQuality: quality,
        );
  return [for (final f in files) base64Encode(await f.readAsBytes())];
}

/// Si hay escáner de documentos: el del sistema, en Android (ML Kit, por Google Play
/// Services, sin registrar nada) e iOS (VisionKit).
bool get canScanDocuments =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.android ||
        defaultTargetPlatform == TargetPlatform.iOS);

/// Escanea un documento con el escáner del sistema: bordes, recorte, enderezado y
/// varias páginas seguidas. Devuelve las páginas en orden (vacío si se cancela).
///
/// Un móvil Android sin Google Play Services no tiene escáner: lanza
/// [CunningDocumentScannerException] y quien llama cae a la cámara normal.
Future<List<String>> scanDocumentBase64() async {
  final result = await CunningDocumentScanner.scanDocuments(noOfPages: 30);
  if (result == null) return const [];
  try {
    return [
      for (final path in result.images)
        await compute(_pageToJpegBase64, await File(path).readAsBytes()),
    ];
  } finally {
    // Las páginas van en la nota: los ficheros del escáner sobran.
    unawaited(CunningDocumentScanner.cleanCache().catchError((_) {}));
  }
}

/// Una página escaneada, como máximo de 2200 px por lado (se lee bien una hoja entera
/// sin que la nota pese como la foto original) y en JPEG.
String _pageToJpegBase64(Uint8List bytes) {
  const side = 2200;
  var page = img.decodeImage(bytes);
  if (page == null) return base64Encode(bytes);
  if (page.width > side || page.height > side) {
    page = page.width >= page.height
        ? img.copyResize(
            page,
            width: side,
            interpolation: img.Interpolation.average,
          )
        : img.copyResize(
            page,
            height: side,
            interpolation: img.Interpolation.average,
          );
  }
  return base64Encode(img.encodeJpg(page, quality: 82));
}

/// Añade a [objId] las imágenes elegidas, una por bloque (así cada una se
/// sincroniza por su cuenta). Devuelve cuántas. Con [document], del escáner de
/// documentos (si el móvil no tiene, de la cámara, y lo dice).
Future<int> addImages(
  BuildContext context,
  String objId, {
  bool camera = false,
  bool document = false,
}) async {
  final store = context.store;
  try {
    var images = const <String>[];
    if (document) {
      try {
        images = await scanDocumentBase64();
      } on CunningDocumentScannerException catch (e) {
        if (e.code == 'permission_denied') rethrow;
        debugPrint('Escáner de documentos no disponible ($e)');
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Scanner documenti non disponibile su questo telefono: uso la fotocamera.',
              ),
            ),
          );
        }
        images = await pickImagesBase64(camera: true);
      }
    } else {
      images = await pickImagesBase64(camera: camera);
    }
    for (final img in images) {
      store.addBlock(objId, BlockKind.image, data: {'image': img});
    }
    return images.length;
  } catch (e) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Impossibile aggiungere le immagini: $e')),
      );
    }
    return 0;
  }
}

/// Varias imágenes seguidas: en cuadrícula. Tocar una la abre a pantalla
/// completa; mantener pulsada, sus acciones (mover, eliminar).
class ImageGallery extends StatelessWidget {
  const ImageGallery({super.key, required this.blocks, required this.siblings});
  final List<Block> blocks;
  final List<Block> siblings;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth >= 560 ? 3 : 2;
      const gap = 6.0;
      final side = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var i = 0; i < blocks.length; i++)
            SizedBox(
              width: side,
              height: side,
              child: GestureDetector(
                onTap: () => showImages(context, blocks, i),
                onLongPress: () => _BlockView(
                  block: blocks[i],
                  siblings: siblings,
                )._actions(context),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    base64Decode(blocks[i].image!),
                    fit: BoxFit.cover,
                    gaplessPlayback: true,
                    cacheWidth: (side * 2).round(),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

/// Visor a pantalla completa: se pasa de una a otra deslizando y se amplía con
/// dos dedos.
Future<void> showImages(BuildContext context, List<Block> images, int index) =>
    Navigator.of(context).push(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => _ImageViewer(images: images, index: index),
      ),
    );

class _ImageViewer extends StatefulWidget {
  const _ImageViewer({required this.images, required this.index});
  final List<Block> images;
  final int index;

  @override
  State<_ImageViewer> createState() => _ImageViewerState();
}

class _ImageViewerState extends State<_ImageViewer> {
  late final _pages = PageController(initialPage: widget.index);
  late int _at = widget.index;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: C.bg,
    body: Stack(
      children: [
        PageView.builder(
          controller: _pages,
          itemCount: widget.images.length,
          onPageChanged: (i) => setState(() => _at = i),
          itemBuilder: (context, i) => InteractiveViewer(
            maxScale: 5,
            child: Center(
              child: Image.memory(
                base64Decode(widget.images[i].image!),
                gaplessPlayback: true,
              ),
            ),
          ),
        ),
        SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                RoundButton(
                  icon: Ic.close,
                  tooltip: 'Chiudi',
                  onTap: () => Navigator.of(context).pop(),
                ),
                const Spacer(),
                if (widget.images.length > 1)
                  Text(
                    '${_at + 1} / ${widget.images.length}',
                    style: TextStyle(fontSize: 13, color: C.text2),
                  ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

Future<String?> _pickWidget(BuildContext context) {
  final store = context.store;
  final widgets = store.objects.where((o) => o.kind == Kind.widget).toList();
  return showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Eyebrow('Scegli un widget'),
          ),
          if (widgets.isEmpty)
            Padding(
              padding: EdgeInsets.all(20),
              child: Text(
                'Non hai ancora widget. Creane uno dalla scheda Widget.',
                style: TextStyle(color: C.muted),
              ),
            ),
          for (final w in widgets)
            ListTile(
              leading: Ico(Ic.gridViewOutlined, size: 20, color: C.text2),
              title: Text(w.title.isEmpty ? 'Widget' : w.title),
              onTap: () => Navigator.pop(context, w.id),
            ),
        ],
      ),
    ),
  );
}

Future<String?> _pickObject(BuildContext context, {required String exclude}) {
  final store = context.store;
  final list =
      store.objects
          .where((o) => o.id != exclude && o.kind != Kind.widget)
          .toList()
        ..sort(
          (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
        );
  return showModalBottomSheet<String>(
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
              child: Eyebrow('Collega a'),
            ),
            for (final o in list)
              ListTile(
                title: Text(o.title.isEmpty ? 'Senza titolo' : o.title),
                subtitle: Text(
                  Kind.label(o.kind),
                  style: TextStyle(color: C.muted, fontSize: 12),
                ),
                onTap: () => Navigator.pop(context, o.id),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<String?> _pickSpace(BuildContext context, String current) {
  final spaces = context.store.spaces;
  return showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 12),
        children: [
          for (final s in spaces)
            ListTile(
              leading: Ico(
                Ic.hexagonOutlined,
                size: 20,
                color: s.id == current ? C.accent : C.text2,
              ),
              title: Text(s['name'] as String? ?? ''),
              onTap: () => Navigator.pop(context, s.id),
            ),
        ],
      ),
    ),
  );
}

Future<String?> _pickKind(BuildContext context) => showModalBottomSheet<String>(
  context: context,
  builder: (context) => SafeArea(
    child: ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        for (final k in [Kind.nota, Kind.lista, Kind.tabella, Kind.immagine])
          ListTile(
            title: Text(Kind.label(k)),
            onTap: () => Navigator.pop(context, k),
          ),
      ],
    ),
  ),
);

/// El comentario al que se acaba de llevar, abajo sobre la nota: quién, qué
/// parte y qué dijo.
class _ShownComment extends StatelessWidget {
  const _ShownComment({
    required this.comment,
    required this.onAll,
    required this.onClose,
  });
  final Comment comment;
  final VoidCallback onAll;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = comment;
    final store = context.store;
    final root = store.rootOf(c);
    return Material(
      color: C.surface2,
      elevation: 6,
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Ico(Ic.comment, size: 18, color: C.accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${commentWho(context, c)}'
                    '${c.replyTo == null ? '' : ' ha risposto'}'
                    ' · ${store.commentPlace(root)}',
                    style: TextStyle(fontSize: 12, color: C.accent),
                  ),
                  if (root.quote.isNotEmpty)
                    Text(
                      '«${root.quote}»',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: C.muted),
                    ),
                  const SizedBox(height: 2),
                  Text(
                    c.text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, height: 1.35),
                  ),
                  TextButton(
                    onPressed: onAll,
                    style: TextButton.styleFrom(
                      padding: EdgeInsets.zero,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('Tutti i commenti · rispondi'),
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Chiudi',
              onPressed: onClose,
              icon: Ico(Ic.close, size: 16, color: C.muted),
            ),
          ],
        ),
      ),
    );
  }
}
