import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../data/ghosts.dart';
import 'common.dart';
import 'icons.dart';
import 'image_clipboard.dart';
import 'object_screen.dart' show pickImagesBase64;
import 'scope.dart';
import 'shell.dart' show DetailPane;
import 'theme.dart';

void _snack(ScaffoldMessengerState m, String text) => m
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
  );

/// Escribir o elegir lo que se manda: en escritorio, un modal centrado; en el
/// móvil, una hoja.
Future<void> composeGhost(BuildContext context) {
  if (!DetailPane.instance.wide) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => const _Compose(),
    );
  }
  return showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: C.bg,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(24),
        side: BorderSide(color: C.borderStrong),
      ),
      child: const SizedBox(width: 520, child: _Compose()),
    ),
  );
}

class _Compose extends StatefulWidget {
  const _Compose();

  @override
  State<_Compose> createState() => _ComposeState();
}

class _ComposeState extends State<_Compose> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _sent() {
    final m = ScaffoldMessenger.of(context);
    Navigator.pop(context);
    _snack(m, 'Inviata: sparirà quando la copi su un altro dispositivo');
  }

  void _sendText() {
    if (_text.text.trim().isEmpty) return;
    context.store.sendGhostText(_text.text, device: context.sync.identity.name);
    _sent();
  }

  Future<void> _paste() async {
    final t = (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';
    if (t.isNotEmpty && mounted) setState(() => _text.text = t);
  }

  Future<void> _images({bool camera = false}) async {
    final store = context.store;
    final device = context.sync.identity.name;
    final m = ScaffoldMessenger.of(context);
    try {
      final images = await pickImagesBase64(camera: camera);
      for (final (i, data) in images.indexed) {
        store.sendGhostFile(
          base64Decode(data),
          name: 'immagine-${i + 1}.${_extension(base64Decode(data))}',
          device: device,
          image: true,
        );
      }
      if (images.isNotEmpty && mounted) _sent();
    } on ArgumentError {
      _snack(m, 'Troppo grande: al massimo 5 MB');
    } catch (e) {
      _snack(m, 'Immagine non inviata: $e');
    }
  }

  Future<void> _file() async {
    final store = context.store;
    final device = context.sync.identity.name;
    final m = ScaffoldMessenger.of(context);
    try {
      final f = await FilePicker.pickFile(dialogTitle: 'Scegli un file');
      if (f == null) return;
      store.sendGhostFile(await f.readAsBytes(), name: f.name, device: device);
      if (mounted) _sent();
    } on ArgumentError {
      _snack(m, 'Troppo grande: al massimo 5 MB');
    } catch (e) {
      _snack(m, 'File non inviato: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final linked = context.sync.peers.isNotEmpty;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        20,
        20,
        20,
        20 + MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Nota fantasma',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 6),
            Text(
              linked
                  ? 'Arriva sugli altri tuoi dispositivi e sparisce appena la '
                        'copi su uno di loro.'
                  : 'Collega prima un altro dispositivo in Impostazioni: la '
                        'nota lo aspetta qui.',
              style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _text,
              autofocus: true,
              minLines: 3,
              maxLines: 8,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Testo, link, codice…',
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                Pill('Incolla', icon: Ic.paste, onTap: _paste),
                Pill('Immagini', icon: Ic.photoLibraryOutlined, onTap: _images),
                if (ImagePicker().supportsImageSource(ImageSource.camera))
                  Pill(
                    'Foto',
                    icon: Ic.photoCameraOutlined,
                    onTap: () => _images(camera: true),
                  ),
                Pill('File', icon: Ic.attach, onTap: _file),
              ],
            ),
            const SizedBox(height: 20),
            WideButton(
              'Invia',
              onTap: _text.text.trim().isEmpty ? null : _sendText,
            ),
          ],
        ),
      ),
    );
  }
}

String _extension(Uint8List b) =>
    b.length > 3 && b[0] == 0x89 && b[1] == 0x50 ? 'png' : 'jpg';

/// Copia (o guarda) una fantasma que llegó de otro dispositivo. Solo desaparece si
/// ha salido bien. Devuelve si se ha quitado.
Future<bool> takeGhost(
  BuildContext context,
  Ghost g, {
  bool save = false,
}) async {
  final store = context.store;
  final m = ScaffoldMessenger.of(context);
  // Copiada en otro sitio mientras se veía aquí: ya no tiene contenido.
  if (store.ghost(g.id) == null) {
    _snack(m, 'Questa nota è già stata copiata');
    return true;
  }
  try {
    if (g.isText) {
      await Clipboard.setData(ClipboardData(text: g.text));
    } else if (!save && g.isImage && canCopyImage) {
      if (!await copyImage(g.bytes)) {
        _snack(m, 'Immagine non copiata: usa «Salva»');
        return false;
      }
    } else {
      final where = await FilePicker.saveFile(
        dialogTitle: 'Salva',
        fileName: g.name.isEmpty ? 'file' : g.name,
        bytes: g.bytes,
        mimeType: g.isImage
            ? (g.name.endsWith('.png') ? 'image/png' : 'image/jpeg')
            : 'application/octet-stream',
      );
      if (where == null) return false;
      save = true;
    }
  } catch (e) {
    _snack(m, 'Non riuscito: $e');
    return false;
  }
  // La que se copia donde se escribió sigue esperando a los demás.
  final mine = g.from == store.nodeId;
  if (!mine) store.removeGhost(g.id);
  final done = save ? 'Salvata' : 'Copiata';
  _snack(m, mine ? done : '$done: la nota fantasma è sparita');
  return !mine;
}

/// Al tocar la notificación: la fantasma, con su botón.
Future<void> showGhost(BuildContext context, String id) async {
  final g = context.store.ghost(id);
  if (g == null) {
    _snack(ScaffoldMessenger.of(context), 'Questa nota è già stata copiata');
    return;
  }
  var open = true;
  void close(BuildContext dialog) {
    if (!open) return;
    open = false;
    Navigator.of(dialog).pop();
  }

  await showDialog<void>(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: ListenableBuilder(
          listenable: context.store,
          builder: (dialog, _) {
            // Copiada en otro dispositivo con la ventana abierta.
            if (dialog.store.ghost(id) == null) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (dialog.mounted) close(dialog);
              });
              return const SizedBox.shrink();
            }
            return GhostCard(ghost: g, onGone: () => close(dialog));
          },
        ),
      ),
    ),
  );
  open = false;
}

/// Arriba en Home: las que están esperando. Sin ninguna, no ocupa nada.
class GhostStrip extends StatelessWidget {
  const GhostStrip({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final g in store.ghosts)
            Padding(
              key: ValueKey('ghost-${g.id}'),
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
              child: GhostCard(ghost: g),
            ),
        ],
      ),
    );
  }
}

class GhostCard extends StatelessWidget {
  const GhostCard({super.key, required this.ghost, this.onGone});
  final Ghost ghost;

  /// Ya no está: copiada o descartada desde aquí.
  final VoidCallback? onGone;

  Future<void> _take(BuildContext context, {bool save = false}) async {
    if (await takeGhost(context, ghost, save: save)) onGone?.call();
  }

  @override
  Widget build(BuildContext context) {
    final store = context.store;
    final g = ghost;
    final mine = g.from == store.nodeId;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 12),
      decoration: BoxDecoration(
        color: C.surface2,
        border: Border.all(color: C.borderAccent),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Ico(Ic.ghost, size: 16, color: C.muted),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  mine ? 'In attesa che la copi altrove' : 'Da «${g.device}»',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: C.muted),
                ),
              ),
              IconButton(
                tooltip: 'Elimina',
                visualDensity: VisualDensity.compact,
                icon: Ico(Ic.close, size: 16, color: C.muted),
                onPressed: () {
                  store.removeGhost(g.id);
                  onGone?.call();
                },
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: switch (g.what) {
              'image' => Align(
                alignment: Alignment.centerLeft,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 160),
                    child: _GhostImage(ghost: g),
                  ),
                ),
              ),
              'file' => Text(g.name, style: const TextStyle(fontSize: 15)),
              _ => Text(
                g.text,
                maxLines: 4,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, height: 1.4),
              ),
            },
          ),
          if (!mine) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                if (g.isText || (g.isImage && canCopyImage))
                  Pill(
                    'Copia',
                    icon: Ic.copy,
                    selected: true,
                    onTap: () => _take(context),
                  ),
                if (!g.isText)
                  Pill(
                    'Salva',
                    icon: Ic.downloadFile,
                    selected: !(g.isImage && canCopyImage),
                    onTap: () => _take(context, save: true),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Decodifica la imagen una sola vez, no en cada cambio del almacén.
class _GhostImage extends StatefulWidget {
  const _GhostImage({required this.ghost});
  final Ghost ghost;

  @override
  State<_GhostImage> createState() => _GhostImageState();
}

class _GhostImageState extends State<_GhostImage> {
  late final _bytes = widget.ghost.bytes;

  @override
  Widget build(BuildContext context) => Image.memory(
    _bytes,
    fit: BoxFit.contain,
    errorBuilder: (_, _, _) =>
        Text(widget.ghost.name, style: const TextStyle(fontSize: 15)),
  );
}
