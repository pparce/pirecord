import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/notes.dart';
import '../data/store.dart';
import 'icons.dart';
import 'object_screen.dart' show SyncedTextField;
import 'theme.dart';

/// Copia el campo tal como está guardado ahora.
Future<void> copyField(BuildContext context, Store store, String id) async {
  // Lo que se esté escribiendo se guarda al perder el foco.
  FocusManager.instance.primaryFocus?.unfocus();
  await Future<void>.delayed(Duration.zero);
  final b = store.blockOf(id);
  if (b == null || !context.mounted) return;
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  if (b.text.isEmpty) {
    messenger.showSnackBar(const SnackBar(content: Text('Il campo è vuoto.')));
    return;
  }
  await Clipboard.setData(ClipboardData(text: b.text));
  messenger.showSnackBar(
    SnackBar(
      content: Text(
        b.label.trim().isEmpty ? 'Copiato' : '«${b.label.trim()}» copiato',
      ),
      duration: const Duration(seconds: 2),
    ),
  );
}

/// Un campo para copiar: nombre, contenido y el botón que lo copia entero.
class CopyBlockView extends StatelessWidget {
  const CopyBlockView({
    super.key,
    required this.store,
    required this.block,
    this.autofocus = false,
  });
  final Store store;
  final Block block;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(14, 4, 4, 10),
    decoration: BoxDecoration(
      color: C.surface2,
      border: Border.all(color: C.border),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: SyncedTextField(
                key: ValueKey('copy-label-${block.id}'),
                value: block.label,
                hint: 'Nome (IBAN, codice…)',
                style: TextStyle(fontSize: 12, color: C.muted),
                onChanged: (v) => store.updateBlock(block.id, {'label': v}),
              ),
            ),
            IconButton(
              tooltip: 'Copia',
              icon: Ico(Ic.copy, size: 18, color: C.text),
              onPressed: () => copyField(context, store, block.id),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(right: 10),
          child: SyncedTextField(
            key: ValueKey('copy-${block.id}'),
            value: block.text,
            hint: 'Testo da copiare',
            autofocus: autofocus,
            maxLines: null,
            raw: true,
            style: TextStyle(
              fontSize: 14,
              height: 1.45,
              color: C.text,
              fontFamily: 'monospace',
            ),
            onChanged: (v) => store.updateBlock(block.id, {'text': v}),
          ),
        ),
      ],
    ),
  );
}

/// En la tarjeta de Home: el principio del campo y el botón.
class CopyBlockPreview extends StatelessWidget {
  const CopyBlockPreview({super.key, required this.store, required this.block});
  final Store store;
  final Block block;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Text(
          block.label.trim().isEmpty ? block.text : block.label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 13, color: C.text3),
        ),
      ),
      IconButton(
        tooltip: 'Copia',
        visualDensity: VisualDensity.compact,
        icon: Ico(Ic.copy, size: 16, color: C.muted),
        onPressed: () => copyField(context, store, block.id),
      ),
    ],
  );
}
