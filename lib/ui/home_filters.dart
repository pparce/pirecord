import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/notes.dart';
import '../data/store.dart';
import 'common.dart';
import 'icons.dart';
import 'obj_actions.dart' show newCategory, showCategoryActions;
import 'scope.dart';
import 'theme.dart';

/// Un filtro de Home: id, nombre e icono.
typedef HomeFilter = (String id, String label, IconGlyph icon);

/// Todos los filtros por tipo que puede tener la barra de Home («Tutto» va
/// siempre primero y no se quita). Además, uno por categoría (`cat:<id>`).
const homeFilters = <HomeFilter>[
  ('note', 'Note', Ic.notes),
  ('task', 'Task', Ic.checkBoxOutlined),
  ('event', 'Eventi', Ic.eventOutlined),
  ('table', 'Tabelle', Ic.tableChartOutlined),
  ('widget', 'Widget', Ic.gridViewOutlined),
  ('kind:${Kind.progetto}', 'Progetti', Ic.project),
  ('kind:${Kind.lista}', 'Liste', Ic.checklist),
  ('kind:${Kind.immagine}', 'Immagini', Ic.photoLibraryOutlined),
  ('kind:${Kind.disegno}', 'Disegni', Ic.drawing),
  ('kind:${Kind.audio}', 'Audio', Ic.voice),
  ('kind:${Kind.pagamento}', 'Pagamenti', Ic.paymentsOutlined),
  ('kind:${Kind.notifica}', 'Notifiche', Ic.bell),
  ('kind:${Kind.abitudine}', 'Abitudini', Ic.habit),
  ('kind:${Kind.obiettivo}', 'Obiettivi', Ic.goal),
  ('pinned', 'Fissate', Ic.pushPinOutlined),
  ('shared', 'Condivise', Ic.share),
];

/// Los que no salen en la barra hasta que se elijan (los de antes, sí).
final homeFiltersHiddenByDefault = {
  for (final (id, _, _) in homeFilters.skip(6)) id,
};

/// Si [o] pasa el filtro [id].
bool matchesHomeFilter(Store store, Obj o, String id) => switch (id) {
  final f when f.startsWith('cat:') =>
    store.liveCategories(o).contains(f.substring(4)),
  final f when f.startsWith('kind:') => o.kind == f.substring(5),
  'note' => const {
    Kind.nota,
    Kind.lista,
    Kind.immagine,
    Kind.disegno,
    Kind.audio,
  }.contains(o.kind),
  'task' =>
    o.kind == Kind.task || (o.kind == Kind.widget && o.source == Kind.task),
  'table' => o.kind == Kind.tabella,
  'event' => o.kind == Kind.evento,
  'widget' => o.kind == Kind.widget,
  'pinned' => o.pinned,
  // Los objetivos viven en su pestaña (y en su filtro, si se elige).
  'all' => o.kind != Kind.obiettivo,
  'shared' => o.rec['share'] != null,
  _ => true,
};

/// Ids de todos los filtros (por tipo y por categoría), en el orden elegido.
List<String> allHomeFilterIds(Store store) => store.filterOrder([
  for (final (id, _, _) in homeFilters) id,
  for (final c in store.categories) 'cat:${c.id}',
]);

Set<String> hiddenHomeFilters(Store store) =>
    store.hiddenFilters(byDefault: homeFiltersHiddenByDefault);

/// Gestionar los filtros de Home: cuáles se ven, en qué orden, y las categorías.
class HomeFiltersScreen extends StatelessWidget {
  const HomeFiltersScreen({super.key, this.onClose});

  /// En la ventana centrada (pantalla ancha): cerrarla.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return Scaffold(
      backgroundColor: C.bg,
      appBar: AppBar(
        backgroundColor: C.bg,
        leading: onClose == null
            ? null
            : IconButton(
                tooltip: 'Chiudi',
                icon: Ico(Ic.close, size: 20, color: C.text2),
                onPressed: onClose,
              ),
        title: const Text('Filtri della Home', style: TextStyle(fontSize: 17)),
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final order = allHomeFilterIds(store);
          final hidden = hiddenHomeFilters(store);
          final byId = {for (final f in homeFilters) f.$1: f};
          final cats = {for (final c in store.categories) 'cat:${c.id}': c};
          return ReorderableListView.builder(
            buildDefaultDragHandles: false,
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 32),
            header: Padding(
              padding: EdgeInsets.fromLTRB(8, 4, 8, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Scegli quali filtri vedi in alto nella Home e in che ordine: '
                    'trascinali dalla maniglia. «Tutto» è sempre il primo.',
                    style: TextStyle(
                      fontSize: 13,
                      color: C.muted,
                      height: 1.45,
                    ),
                  ),
                  SizedBox(height: 12),
                  _Row(
                    icon: Ic.homeOutlined,
                    label: 'Tutto',
                    sub: 'Sempre visibile',
                    trailing: Ico(Ic.lockOutline, size: 18, color: C.faint),
                  ),
                ],
              ),
            ),
            footer: Padding(
              padding: const EdgeInsets.fromLTRB(8, 16, 8, 0),
              child: WideButton(
                'Nuova categoria',
                primary: false,
                onTap: () => newCategory(context),
              ),
            ),
            proxyDecorator: (child, _, _) =>
                Material(color: C.surface2, child: child),
            onReorderStart: (_) => HapticFeedback.selectionClick(),
            onReorderItem: (from, to) {
              if (to == from) return;
              final next = [...order];
              next.insert(to, next.removeAt(from));
              store.setFilterOrder(next);
            },
            itemCount: order.length,
            itemBuilder: (context, i) {
              final id = order[i];
              final cat = cats[id];
              final f = byId[id];
              final on = !hidden.contains(id);
              void toggle(bool v) => store.setHiddenFilters(
                v ? (hidden..remove(id)) : (hidden..add(id)),
              );
              return KeyedSubtree(
                key: ValueKey(id),
                child: _Row(
                  icon: cat != null ? Ic.labelOutline : f!.$3,
                  label: cat != null ? (cat['name'] as String? ?? '') : f!.$2,
                  sub: cat != null ? 'Categoria' : null,
                  dim: !on,
                  handle: ReorderableDragStartListener(
                    index: i,
                    child: Padding(
                      padding: EdgeInsets.all(8),
                      child: Ico(Ic.dragHandle, size: 20, color: C.faint),
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (cat != null)
                        IconButton(
                          tooltip: 'Modifica categoria',
                          icon: Ico(Ic.moreVert, size: 20, color: C.muted),
                          onPressed: () => showCategoryActions(context, cat.id),
                        ),
                      Switch(value: on, onChanged: toggle),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.label,
    this.sub,
    this.trailing,
    this.handle,
    this.dim = false,
  });
  final IconGlyph icon;
  final String label;
  final String? sub;
  final Widget? trailing;
  final Widget? handle;
  final bool dim;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        handle ?? const SizedBox(width: 36),
        const SizedBox(width: 4),
        Ico(icon, size: 20, color: dim ? C.faint : C.text2),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 15, color: dim ? C.muted : C.text),
              ),
              if (sub != null)
                Text(sub!, style: TextStyle(fontSize: 12, color: C.faint)),
            ],
          ),
        ),
        ?trailing,
      ],
    ),
  );
}
