import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/gemini_model.dart';
import '../data/notes.dart';
import 'common.dart';
import 'scope.dart';
import 'theme.dart';

/// Impostazioni › Intelligenza › Gemini: la clave, el modelo y el gasto del mes.
class GeminiSection extends StatefulWidget {
  const GeminiSection({super.key});

  @override
  State<GeminiSection> createState() => _GeminiSectionState();
}

class _GeminiSectionState extends State<GeminiSection> {
  final _key = TextEditingController();
  bool _testing = false;
  String? _result;
  Future<GeminiUsage>? _usage;

  @override
  void dispose() {
    _key.dispose();
    super.dispose();
  }

  Future<void> _test(GeminiModel g) async {
    setState(() {
      _testing = true;
      _result = null;
    });
    final err = await g.test();
    if (!mounted) return;
    setState(() {
      _testing = false;
      _result = err ?? 'Funziona.';
      _usage = g.usageThisMonth();
    });
  }

  Future<void> _save(GeminiModel g) async {
    final k = _key.text.trim();
    if (k.isEmpty) return;
    g.configure(key: k);
    _key.clear();
    FocusScope.of(context).unfocus();
    await _test(g);
  }

  static String _mask(String k) => k.length <= 8
      ? '••••'
      : '${k.substring(0, 4)}…${k.substring(k.length - 4)}';

  static String _usd(double v) => v < 0.01
      ? '< 0,01 \$'
      : '${v.toStringAsFixed(2).replaceAll('.', ',')} \$';

  @override
  Widget build(BuildContext context) {
    final app = context.app;
    final g = app.gemini;
    final store = context.store;
    _usage ??= g.usageThisMonth();
    return ListenableBuilder(
      listenable: Listenable.merge([g, store]),
      builder: (context, _) {
        final key = store.geminiKey;
        final model = g.model;
        final text = TextStyle(fontSize: 13, color: C.muted, height: 1.45);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Con una chiave di Gemini (Google) i comandi a voce si capiscono in '
              'linea, più veloce del modello locale. A Google arrivano solo la frase '
              'che detti e i titoli delle liste, degli spazi e delle categorie: mai '
              'il contenuto delle note, né i titoli di quelle protette. La chiave '
              'viaggia cifrata anche sui dispositivi collegati.',
              style: text,
            ),
            const SizedBox(height: 12),
            if (key.isEmpty) ...[
              Container(
                height: 48,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                alignment: Alignment.centerLeft,
                decoration: BoxDecoration(
                  color: C.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: C.border),
                ),
                child: TextField(
                  controller: _key,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: const InputDecoration(
                    hintText: 'Chiave API (AIza…)',
                  ),
                  onSubmitted: (_) => unawaited(_save(g)),
                ),
              ),
              const SizedBox(height: 8),
              WideButton('Salva e prova', onTap: () => unawaited(_save(g))),
              const SizedBox(height: 8),
              Text(
                'La chiave si crea gratis su aistudio.google.com › Get API key. '
                'Nel piano gratuito Google può usare le richieste per migliorare i '
                'suoi modelli; con la fatturazione attiva no.',
                style: TextStyle(fontSize: 12, color: C.faint, height: 1.4),
              ),
            ] else ...[
              Text(
                'Attiva · chiave ${_mask(key)}',
                style: const TextStyle(fontSize: 15),
              ),
              const SizedBox(height: 10),
              for (final m in geminiModels)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Panel(
                    radius: 14,
                    borderColor: m.id == model.id ? C.accent : null,
                    onTap: () {
                      g.configure(model: m.id);
                      setState(() => _result = null);
                    },
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(m.name, style: const TextStyle(fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(
                          '${m.note} · ${m.inPerM.toStringAsFixed(2)} \$ / '
                          '${m.outPerM.toStringAsFixed(2)} \$ per milione di token',
                          style: TextStyle(fontSize: 12, color: C.muted),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              FutureBuilder<GeminiUsage>(
                future: _usage,
                builder: (context, snap) {
                  final u = snap.data;
                  if (u == null) return const SizedBox.shrink();
                  // Unos 1.000 tokens de entrada y 60 de salida por frase.
                  const perCall = (input: 1000, output: 60);
                  final hundred = GeminiUsage(
                    100,
                    100 * perCall.input,
                    100 * perCall.output,
                  ).cost(model);
                  return Text(
                    'Questo mese, su questo dispositivo: ${u.calls} '
                    '${u.calls == 1 ? 'richiesta' : 'richieste'}, '
                    '${u.input + u.output} token, circa ${_usd(u.cost(model))}. '
                    'Come riferimento, 100 comandi costano circa ${_usd(hundred)}.',
                    style: text,
                  );
                },
              ),
              if (_result != null || g.error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _result ?? g.error!,
                  style: TextStyle(
                    fontSize: 13,
                    color: _result == 'Funziona.' ? C.accent : C.danger,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              WideButton(
                _testing ? 'Prova in corso…' : 'Prova la chiave',
                primary: false,
                onTap: _testing ? null : () => unawaited(_test(g)),
              ),
              const SizedBox(height: 8),
              WideButton(
                'Rimuovi la chiave',
                primary: false,
                onTap: () {
                  g.configure(key: '');
                  setState(() => _result = null);
                },
              ),
              const SizedBox(height: 6),
              Text(
                'Si toglie anche dai dispositivi collegati. Senza chiave si torna al '
                'modello locale o alle regole fisse.',
                style: TextStyle(fontSize: 12, color: C.faint, height: 1.4),
              ),
            ],
          ],
        );
      },
    );
  }
}
