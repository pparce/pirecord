import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../data/record.dart';
import '../data/store.dart';
import '../voice/voice_service.dart';
import 'cards.dart';
import 'common.dart';
import 'icons.dart';
import 'note_lock.dart';
import 'scope.dart';
import 'theme.dart';

/// Editor de un widget (diseño «Widget personalizzato»): la descripción se guarda como
/// dato y la vista previa se recalcula al momento.
class WidgetEditorScreen extends StatefulWidget {
  const WidgetEditorScreen({super.key, this.id, this.onClose});

  /// `null` para uno nuevo.
  final String? id;

  /// En la ventana de escritorio: cerrarla (en vez de volver atrás).
  final VoidCallback? onClose;

  @override
  State<WidgetEditorScreen> createState() => _WidgetEditorScreenState();
}

class _WidgetEditorScreenState extends State<WidgetEditorScreen> {
  final TextEditingController _title = TextEditingController();
  late final TextEditingController _command = TextEditingController();
  String _source = Kind.task;
  List<WidgetFilter> _filters = const [
    WidgetFilter('due', 'before', 'domani'),
    WidgetFilter('done', 'isNot', 'true'),
  ];
  String _sort = 'priority';
  String _view = 'list';
  // Id fijo para la vista previa: un registro en memoria que no se guarda.
  final _previewId = newId();

  static const _sources = [
    Kind.task,
    Kind.nota,
    Kind.lista,
    Kind.tabella,
    Kind.pagamento,
  ];
  static const _sorts = {
    'priority': 'Priorità ↓',
    'due': 'Scadenza ↑',
    'title': 'Titolo',
    'recent': 'Recenti',
  };
  static const _views = {'list': 'Lista', 'count': 'Conteggio'};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Una vez, con lo guardado. Aquí y no en initState: leer el almacén pide el
    // AppScope, y en initState aún no se puede.
    if (_loaded) return;
    _loaded = true;
    final existing = widget.id == null ? null : context.store.obj(widget.id!);
    _title.text = existing?.title ?? 'Da fare oggi';
    if (existing != null) {
      _source = existing.source;
      _filters = existing.filters;
      _sort = existing.sort;
      _view = existing.view;
    }
  }

  bool _loaded = false;

  VoiceService? _voice;

  /// Dicta la orden en el campo de abajo; al parar, se aplica.
  Future<void> _dictate() async {
    final v = _voice;
    if (v != null && v.listening) {
      await v.stop();
      return;
    }
    if (_command.text.trim().isNotEmpty) {
      _applyCommand(_command.text);
      return;
    }
    final voice = _voice ??= VoiceService()
      ..addListener(() {
        final vv = _voice!;
        if (vv.text.isNotEmpty) _command.text = vv.text;
        if (!vv.listening && vv.text.isNotEmpty) {
          _applyCommand(vv.text);
          vv.text = '';
        }
        if (mounted) setState(() {});
      });
    if (!await voice.init()) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Dettatura non disponibile: scrivi il comando.'),
          ),
        );
      }
      return;
    }
    await voice.start();
  }

  @override
  void dispose() {
    _voice?.dispose();
    _title.dispose();
    _command.dispose();
    super.dispose();
  }

  Map<String, Object?> get _data => {
    'title': _title.text.trim(),
    'source': _source,
    'filters': _filters.map((f) => f.toJson()).toList(),
    'sort': _sort,
    'view': _view,
  };

  void _save() {
    final store = context.store;
    if (widget.id == null) {
      store.createObj(Kind.widget, title: _title.text.trim(), extra: _data);
    } else {
      store.updateObj(widget.id!, _data);
    }
    _close();
  }

  /// «…»: como en una nota, lo que no se usa a diario (eliminar).
  Future<void> _menu() async {
    final w = widget.id == null ? null : context.store.obj(widget.id!);
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            if (w != null)
              ListTile(
                leading: Ico(
                  w.locked ? Ic.lockOpen : Ic.lockOutline,
                  size: 20,
                  color: C.text2,
                ),
                title: Text(
                  w.locked ? 'Togli la protezione' : 'Proteggi il widget',
                ),
                subtitle: w.locked
                    ? null
                    : Text(
                        'Lui e le note che mostra si aprono con impronta o password',
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                onTap: () => Navigator.pop(context, 'lock'),
              ),
            ListTile(
              leading: Ico(Ic.deleteOutline, size: 20, color: C.danger),
              title: Text('Elimina', style: TextStyle(color: C.danger)),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!mounted) return;
    if (choice == 'lock') {
      if (w != null) await NoteLock.toggle(context, w);
      return;
    }
    if (choice != 'delete') return;
    context.store.deleteObj(widget.id!);
    _close();
  }

  void _close() {
    final close = widget.onClose;
    if (close != null) {
      close();
    } else {
      Navigator.of(context).pop();
    }
  }

  /// Órdenes sencillas para cambiar el widget hablando o escribiendo.
  void _applyCommand(String text) {
    final t = text.toLowerCase();
    setState(() {
      if (t.contains('priorità alta') || t.contains('prioridad alta')) {
        _filters = [
          ..._filters.where((f) => f.field != 'priority'),
          const WidgetFilter('priority', 'is', '2'),
        ];
      }
      if (t.contains('oggi') || t.contains('hoy')) {
        _filters = [
          ..._filters.where((f) => f.field != 'due'),
          const WidgetFilter('due', 'before', 'oggi'),
        ];
      }
      if (t.contains('settimana') || t.contains('semana')) {
        _filters = [
          ..._filters.where((f) => f.field != 'due'),
          const WidgetFilter('due', 'before', 'settimana'),
        ];
      }
      if (t.contains('anche fatti') || t.contains('tutti')) {
        _filters = _filters.where((f) => f.field != 'done').toList();
      }
      if (t.contains('conteggio') || t.contains('contatore')) _view = 'count';
      if (t.contains('lista')) _view = 'list';
      if (t.contains('scadenza')) _sort = 'due';
    });
    _command.clear();
  }

  String _filterField(String f) => switch (f) {
    'due' => 'Scadenza',
    'done' => 'Stato',
    'priority' => 'Priorità',
    'tag' => 'Tag',
    'space' => 'Spazio',
    _ => f,
  };

  String _filterOp(WidgetFilter f) => switch ((f.field, f.op)) {
    ('due', 'before') => 'è prima di',
    (_, 'isNot') => 'non è',
    (_, 'contains') => 'contiene',
    _ => 'è',
  };

  String _filterValue(WidgetFilter f) => switch (f.field) {
    'done' => f.value == 'true' ? 'Fatto' : 'Da fare',
    'priority' => priorityLabels[(int.tryParse(f.value) ?? 1).clamp(0, 2)],
    'space' => context.store.spaceName(f.value),
    _ => f.value,
  };

  Future<void> _editFilter(int? index) async {
    final store = context.store;
    final current = index == null ? null : _filters[index];
    final options = <(String, WidgetFilter)>[
      ('Scadenza prima di oggi', const WidgetFilter('due', 'before', 'oggi')),
      (
        'Scadenza prima di domani',
        const WidgetFilter('due', 'before', 'domani'),
      ),
      (
        'Scadenza entro una settimana',
        const WidgetFilter('due', 'before', 'settimana'),
      ),
      ('Stato non è Fatto', const WidgetFilter('done', 'isNot', 'true')),
      ('Stato è Fatto', const WidgetFilter('done', 'is', 'true')),
      ('Priorità alta', const WidgetFilter('priority', 'is', '2')),
      ('Priorità media', const WidgetFilter('priority', 'is', '1')),
      for (final s in store.spaces)
        ('Spazio ${s['name']}', WidgetFilter('space', 'is', s.id)),
      ('Tag contiene…', const WidgetFilter('tag', 'contains', '')),
    ];
    final picked = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            for (final (label, f) in options)
              ListTile(
                title: Text(label),
                onTap: () => Navigator.pop(context, f),
              ),
            if (current != null)
              ListTile(
                title: Text(
                  'Rimuovi filtro',
                  style: TextStyle(color: C.danger),
                ),
                onTap: () => Navigator.pop(context, 'remove'),
              ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    var next = [..._filters];
    if (picked == 'remove') {
      next.removeAt(index!);
    } else {
      var f = picked as WidgetFilter;
      if (f.field == 'tag') {
        final ctrl = TextEditingController();
        final tag = await showDialog<String>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Tag', style: TextStyle(fontSize: 17)),
            content: TextField(
              controller: ctrl,
              autofocus: true,
              onSubmitted: (v) => Navigator.pop(context, v.trim()),
            ),
          ),
        );
        if (tag == null || tag.isEmpty) return;
        f = WidgetFilter('tag', 'contains', tag);
      }
      if (index == null) {
        next = [
          ...next.where((x) => x.field != f.field || f.field == 'tag'),
          f,
        ];
      } else {
        next[index] = f;
      }
    }
    setState(() => _filters = next);
  }

  Future<void> _pick<T>(Map<T, String> options, ValueChanged<T> onPick) async {
    final v = await showModalBottomSheet<T>(
      context: context,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 12),
          children: [
            for (final e in options.entries)
              ListTile(
                title: Text(e.value),
                onTap: () => Navigator.pop(context, e.key),
              ),
          ],
        ),
      ),
    );
    if (v != null) setState(() => onPick(v));
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final preview = Obj(
      Rec(_previewId)..merge(
        Rec(_previewId, {
          for (final e in {
            'type': 'obj',
            'kind': Kind.widget,
            ..._data,
          }.entries)
            e.key: Field(e.value, '0'),
        }),
      ),
    );
    const section = TextStyle(fontSize: 15);

    return Scaffold(
      // Misma maqueta que la vista de una nota (ObjectScreen): ancho, márgenes,
      // cabecera, título y barra de abajo.
      body: SafeArea(
        child: Constrained(
          child: ListenableBuilder(
            listenable: store,
            builder: (context, _) => Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
                  child: Row(
                    children: [
                      RoundButton(
                        icon: Ic.chevronLeft,
                        tooltip: widget.onClose == null ? 'Indietro' : 'Chiudi',
                        onTap: _close,
                      ),
                      Expanded(
                        child: Text(
                          widget.id == null
                              ? 'Nuovo widget'
                              : '${Kind.label(Kind.widget)} · ${store.spaceName(store.obj(widget.id!)?.space ?? defaultSpaceId)}',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 13, color: C.muted),
                        ),
                      ),
                      if (widget.id != null) ...[
                        RoundButton(
                          icon: Ic.moreHoriz,
                          tooltip: 'Altro',
                          onTap: _menu,
                        ),
                        const SizedBox(width: 8),
                      ],
                      SizedBox(
                        height: 44,
                        child: Material(
                          color: C.text,
                          shape: const StadiumBorder(),
                          child: InkWell(
                            customBorder: const StadiumBorder(),
                            onTap: _save,
                            child: Padding(
                              padding: EdgeInsets.symmetric(horizontal: 16),
                              child: Center(
                                child: Text(
                                  'Salva',
                                  style: TextStyle(
                                    color: C.bg,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
                    children: [
                      TextField(
                        controller: _title,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: (_) => setState(() {}),
                        style: const TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.6,
                        ),
                        decoration: const InputDecoration(
                          hintText: 'Nome del widget',
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Un widget è una descrizione salvata come dato. Cambi le regole e la vista '
                        'si aggiorna, senza ricompilare.',
                        style: TextStyle(
                          fontSize: 13,
                          color: C.muted,
                          height: 1.45,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Panel(
                        radius: 14,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Eyebrow('Fonte'),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Oggetti di tipo',
                                    style: section,
                                  ),
                                ),
                                Pill(
                                  Kind.label(_source),
                                  height: 26,
                                  fontSize: 14,
                                  onTap: () => _pick({
                                    for (final k in _sources) k: Kind.label(k),
                                  }, (v) => _source = v),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Panel(
                        radius: 14,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Eyebrow('Filtri'),
                            const SizedBox(height: 10),
                            for (var i = 0; i < _filters.length; i++)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: GestureDetector(
                                  onTap: () => _editFilter(i),
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Pill(
                                        _filterField(_filters[i].field),
                                        height: 26,
                                        fontSize: 14,
                                      ),
                                      Text(
                                        _filterOp(_filters[i]),
                                        style: TextStyle(
                                          fontSize: 14,
                                          color: C.muted,
                                        ),
                                      ),
                                      Pill(
                                        _filterValue(_filters[i]),
                                        height: 26,
                                        fontSize: 14,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            GestureDetector(
                              onTap: () => _editFilter(null),
                              child: Text(
                                '+ Aggiungi filtro',
                                style: TextStyle(fontSize: 13, color: C.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      Panel(
                        radius: 14,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Eyebrow('Ordine e vista'),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text('Ordina per', style: section),
                                ),
                                Pill(
                                  _sorts[_sort] ?? _sort,
                                  height: 26,
                                  fontSize: 14,
                                  onTap: () => _pick(_sorts, (v) => _sort = v),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Row(
                              children: [
                                const Expanded(
                                  child: Text('Mostra come', style: section),
                                ),
                                Pill(
                                  _views[_view] ?? _view,
                                  height: 26,
                                  fontSize: 14,
                                  onTap: () => _pick(_views, (v) => _view = v),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      const Eyebrow('Anteprima'),
                      const SizedBox(height: 8),
                      _PreviewCard(store: store, widgetObj: preview),
                    ],
                  ),
                ),
                // Como el campo de abajo de una nota: borde arriba, 76 de alto.
                Container(
                  height: 76,
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  decoration: BoxDecoration(
                    color: C.bg,
                    border: Border(top: BorderSide(color: C.divider)),
                  ),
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
                            controller: _command,
                            style: const TextStyle(fontSize: 15),
                            decoration: const InputDecoration(
                              hintText: '«Mostra solo priorità alta»',
                            ),
                            onSubmitted: _applyCommand,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      MicButton(label: 'Modifica con la voce', onTap: _dictate),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// La vista previa reutiliza la tarjeta real, sobre un registro que no se guarda.
class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.store, required this.widgetObj});
  final Store store;
  final Obj widgetObj;

  @override
  Widget build(BuildContext context) =>
      WidgetCard(store: store, widgetObj: widgetObj, compact: false);
}
