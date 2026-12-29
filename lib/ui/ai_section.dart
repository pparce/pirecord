import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../ai/local_model.dart';
import '../ai/model_catalog.dart';
import '../voice/intent.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'state_view.dart';
import 'theme.dart';

String _mb(int bytes) => '${(bytes / 1e6).round()} MB';

/// Impostazioni › Intelligenza locale: estado del modelo, descarga y prueba.
class AiSection extends StatelessWidget {
  const AiSection({super.key});

  @override
  Widget build(BuildContext context) {
    final ai = context.app.ai;
    return ListenableBuilder(
      listenable: ai,
      builder: (context, _) {
        final (String line, Color color) = switch (ai.status) {
          AiStatus.unasked || AiStatus.off => (
            'Disattivata. I comandi a voce si capiscono con regole fisse; con il modello '
                'locale (${ai.model.label}, si scarica una volta e funziona senza rete) '
                'si capiscono anche le frasi libere.',
            C.muted,
          ),
          AiStatus.downloading => (
            'Download in corso: ${_mb(ai.receivedBytes)}'
                '${ai.totalBytes == null ? '' : ' di ${_mb(ai.totalBytes!)}'}. '
                'Se chiudi l\'app riprende da qui.',
            C.muted,
          ),
          AiStatus.loading => ('Caricamento del modello…', C.muted),
          AiStatus.ready => (
            'Attiva: ${ai.model.label}, su questo dispositivo. Capisce tutto quello '
                'che detti; le regole fisse servono solo senza modello.',
            C.muted,
          ),
          AiStatus.error => ('Errore: ${ai.error}', C.danger),
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (ai.busy) ...[
                  const Mascot(mood: StateMood.working, size: 48),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    line,
                    style: TextStyle(fontSize: 13, color: color, height: 1.45),
                  ),
                ),
              ],
            ),
            if (ai.busy) ...[
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(2),
                child: LinearProgressIndicator(
                  value: ai.status == AiStatus.downloading ? ai.fraction : null,
                  minHeight: 4,
                  backgroundColor: C.border,
                  color: C.accent,
                ),
              ),
            ],
            const SizedBox(height: 12),
            Panel(
              radius: 14,
              onTap: ai.status == AiStatus.downloading
                  ? null
                  : () => Navigator.of(context).push(
                      MaterialPageRoute(builder: (_) => const AiModelsScreen()),
                    ),
              child: Row(
                children: [
                  Ico(Ic.memory, size: 20, color: C.text2),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          ai.model.label,
                          style: const TextStyle(fontSize: 15),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Modello · tocca per cambiarlo',
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                      ],
                    ),
                  ),
                  Ico(Ic.chevronRight, size: 18, color: C.faint),
                ],
              ),
            ),
            const SizedBox(height: 8),
            switch (ai.status) {
              AiStatus.unasked || AiStatus.off => WideButton(
                'Scarica e attiva',
                onTap: () => unawaited(ai.enable()),
              ),
              AiStatus.error => WideButton(
                'Riprova',
                onTap: () => unawaited(ai.start()),
              ),
              AiStatus.ready => WideButton(
                'Prova il modello',
                primary: false,
                onTap: () => Navigator.of(
                  context,
                ).push(MaterialPageRoute(builder: (_) => const AiTestScreen())),
              ),
              _ => const SizedBox.shrink(),
            },
            if (ai.status != AiStatus.unasked && ai.status != AiStatus.off) ...[
              const SizedBox(height: 8),
              WideButton(
                ai.status == AiStatus.downloading
                    ? 'Annulla download'
                    : 'Disattiva',
                primary: false,
                onTap: () => unawaited(ai.disable()),
              ),
              if (!kIsWeb) ...[
                const SizedBox(height: 8),
                WideButton(
                  'Disattiva ed elimina il modello',
                  primary: false,
                  onTap: () => unawaited(ai.disable(deleteFile: true)),
                ),
              ],
            ],
          ],
        );
      },
    );
  }
}

/// Prueba de concepto: la misma frase por las reglas y por el modelo, con el tiempo.
class AiTestScreen extends StatefulWidget {
  const AiTestScreen({super.key});

  @override
  State<AiTestScreen> createState() => _AiTestScreenState();
}

class _AiTestScreenState extends State<AiTestScreen> {
  final _ctrl = TextEditingController();
  bool _running = false;
  VoiceAction? _rule;
  VoiceAction? _ai;
  Duration? _time;
  String? _asked;

  static const _samples = [
    'È finito il pane',
    'Se acabó la leche y no queda café',
    'Martedì alle tre riunione con Paolo',
    'Compra latte, pane e due mele',
    'Devo chiamare il dentista venerdì, è urgente',
    'Dove avevo segnato la password del wifi?',
    'Apúntame que mañana tengo que llamar al fontanero',
    'Crea una lista per le vacanze con costume e crema solare',
    'Idea: un\'app per annaffiare le piante',
  ];

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _run() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _running) return;
    setState(() {
      _running = true;
      _asked = text;
      _rule = matchIntent(text);
      _ai = null;
      _time = null;
    });
    final ai = context.app.ai;
    final a = await ai.interpret(text);
    if (!mounted) return;
    setState(() {
      _running = false;
      _ai = a;
      _time = ai.lastLatency;
    });
  }

  Widget _result(String label, VoiceAction? a, {String? empty, String? note}) {
    return Panel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Eyebrow(label),
              const Spacer(),
              if (note != null) Eyebrow(note, color: C.accent),
            ],
          ),
          const SizedBox(height: 8),
          if (a == null)
            Text(empty ?? '—', style: TextStyle(fontSize: 14, color: C.muted))
          else ...[
            Text(
              a.title,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 4),
            Text(a.detail, style: TextStyle(fontSize: 13, color: C.text3)),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Constrained(
          maxWidth: 560,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
            children: [
              Row(
                children: [
                  RoundButton(
                    icon: Ic.chevronLeft,
                    tooltip: 'Indietro',
                    onTap: () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      'Prova IA locale',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: C.muted),
                    ),
                  ),
                  const SizedBox(width: 44),
                ],
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _ctrl,
                maxLines: null,
                onSubmitted: (_) => _run(),
                style: const TextStyle(fontSize: 18),
                decoration: const InputDecoration(
                  hintText: 'Scrivi un comando come lo diresti…',
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in _samples)
                    Pill(
                      s,
                      height: 32,
                      onTap: () {
                        _ctrl.text = s;
                        _run();
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              WideButton('Interpreta', onTap: _running ? null : _run),
              if (_asked != null) ...[
                const SizedBox(height: 24),
                _result(
                  'Regole',
                  _rule,
                  empty: 'Nessuna regola: senza IA diventa una nota',
                ),
                const SizedBox(height: 12),
                _result(
                  'IA locale',
                  _ai,
                  empty: _running ? 'Ci penso…' : 'Nessuna risposta (errore)',
                  note: _time == null
                      ? null
                      : '${(_time!.inMilliseconds / 1000).toStringAsFixed(1)} s',
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Elegir el modelo: cada uno se descarga solo cuando se elige, y los que ya están
/// en el dispositivo se pueden borrar. Para comparar, «Prova il modello» con cada uno.
class AiModelsScreen extends StatefulWidget {
  const AiModelsScreen({super.key});

  @override
  State<AiModelsScreen> createState() => _AiModelsScreenState();
}

class _AiModelsScreenState extends State<AiModelsScreen> {
  Map<String, bool> _downloaded = {};

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final ai = context.app.ai;
    final found = <String, bool>{};
    for (final m in aiModels) {
      found[m.id] = await ai.isDownloaded(m);
    }
    if (mounted) setState(() => _downloaded = found);
  }

  Future<void> _pick(AiModelOption m) async {
    final ai = context.app.ai;
    if (m.id == ai.model.id) return;
    if (_downloaded[m.id] != true) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          backgroundColor: C.surface2,
          title: Text(m.name, style: const TextStyle(fontSize: 17)),
          content: Text(
            'Va scaricato (${m.size}), meglio con il Wi-Fi. Il modello attuale resta sul '
            'telefono: puoi tornare a usarlo senza riscaricarlo.',
            style: TextStyle(fontSize: 14, color: C.text3, height: 1.45),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text('Annulla', style: TextStyle(color: C.muted)),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text('Scarica', style: TextStyle(color: C.accent)),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    if (ai.status == AiStatus.off || ai.status == AiStatus.unasked) {
      await ai.select(m);
      await ai.enable();
    } else {
      await ai.select(m);
    }
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final ai = context.app.ai;
    return Scaffold(
      body: SafeArea(
        child: Constrained(
          maxWidth: 560,
          child: ListenableBuilder(
            listenable: ai,
            builder: (context, _) => ListView(
              padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
              children: [
                Row(
                  children: [
                    RoundButton(
                      icon: Ic.chevronLeft,
                      tooltip: 'Indietro',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        'Modello IA',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: C.muted),
                      ),
                    ),
                    const SizedBox(width: 44),
                  ],
                ),
                const SizedBox(height: 20),
                Text(
                  'Più piccolo = più veloce, ma capisce peggio. Per confrontarli: scegline uno, '
                  'poi «Prova il modello» con le stesse frasi.',
                  style: TextStyle(fontSize: 13, color: C.muted, height: 1.45),
                ),
                const SizedBox(height: 16),
                for (final m in aiModels) ...[
                  _ModelTile(
                    model: m,
                    selected: m.id == ai.model.id,
                    downloaded: _downloaded[m.id] == true,
                    status: m.id == ai.model.id ? ai.status : null,
                    fraction: ai.fraction,
                    onTap: ai.busy ? null : () => _pick(m),
                    onDelete: m.id != ai.model.id && _downloaded[m.id] == true
                        ? () async {
                            await ai.deleteDownloaded(m);
                            await _refresh();
                          }
                        : null,
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ModelTile extends StatelessWidget {
  const _ModelTile({
    required this.model,
    required this.selected,
    required this.downloaded,
    required this.status,
    required this.fraction,
    required this.onTap,
    required this.onDelete,
  });
  final AiModelOption model;
  final bool selected;
  final bool downloaded;
  final AiStatus? status;
  final double? fraction;
  final VoidCallback? onTap;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final state = switch (status) {
      AiStatus.downloading =>
        'Download ${fraction == null ? '…' : '${(fraction! * 100).round()} %'}',
      AiStatus.loading => 'Caricamento…',
      AiStatus.ready => 'In uso',
      AiStatus.error => 'Errore',
      _ => downloaded ? 'Sul telefono' : null,
    };
    return Panel(
      radius: 14,
      borderColor: selected ? C.accent : C.border,
      onTap: onTap,
      child: Row(
        children: [
          Ico(
            selected ? Ic.radioButtonChecked : Ic.radioButtonOff,
            size: 20,
            color: selected ? C.accent : C.faint,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        model.name,
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      model.size,
                      style: TextStyle(fontSize: 12, color: C.muted),
                    ),
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  model.note,
                  style: TextStyle(fontSize: 12, color: C.text3, height: 1.4),
                ),
                if (state != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    state,
                    style: TextStyle(
                      fontSize: 12,
                      color: status == AiStatus.error ? C.danger : C.accent,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (onDelete != null)
            IconButton(
              tooltip: 'Elimina dal telefono',
              icon: Ico(Ic.deleteOutline, size: 20, color: C.muted),
              onPressed: onDelete,
            ),
        ],
      ),
    );
  }
}
