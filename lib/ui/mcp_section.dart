import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/exchange.dart';
import 'common.dart';
import 'scope.dart';
import 'theme.dart';

final _small = TextStyle(fontSize: 13, color: C.muted, height: 1.45);

void _snack(BuildContext context, String text) =>
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

/// Impostazioni › Dati: exportar e importar en formato .pnote.
class DataSection extends StatelessWidget {
  const DataSection({super.key});

  Future<void> _export(BuildContext context) async {
    final store = context.store;
    final data = exportPnote(store);
    final bytes = Uint8List.fromList(
      utf8.encode(const JsonEncoder.withIndent(' ').convert(data)),
    );
    final day = DateTime.now().toIso8601String().split('T').first;
    try {
      final where = await FilePicker.saveFile(
        dialogTitle: 'Esporta le note',
        fileName: 'pnote-$day.pnote',
        bytes: bytes,
        mimeType: 'application/json',
      );
      if (where != null && context.mounted) {
        _snack(
          context,
          'Esportate ${(data['notes'] as List).length} note in '
          '${where.pathSegments.isEmpty ? 'pnote-$day.pnote' : where.pathSegments.last}.',
        );
      }
    } catch (e) {
      if (context.mounted) _snack(context, 'Esportazione non riuscita: $e');
    }
  }

  Future<void> _import(BuildContext context) async {
    final store = context.store;
    final Map<String, Object?> data;
    try {
      final file = await FilePicker.pickFile(
        dialogTitle: 'Importa un file .pnote',
      );
      if (file == null) return;
      final raw = jsonDecode(utf8.decode(await file.readAsBytes()));
      if (raw is! Map) throw PnoteFormatException('Non è un file .pnote.');
      data = raw.cast<String, Object?>();
      checkPnote(data);
    } catch (e) {
      if (context.mounted) {
        _snack(
          context,
          e is PnoteFormatException ? e.message : 'File non leggibile: $e',
        );
      }
      return;
    }
    if (!context.mounted) return;
    final n = (data['notes'] as List).length;
    final s = ((data['spaces'] as List?) ?? const []).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: C.surface,
        title: const Text('Importare?'),
        content: Text(
          '$n note${s > 0 ? ' in $s spazi' : ''}. Entrano come copie: non '
          'sostituiscono niente. Gli spazi e le categorie con lo stesso nome si '
          'riutilizzano.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Annulla', style: TextStyle(color: C.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Importa', style: TextStyle(color: C.text)),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final r = importPnote(store, data);
    _snack(context, 'Importate ${r.notes} note.');
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        'Tutte le note in un file .pnote (JSON leggibile): per una copia di '
        'sicurezza, per portarle altrove o per trasformarle con un altro '
        'programma e reimportarle.',
        style: _small,
      ),
      const SizedBox(height: 12),
      WideButton('Esporta tutto', onTap: () => _export(context)),
      const SizedBox(height: 10),
      WideButton(
        'Importa da file',
        primary: false,
        onTap: () => _import(context),
      ),
    ],
  );
}

/// Impostazioni › Claude (MCP): el servidor local para Claude, en escritorio.
class McpSection extends StatelessWidget {
  const McpSection({super.key});

  @override
  Widget build(BuildContext context) {
    final mcp = context.app.mcp;
    return ListenableBuilder(
      listenable: mcp,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Panel(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Collega Claude', style: TextStyle(fontSize: 15)),
                      SizedBox(height: 2),
                      Text(
                        'Claude legge e scrive le note da questo computer',
                        style: TextStyle(fontSize: 12, color: C.muted),
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: mcp.enabled,
                  activeThumbColor: C.bg,
                  activeTrackColor: C.text,
                  onChanged: (v) => mcp.setEnabled(v),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            mcp.error ??
                (mcp.running
                    ? 'Attivo su ${mcp.url}, solo da questo computer e con il '
                          'token. Quello che Claude crea arriva anche al telefono.'
                    : 'Un server MCP locale: Claude (Code o Desktop) può dare '
                          'struttura a un progetto, copiare spazi, cercare, '
                          'esportare e importare. Si spegne quando l\'app è bloccata.'),
            style: mcp.error != null
                ? TextStyle(fontSize: 13, color: C.danger, height: 1.45)
                : _small,
          ),
          if (mcp.enabled) ...[
            const SizedBox(height: 12),
            WideButton(
              'Copia il comando per Claude Code',
              onTap: () {
                Clipboard.setData(ClipboardData(text: mcp.claudeCodeCommand));
                _snack(context, 'Copiato: incollalo nel terminale.');
              },
            ),
            const SizedBox(height: 10),
            WideButton(
              'Copia la configurazione per Claude Desktop',
              primary: false,
              onTap: () {
                Clipboard.setData(ClipboardData(text: mcp.claudeDesktopConfig));
                _snack(
                  context,
                  'Copiata: va in claude_desktop_config.json (serve Node.js).',
                );
              },
            ),
            const SizedBox(height: 10),
            WideButton(
              'Nuovo token',
              primary: false,
              onTap: () async {
                await mcp.regenerateToken();
                if (context.mounted) {
                  _snack(
                    context,
                    'Token cambiato: ricopia il comando nei client già collegati.',
                  );
                }
              },
            ),
          ],
        ],
      ),
    );
  }
}
