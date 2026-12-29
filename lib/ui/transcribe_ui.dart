import 'dart:async';

import 'package:flutter/material.dart';

import '../data/notes.dart';
import '../data/store.dart';
import '../voice/transcriber.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'theme.dart';

void _snack(BuildContext context, String text) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

/// Si no está el modelo, pregunta si bajarlo y lo baja. `true` si queda listo.
Future<bool> ensureWhisper(BuildContext context) async {
  final t = context.app.transcriber;
  await t.init();
  if (!t.supported || !context.mounted) return false;
  if (t.ready) return true;
  if (t.status != WhisperStatus.downloading) {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: C.surface2,
        title: const Text('Trascrizione', style: TextStyle(fontSize: 17)),
        content: Text(
          'Per trascrivere gli audio Pirecord usa Whisper, un modello che '
          'funziona solo su questo dispositivo: niente cloud.\n\n'
          'Va scaricato una volta (${t.model.name}, ${t.model.megabytes} MB): '
          'meglio con il Wi-Fi. Puoi cambiarlo in Impostazioni.',
          style: TextStyle(fontSize: 14, color: C.text3, height: 1.45),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text('Non ora', style: TextStyle(color: C.muted)),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text('Scarica', style: TextStyle(color: C.accent)),
          ),
        ],
      ),
    );
    if (yes != true || !context.mounted) return false;
    _snack(context, 'Download di ${t.model.name} avviato…');
  }
  final ok = await t.download();
  if (!ok && context.mounted) {
    _snack(context, t.error ?? 'Il modello non è disponibile.');
  }
  return ok;
}

/// Transcribe [block] (pide bajar el modelo si hace falta) y avisa al acabar.
Future<void> transcribeAudio(
  BuildContext context,
  Store store,
  Block block,
) async {
  if (!await ensureWhisper(context) || !context.mounted) return;
  final text = await context.app.transcriber.transcribeBlock(store, block);
  if (!context.mounted) return;
  _snack(
    context,
    text == null
        ? 'Trascrizione non riuscita'
        : text.isEmpty
        ? 'Non ho sentito parole in questo audio'
        : 'Trascritto: il testo è sotto l\'audio',
  );
}

/// Tras grabar un audio nuevo: si el modelo ya está, se transcribe solo (sin
/// preguntar ni bajar nada).
void autoTranscribe(BuildContext context, Store store, String blockId) {
  final t = context.app.transcriber;
  final b = store.blockOf(blockId);
  if (!t.ready || b == null) return;
  unawaited(t.transcribeBlock(store, b));
}

/// Debajo de un audio en la nota: «Trascrivi», el progreso mientras se
/// transcribe, o «Trascritto» (y se puede rehacer).
class TranscribeBar extends StatelessWidget {
  const TranscribeBar({super.key, required this.block});
  final Block block;

  @override
  Widget build(BuildContext context) {
    final t = context.app.transcriber;
    if (!t.supported || block.audio == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) {
        final store = context.store;
        final pct = t.working[block.id];
        final done = block.rec['transcribed'] == true;
        Widget child;
        if (pct != null) {
          child = Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.6,
                  value: pct > 0 ? pct / 100 : null,
                  color: C.accent,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                pct > 0 ? 'Trascrivo… $pct%' : 'Trascrivo…',
                style: TextStyle(fontSize: 12.5, color: C.muted),
              ),
            ],
          );
        } else if (t.status == WhisperStatus.downloading) {
          child = Text(
            'Scarico ${t.model.name}… '
            '${((t.fraction ?? 0) * 100).round()}%',
            style: TextStyle(fontSize: 12.5, color: C.muted),
          );
        } else {
          child = Pill(
            done ? 'Trascrivi di nuovo' : 'Trascrivi',
            icon: Ic.transcribe,
            height: 28,
            fontSize: 12.5,
            onTap: () => transcribeAudio(context, store, block),
          );
        }
        return Padding(
          padding: const EdgeInsets.only(top: 8, left: 4),
          child: Align(alignment: Alignment.centerLeft, child: child),
        );
      },
    );
  }
}

/// Impostazioni › Trascrizione: modelo, lengua y descarga.
class WhisperSection extends StatelessWidget {
  const WhisperSection({super.key});

  @override
  Widget build(BuildContext context) {
    final t = context.app.transcriber;
    return ListenableBuilder(
      listenable: t,
      builder: (context, _) {
        final line = switch (t.status) {
          WhisperStatus.missing =>
            'Trascrive gli audio in testo su questo dispositivo, senza rete. '
                'Il modello si scarica una volta.',
          WhisperStatus.downloading =>
            'Download in corso: ${(t.received / 1e6).round()} di '
                '${t.model.megabytes} MB.',
          WhisperStatus.ready =>
            'Pronta: ${t.model.name}. I nuovi audio del diario e le nuove '
                'registrazioni si trascrivono da soli; per gli altri, «Trascrivi».',
          WhisperStatus.error => t.error ?? 'Errore',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              line,
              style: TextStyle(
                fontSize: 13,
                height: 1.45,
                color: t.status == WhisperStatus.error ? C.danger : C.muted,
              ),
            ),
            if (t.status == WhisperStatus.downloading) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: t.fraction,
                  minHeight: 4,
                  backgroundColor: C.border,
                  color: C.accent,
                ),
              ),
            ],
            const SizedBox(height: 12),
            for (final m in whisperModels)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _WhisperModelTile(option: m),
              ),
            const SizedBox(height: 4),
            Text('Lingua', style: TextStyle(fontSize: 13, color: C.muted)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (id, label) in whisperLanguages)
                  Pill(
                    label,
                    selected: t.lang == id,
                    onTap: () => unawaited(t.setLang(id)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            switch (t.status) {
              WhisperStatus.missing || WhisperStatus.error => WideButton(
                'Scarica ${t.model.name} (${t.model.megabytes} MB)',
                onTap: () => unawaited(t.download()),
              ),
              _ => const SizedBox.shrink(),
            },
          ],
        );
      },
    );
  }
}

class _WhisperModelTile extends StatelessWidget {
  const _WhisperModelTile({required this.option});
  final WhisperOption option;

  @override
  Widget build(BuildContext context) {
    final t = context.app.transcriber;
    final selected = t.model.id == option.id;
    return FutureBuilder<bool>(
      // Se rehace con cada cambio del servicio (descarga terminada, borrado).
      key: ValueKey('${option.id}-${t.status}'),
      future: t.isDownloaded(option),
      builder: (context, snap) {
        final onDisk = snap.data ?? false;
        return Panel(
          radius: 14,
          borderColor: selected ? C.accent : C.border,
          onTap: t.status == WhisperStatus.downloading
              ? null
              : () => unawaited(t.select(option)),
          child: Row(
            children: [
              Ico(
                selected ? Ic.radioButtonChecked : Ic.radioButtonOff,
                size: 18,
                color: selected ? C.accent : C.faint,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(option.name, style: const TextStyle(fontSize: 15)),
                    const SizedBox(height: 2),
                    Text(
                      '${option.megabytes} MB · ${option.note}'
                      '${onDisk ? ' · scaricato' : ''}',
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
                  ],
                ),
              ),
              if (onDisk && t.status != WhisperStatus.downloading)
                IconButton(
                  tooltip: 'Elimina il modello',
                  onPressed: () => unawaited(t.deleteModel(option)),
                  icon: Ico(Ic.deleteOutline, size: 18, color: C.faint),
                ),
            ],
          ),
        );
      },
    );
  }
}
