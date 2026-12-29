import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../data/store.dart';
import 'common.dart';
import 'icons.dart';
import 'note_lock.dart';
import 'object_screen.dart';
import 'scope.dart';
import 'shell.dart';
import 'theme.dart';
import 'widget_screen.dart';

/// Abre la carpeta [id] en una ventana sobre Home, con la misma rejilla: sus
/// notas se abren, se seleccionan y se arrastran igual, sin salir de ella.
Future<void> openFolder(BuildContext context, String id) {
  final nav = GlobalKey<NavigatorState>();
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Chiudi',
    barrierColor: const Color(0x99000000),
    transitionDuration: const Duration(milliseconds: 180),
    transitionBuilder: (context, a, _, child) => FadeTransition(
      opacity: a,
      child: ScaleTransition(
        scale: Tween(
          begin: 0.96,
          end: 1.0,
        ).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
    pageBuilder: (context, _, _) {
      final size = MediaQuery.sizeOf(context);
      final pad = MediaQuery.paddingOf(context);
      final narrow = size.width < 600;
      return Padding(
        padding: EdgeInsets.fromLTRB(
          narrow ? 8 : 24,
          pad.top + (narrow ? 8 : 24),
          narrow ? 8 : 24,
          pad.bottom + (narrow ? 8 : 24),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 960, maxHeight: 1000),
            child: Container(
              key: ValueKey('folder-$id'),
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: C.bg,
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: C.borderStrong),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x80000000),
                    blurRadius: 40,
                    offset: Offset(0, 12),
                  ),
                ],
              ),
              // La ventana tiene su propia navegación: abrir una nota no la
              // cierra; atrás vuelve a la carpeta.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                child: Navigator(
                  key: nav,
                  onGenerateRoute: (_) => MaterialPageRoute(
                    builder: (context) => Scaffold(
                      // Protegida y otra vez bloqueada con la ventana abierta:
                      // tapada hasta desbloquear.
                      body: ValueListenableBuilder<Set<String>>(
                        valueListenable: NoteLock.session,
                        builder: (context, _, _) {
                          final f = context.store.obj(id);
                          if (f != null && NoteLock.hidden(context.store, f)) {
                            return LockedCover(
                              title: f.title.isEmpty ? 'Cartella' : f.title,
                              onUnlock: () => NoteLock.unlock(context, f),
                              onClose: () => Navigator.of(
                                context,
                                rootNavigator: true,
                              ).pop(),
                            );
                          }
                          return HomePage(
                            space: ValueNotifier(null),
                            fabVisible: ValueNotifier(true),
                            folder: id,
                            onOpen: (note) => _open(context, note),
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

Future<void> _open(BuildContext context, String id) async {
  final o = context.store.obj(id);
  if (o == null || !await NoteLock.unlock(context, o)) return;
  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => o.kind == Kind.widget
          ? WidgetEditorScreen(id: id)
          : ObjectScreen(id: id),
    ),
  );
}

/// Cabecera de una carpeta abierta: cerrar, el nombre, nota nueva y su menú.
class FolderHeader extends StatelessWidget {
  const FolderHeader({super.key, required this.id});
  final String id;

  void _close(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).pop();

  Future<void> _new(BuildContext context) async {
    final store = context.store;
    final o = store.createObj(Kind.nota);
    store.setFolder(o.id, id);
    await _open(context, o.id);
  }

  Future<void> _menu(BuildContext context, Obj f) async {
    final store = context.store;
    final n = store.folderItems(id).length;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: Ico(Ic.editOutlined, size: 20, color: C.text2),
              title: const Text('Rinomina'),
              onTap: () => Navigator.pop(sheet, 'rename'),
            ),
            ListTile(
              leading: Ico(
                f.locked ? Ic.lockOpen : Ic.lockOutline,
                size: 20,
                color: C.text2,
              ),
              title: Text(
                f.locked ? 'Togli la protezione' : 'Proteggi la cartella',
              ),
              subtitle: f.locked
                  ? null
                  : Text(
                      'Lei e le sue note si aprono con impronta o password',
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
              onTap: () => Navigator.pop(sheet, 'lock'),
            ),
            if (NoteLock.isOpen(store, f))
              ListTile(
                leading: Ico(Ic.lockOutline, size: 20, color: C.text2),
                title: const Text('Blocca ora'),
                subtitle: Text(
                  'Si chiude e torna nascosta finché non la sblocchi',
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
                onTap: () => Navigator.pop(sheet, 'lockNow'),
              ),
            ListTile(
              leading: Ico(Ic.deleteOutline, size: 20, color: C.danger),
              title: Text(
                'Elimina cartella',
                style: TextStyle(color: C.danger),
              ),
              subtitle: Text(
                n == 0 ? 'È vuota' : 'Le $n note tornano in Home',
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
              onTap: () => Navigator.pop(sheet, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'rename':
        final name = await askText(
          context,
          title: 'Rinomina',
          initial: f.title,
        );
        if (name != null && name.trim().isNotEmpty) {
          store.updateObj(id, {'title': name.trim()});
        }
      case 'lock':
        await NoteLock.toggle(context, f);
      case 'lockNow':
        NoteLock.lockNow(store, [f, ...store.folderItems(id)]);
        _close(context);
      case 'delete':
        // Las notas se quedan (sin carpeta, vuelven a Home).
        for (final o in store.folderItems(id)) {
          store.setFolder(o.id, null);
        }
        store.deleteObj(id);
        _close(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final f = context.store.obj(id);
    if (f == null) return const SizedBox.shrink();
    return Row(
      children: [
        RoundButton(
          icon: Ic.close,
          tooltip: 'Chiudi',
          onTap: () => _close(context),
        ),
        const SizedBox(width: 12),
        if (f.locked) ...[
          Ico(Ic.lockOutline, size: 18, color: C.accent),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: Text(
            f.title.isEmpty ? 'Cartella' : f.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.4,
            ),
          ),
        ),
        RoundButton(
          icon: Ic.add,
          tooltip: 'Nuova nota',
          onTap: () => _new(context),
        ),
        const SizedBox(width: 6),
        RoundButton(
          icon: Ic.moreHoriz,
          tooltip: 'Altro',
          onTap: () => _menu(context, f),
        ),
      ],
    );
  }
}

/// Elegir la carpeta a la que mover notas. Devuelve su id, `''` para sacarlas de
/// la carpeta [current], o `null` si se cierra.
Future<String?> pickFolder(BuildContext context, {String? current}) async {
  final store = context.store;
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Eyebrow('Sposta in cartella'),
            ),
            for (final f in store.folders)
              if (f.id != current)
                ListTile(
                  leading: Ico(
                    f.locked ? Ic.lockOutline : Ic.folderOutlined,
                    size: 20,
                    color: C.text2,
                  ),
                  title: Text(f.title.isEmpty ? 'Cartella' : f.title),
                  subtitle: Text(
                    '${store.folderItems(f.id).length} note',
                    style: TextStyle(fontSize: 12, color: C.muted),
                  ),
                  onTap: () => Navigator.pop(sheet, f.id),
                ),
            if (current != null)
              ListTile(
                leading: Ico(Ic.homeOutlined, size: 20, color: C.text2),
                title: const Text('Fuori dalla cartella'),
                onTap: () => Navigator.pop(sheet, ''),
              ),
            ListTile(
              leading: Ico(Ic.add, size: 20, color: C.text2),
              title: const Text('Nuova cartella…'),
              onTap: () => Navigator.pop(sheet, '+'),
            ),
          ],
        ),
      ),
    ),
  );
  if (picked != '+' || !context.mounted) return picked;
  final name = await askText(
    context,
    title: 'Nuova cartella',
    hint: 'Casa, Documenti, Viaggio…',
  );
  if (name == null || name.trim().isEmpty) return null;
  return store.createObj(Kind.cartella, title: name.trim()).id;
}

/// La tarjeta de una carpeta en la rejilla: el nombre, cuántas notas tiene y
/// los títulos de las primeras.
class FolderCard extends StatelessWidget {
  const FolderCard({
    super.key,
    required this.store,
    required this.obj,
    required this.onOpen,
  });
  final Store store;
  final Obj obj;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final items = store.folderItems(obj.id);
    return Panel(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Ico(Ic.folderOutlined, size: 14, color: C.accent),
              const SizedBox(width: 6),
              Eyebrow(Kind.label(Kind.cartella)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            obj.title.isEmpty ? 'Cartella' : obj.title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            items.isEmpty
                ? 'Vuota'
                : items.length == 1
                ? '1 nota'
                : '${items.length} note',
            style: TextStyle(fontSize: 12, color: C.muted),
          ),
          if (items.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final o in items.take(3))
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Row(
                  children: [
                    Container(
                      width: 4,
                      height: 4,
                      decoration: BoxDecoration(
                        color: C.faint,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        o.title.isEmpty ? Kind.label(o.kind) : o.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: C.text3),
                      ),
                    ),
                  ],
                ),
              ),
            if (items.length > 3)
              Text(
                '+ ${items.length - 3}',
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
          ],
        ],
      ),
    );
  }
}
