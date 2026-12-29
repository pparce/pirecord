import 'package:flutter/material.dart';

import '../app_state.dart';
import '../data/notes.dart';
import 'common.dart';
import 'icons.dart';
import 'note_lock.dart';
import 'scope.dart';
import 'share_ui.dart';
import 'shell.dart' show askText;
import 'theme.dart';

/// Acciones de una nota (pulsación larga en la tarjeta o «⋯» dentro de la nota):
/// fijarla o soltarla, y moverla a una categoría o sacarla de ella.
Future<void> showObjActions(BuildContext context, String objId) async {
  final store = context.store;
  final o = store.obj(objId);
  if (o == null) return;
  final cats = store.liveCategories(o);
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Eyebrow(o.title.isEmpty ? Kind.label(o.kind) : o.title),
            ),
            _tile(
              context,
              o.pinned ? Ic.pushPin : Ic.pushPinOutlined,
              o.pinned ? 'Togli da fissate' : 'Fissa in alto',
              'pin',
            ),
            _tile(
              context,
              Ic.driveFileMoveOutline,
              cats.isEmpty ? 'Aggiungi a una categoria' : 'Categorie…',
              'move',
            ),
            if (cats.isNotEmpty)
              _tile(
                context,
                Ic.labelOffOutlined,
                cats.length == 1
                    ? 'Togli da «${store.categoryName(cats.first)}»'
                    : 'Togli da tutte le categorie',
                'uncat',
              ),
            if (AppState.isHub && o.kind != Kind.widget)
              _tile(
                context,
                Ic.share,
                ShareBadge.labelOf(o) == null
                    ? 'Condividi con…'
                    : 'Condivisione',
                'share',
              ),
          ],
        ),
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  switch (action) {
    case 'pin':
      store.setPinned(o.id, !o.pinned);
    case 'uncat':
      store.setCategories(o.id, const []);
    case 'share':
      await showShareSheet(context, o.id);
    case 'move':
      final picked = await pickCategories(context, current: cats);
      if (picked != null) store.setCategories(o.id, picked);
  }
}

Widget _tile(
  BuildContext context,
  IconGlyph icon,
  String label,
  String value,
) => ListTile(
  leading: Ico(icon, color: C.text2, size: 20),
  title: Text(label, style: const TextStyle(fontSize: 15)),
  onTap: () => Navigator.pop(context, value),
);

/// Elige categoría: su id, `''` para ninguna, o `null` si se cancela. Desde aquí
/// también se puede crear una nueva.
Future<String?> pickCategory(BuildContext context, {String? current}) async {
  final store = context.store;
  final cats = store.categories;
  final picked = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (context) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.7,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Eyebrow('Sposta in'),
            ),
            for (final c in cats)
              ListTile(
                leading: Ico(
                  c.id == current ? Ic.check : Ic.labelOutline,
                  color: c.id == current ? C.accent : C.text2,
                  size: 20,
                ),
                title: Text(
                  c['name'] as String? ?? '',
                  style: const TextStyle(fontSize: 15),
                ),
                onTap: () => Navigator.pop(context, c.id),
              ),
            if (current != null)
              _tile(context, Ic.labelOffOutlined, 'Nessuna categoria', ''),
            _tile(context, Ic.add, 'Nuova categoria…', '+'),
          ],
        ),
      ),
    ),
  );
  if (picked != '+' || !context.mounted) return picked;
  return newCategory(context);
}

/// Elegir varias categorías: las marcadas son las de la nota. Devuelve la lista
/// nueva, o `null` si se cierra sin «Fatto».
Future<List<String>?> pickCategories(
  BuildContext context, {
  List<String> current = const [],
}) {
  final store = context.store;
  final picked = [...current];
  return showModalBottomSheet<List<String>>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => StatefulBuilder(
      builder: (sheet, setState) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 12, 4),
                child: Row(
                  children: [
                    const Expanded(child: Eyebrow('Categorie')),
                    TextButton(
                      onPressed: () => Navigator.pop(sheet, picked),
                      child: const Text('Fatto'),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                  children: [
                    for (final c in store.categories)
                      CheckboxListTile(
                        value: picked.contains(c.id),
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          c['name'] as String? ?? '',
                          style: const TextStyle(fontSize: 15),
                        ),
                        onChanged: (v) => setState(
                          () => v == true
                              ? picked.add(c.id)
                              : picked.remove(c.id),
                        ),
                      ),
                    ListTile(
                      leading: Ico(Ic.add, color: C.text2, size: 20),
                      title: const Text(
                        'Nuova categoria…',
                        style: TextStyle(fontSize: 15),
                      ),
                      onTap: () async {
                        final id = await newCategory(sheet);
                        if (id != null) setState(() => picked.add(id));
                      },
                    ),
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

/// Añadir un tag: los que ya se usan en otras notas para tocar y elegir, o uno
/// nuevo escrito. Devuelve el tag, o `null`.
Future<String?> pickTag(
  BuildContext context, {
  List<String> exclude = const [],
}) {
  final have = {for (final t in exclude) t.toLowerCase()};
  final tags = [
    for (final t in context.store.allTags)
      if (!have.contains(t.toLowerCase())) t,
  ];
  final ctrl = TextEditingController();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheet).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Eyebrow('Aggiungi tag'),
              const SizedBox(height: 12),
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: C.bg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: C.border),
                ),
                child: TextField(
                  key: const ValueKey('new-tag'),
                  controller: ctrl,
                  autofocus: tags.isEmpty,
                  decoration: const InputDecoration(hintText: 'Nuovo tag'),
                  onSubmitted: (v) => Navigator.pop(sheet, v.trim()),
                ),
              ),
              if (tags.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Usati prima',
                  style: TextStyle(fontSize: 13, color: C.muted),
                ),
                const SizedBox(height: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(sheet).height * 0.4,
                  ),
                  child: SingleChildScrollView(
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final t in tags)
                          Pill(
                            t,
                            height: 32,
                            onTap: () => Navigator.pop(sheet, t),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  ).whenComplete(ctrl.dispose);
}

/// Pide el nombre y crea la categoría. Devuelve su id, o `null` si se cancela.
Future<String?> newCategory(BuildContext context) async {
  final store = context.store;
  final name = await askText(
    context,
    title: 'Nuova categoria',
    hint: 'Lavoro, Casa, Idee…',
  );
  if (name == null || name.trim().isEmpty) return null;
  return store.createCategory(name);
}

/// Pulsación larga en el chip de una categoría: renombrar o borrar.
Future<void> showCategoryActions(
  BuildContext context,
  String id, {
  VoidCallback? onDeleted,
}) async {
  final store = context.store;
  final name = store.categoryName(id);
  final count = store.objects.where((o) => o.categories.contains(id)).length;
  final action = await showModalBottomSheet<String>(
    context: context,
    builder: (context) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Eyebrow(name),
            ),
            _tile(context, Ic.editOutlined, 'Rinomina', 'rename'),
            ListTile(
              leading: Ico(
                store.categoryLocked(id) ? Ic.lockOpen : Ic.lockOutline,
                color: C.text2,
                size: 20,
              ),
              title: Text(
                store.categoryLocked(id)
                    ? 'Togli la protezione'
                    : 'Proteggi la categoria',
                style: const TextStyle(fontSize: 15),
              ),
              subtitle: store.categoryLocked(id)
                  ? null
                  : Text(
                      'Tutte le sue note si aprono con impronta o password',
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
              onTap: () => Navigator.pop(context, 'lock'),
            ),
            if (store.categoryLocked(id) &&
                NoteLock.session.value.contains('cat:$id'))
              ListTile(
                leading: Ico(Ic.lockOutline, color: C.text2, size: 20),
                title: const Text('Blocca ora', style: TextStyle(fontSize: 15)),
                subtitle: Text(
                  'Le sue note tornano nascoste finché non la sblocchi',
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
                onTap: () => Navigator.pop(context, 'lockNow'),
              ),
            ListTile(
              leading: Ico(Ic.deleteOutline, color: C.danger, size: 20),
              title: Text(
                'Elimina categoria',
                style: TextStyle(fontSize: 15, color: C.danger),
              ),
              subtitle: Text(
                count == 0
                    ? 'È vuota'
                    : 'Le $count note restano, senza categoria',
                style: TextStyle(fontSize: 12, color: C.muted),
              ),
              onTap: () => Navigator.pop(context, 'delete'),
            ),
          ],
        ),
      ),
    ),
  );
  if (action == null || !context.mounted) return;
  if (action == 'lock') {
    await NoteLock.toggleCategory(context, id);
  } else if (action == 'lockNow') {
    NoteLock.lockCategoryNow(id);
  } else if (action == 'rename') {
    final n = await askText(context, title: 'Rinomina', initial: name);
    if (n != null && n.trim().isNotEmpty) store.renameCategory(id, n);
  } else if (action == 'delete') {
    store.deleteCategory(id);
    onDeleted?.call();
  }
}
