import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';

import '../ai/gemini_model.dart';
import '../ai/local_model.dart';
import '../app_state.dart';
import '../data/notes.dart';
import '../voice/intent.dart';
import '../voice/voice_service.dart';
import 'common.dart';
import 'icons.dart';
import 'scope.dart';
import 'state_view.dart';
import 'theme.dart';

/// Lo que devuelve la pantalla de voz a quien la abrió.
class VoiceResult {
  const VoiceResult({this.openId, this.search, this.message});
  final String? openId;
  final String? search;
  final String? message;
}

/// Pantalla «Voce»: escucha, transcribe en vivo, enseña lo que ha entendido y solo
/// lo aplica al confirmar. Si no hay micrófono (p. ej. la web servida por el móvil),
/// se puede escribir la orden.
class VoiceScreen extends StatefulWidget {
  const VoiceScreen({super.key, this.space, this.targetObject});

  /// Espacio en el que crear lo nuevo.
  final String? space;

  /// Si se abre desde un objeto: lo dictado se añade a ese objeto.
  final String? targetObject;

  @override
  State<VoiceScreen> createState() => _VoiceScreenState();
}

class _VoiceScreenState extends State<VoiceScreen> {
  final _voice = VoiceService();
  final _edit = TextEditingController();
  bool _editing = false;
  bool _initDone = false;

  static const _suggestions = [
    'Cerca note su Flutter',
    'Nuovo task per domani',
    'Aggiungi una tabella',
  ];

  @override
  void initState() {
    super.initState();
    _voice.addListener(_onVoice);
    _voice.init().then((ok) {
      if (!mounted) return;
      setState(() {
        _initDone = true;
        _editing = !ok;
      });
      if (ok) _voice.start();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _app = context.app;
  }

  void _onVoice() {
    if (!_editing) _edit.text = _voice.text;
    setState(() {});
    _maybeAskAi();
  }

  @override
  void dispose() {
    _aiTimer?.cancel();
    // Que no se quede pensando con la pantalla cerrada.
    _app.ai.cancelPending();
    _app.gemini.cancelPending();
    _voice.removeListener(_onVoice);
    _voice.dispose();
    _edit.dispose();
    super.dispose();
  }

  String get _text => _edit.text.trim();

  // IA (Gemini si hay clave; si no, el modelo local si está cargado): interpreta
  // todas las frases. Las reglas solo dan una primera respuesta al instante y
  // sirven sin IA.
  late AppState _app;
  IntentInterpreter get _ai => _app.interpreter;

  /// Quién entendió la última frase: «Gemini» o «IA locale».
  String _aiLabel = 'IA locale';
  Timer? _aiTimer;
  String? _aiFor; // la frase para la que es _aiAction
  VoiceAction? _aiAction;
  Duration? _aiTime;
  bool _aiThinking = false;

  /// El modelo está listo y aún no ha dicho nada de esta frase.
  bool get _aiPending =>
      _ai.ready &&
      widget.targetObject == null &&
      _text.isNotEmpty &&
      !_voice.listening &&
      _aiFor != _text;

  /// Lo entendido y si viene del modelo.
  ({VoiceAction action, bool ai})? get _action {
    if (_text.isEmpty || _voice.listening) return null;
    if (widget.targetObject != null) {
      final a = parseIntent(_text);
      return (action: a is AddTable ? a : NewNote(_text), ai: false);
    }
    if (_aiFor == _text && _aiAction != null) {
      return (action: _aiAction!, ai: true);
    }
    return (action: parseIntent(_text), ai: false);
  }

  /// Con el modelo listo, se le pregunta por cada frase (con un respiro, por si
  /// aún se está escribiendo).
  void _maybeAskAi() {
    final ai = _ai;
    final text = _text;
    if (!ai.ready ||
        widget.targetObject != null ||
        _voice.listening ||
        text.isEmpty ||
        text == _aiFor) {
      return;
    }
    _aiTimer?.cancel();
    // Con margen: el dictado a veces entrega la frase final un poco después de
    // pararse, y cada pregunta al modelo en el móvil cuesta segundos.
    _aiTimer = Timer(const Duration(milliseconds: 900), () async {
      if (!mounted || _text != text) return;
      setState(() => _aiThinking = true);
      var used = ai;
      var a = await ai.interpret(text);
      // Gemini sin red (o con la cuota agotada): el modelo local, si lo hay.
      if (a == null &&
          ai is GeminiModel &&
          _app.ai.ready &&
          mounted &&
          _text == text) {
        used = _app.ai;
        a = await used.interpret(text);
      }
      if (!mounted) return;
      setState(() {
        _aiThinking = false;
        if (_text != text) return;
        _aiFor = text;
        _aiAction = a;
        _aiTime = used.lastLatency;
        _aiLabel = used is GeminiModel ? 'Gemini' : 'IA locale';
      });
    });
  }

  /// Lo que pone encima de la tarjeta: quién lo entendió o quién está pensando.
  String _thinkingLabel(bool fromAi) =>
      fromAi ? _aiLabel : (_app.gemini.ready ? 'Gemini' : 'IA locale');

  void _confirm(VoiceAction a) {
    final store = context.store;
    final target = widget.targetObject;
    if (target != null) {
      if (a is AddTable) {
        store.addBlock(
          target,
          BlockKind.table,
          data: {
            'rows': [
              ['', '', ''],
              ['', '', ''],
            ],
          },
        );
      } else {
        store.addBlock(target, BlockKind.text, data: {'text': _text});
      }
      Navigator.of(context).pop(const VoiceResult());
      return;
    }
    if (a is SearchFor) {
      Navigator.of(context).pop(VoiceResult(search: a.query));
      return;
    }
    final id = applyAction(store, a, space: widget.space);
    final open = a is NewNote || a is NewList || a is AddTable;
    Navigator.of(context).pop(
      VoiceResult(
        openId: open ? id : null,
        message: open ? null : 'Fatto: ${a.title}',
      ),
    );
  }

  Future<void> _toggle() async {
    if (_voice.listening) {
      await _voice.stop();
    } else if (_voice.available) {
      setState(() => _editing = false);
      await _voice.start();
    }
  }

  @override
  Widget build(BuildContext context) {
    final understood = _action;
    final action = understood?.action;
    final listening = _voice.listening;
    final local = _app.ai;
    final inTarget = widget.targetObject != null;

    return Scaffold(
      body: SafeArea(
        child: Constrained(
          maxWidth: 560,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    RoundButton(
                      icon: Ic.close,
                      tooltip: 'Chiudi',
                      onTap: () => Navigator.of(context).pop(),
                    ),
                    Expanded(
                      child: Text(
                        listening
                            ? 'STO ASCOLTANDO'
                            : (_voice.available
                                  ? 'IN PAUSA'
                                  : 'SCRIVI UN COMANDO'),
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13,
                          color: C.accent,
                          letterSpacing: 0.4,
                        ),
                      ),
                    ),
                    const SizedBox(width: 44),
                  ],
                ),
                const SizedBox(height: 36),
                if (_editing || !_voice.available)
                  TextField(
                    controller: _edit,
                    autofocus: _initDone,
                    maxLines: null,
                    onChanged: (_) {
                      setState(() {});
                      _maybeAskAi();
                    },
                    style: const TextStyle(
                      fontSize: 26,
                      height: 1.3,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -0.4,
                    ),
                    decoration: InputDecoration(
                      hintText: inTarget
                          ? 'Cosa aggiungo alla nota?'
                          : 'Di\' o scrivi cosa fare…',
                    ),
                  )
                else
                  GestureDetector(
                    onTap: () => setState(() => _editing = true),
                    child: Text(
                      _voice.text.isEmpty ? 'Parla pure…' : _voice.text,
                      style: TextStyle(
                        fontSize: 26,
                        height: 1.3,
                        fontWeight: FontWeight.w500,
                        letterSpacing: -0.4,
                        color: _voice.text.isEmpty ? C.faint : C.text,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  _voice.error != null
                      ? 'Microfono: ${_voice.error}'
                      : (_voice.available
                            ? 'Trascrizione in tempo reale'
                            : 'Dettatura non disponibile qui: scrivi il comando'),
                  style: TextStyle(fontSize: 13, color: C.muted),
                ),
                if (!_app.gemini.ready)
                  ListenableBuilder(
                    listenable: local,
                    builder: (context, _) => _AiLine(ai: local),
                  ),
                if (action != null) ...[
                  const SizedBox(height: 28),
                  _ActionCard(
                    action: action,
                    inTarget: inTarget,
                    // Hasta que conteste la IA no se confirma lo de las reglas.
                    thinking: _aiThinking || _aiPending,
                    aiTime: understood!.ai ? _aiTime : null,
                    aiLabel: _thinkingLabel(understood.ai),
                    onConfirm: () => _confirm(action),
                    onEdit: () => setState(() => _editing = true),
                  ),
                ],
                // En pantallas bajas (o con la tarjeta de la acción) el micrófono
                // se encoge en vez de salirse por abajo.
                Expanded(
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _Bars(
                            level: listening ? _voice.level : 0,
                            active: listening,
                          ),
                          const SizedBox(height: 28),
                          _BigMic(
                            listening: listening,
                            enabled: _voice.available,
                            onTap: _toggle,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (!inTarget)
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final s in _suggestions)
                        Pill(
                          '«$s»',
                          height: 34,
                          onTap: () async {
                            if (_voice.listening) await _voice.stop();
                            setState(() {
                              _editing = true;
                              _edit.text = s;
                            });
                          },
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Estado del modelo local, solo mientras se descarga, se carga o ha fallado.
class _AiLine extends StatelessWidget {
  const _AiLine({required this.ai});
  final LocalModel ai;

  @override
  Widget build(BuildContext context) {
    final text = switch (ai.status) {
      AiStatus.downloading =>
        'IA locale: download ${ai.fraction == null ? '…' : '${(ai.fraction! * 100).round()} %'}',
      AiStatus.loading => 'IA locale: caricamento…',
      AiStatus.error => 'IA locale non disponibile: si usano le regole',
      _ => null,
    };
    if (text == null) return const SizedBox.shrink();
    final busy =
        ai.status == AiStatus.downloading || ai.status == AiStatus.loading;
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (busy) ...[
            const Mascot(mood: StateMood.working, size: 36),
            const SizedBox(width: 6),
          ],
          Text(text, style: TextStyle(fontSize: 12, color: C.faint)),
        ],
      ),
    );
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({
    required this.action,
    required this.inTarget,
    required this.onConfirm,
    required this.onEdit,
    this.thinking = false,
    this.aiTime,
    this.aiLabel = 'IA locale',
  });
  final VoiceAction action;
  final bool inTarget;
  final VoidCallback onConfirm;
  final VoidCallback onEdit;

  /// El modelo local está pensando: lo de abajo es provisional.
  final bool thinking;

  /// Si lo entendió la IA, cuánto tardó.
  final Duration? aiTime;

  /// «Gemini» o «IA locale».
  final String aiLabel;

  @override
  Widget build(BuildContext context) {
    final title = inTarget && action is! AddTable
        ? 'Aggiungi testo alla nota'
        : action.title;
    final detail = inTarget && action is AddTable
        ? 'Tabella 3 × 2'
        : action.detail;
    return Panel(
      borderColor: C.borderStrong,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Eyebrow('Azione capita'),
              const Spacer(),
              if (thinking)
                Row(
                  children: [
                    Mascot(mood: StateMood.thinking, size: 44),
                    SizedBox(width: 8),
                    Eyebrow('$aiLabel: ci penso…', color: C.accent),
                  ],
                )
              else if (aiTime != null)
                Eyebrow(
                  '$aiLabel · ${(aiTime!.inMilliseconds / 1000).toStringAsFixed(1)} s',
                  color: C.accent,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 6),
          Text(detail, style: TextStyle(fontSize: 13, color: C.text3)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: WideButton(
                  'Conferma',
                  onTap: thinking ? null : onConfirm,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: WideButton('Modifica', primary: false, onTap: onEdit),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Bars extends StatelessWidget {
  const _Bars({required this.level, required this.active});
  final double level; // dB aproximados del reconocedor
  final bool active;

  static const _base = [14.0, 26, 40, 22, 48, 30, 44, 18, 34, 12];
  static final _colors = [
    C.check,
    Color(0xFF777777),
    Color(0xFFAAAAAA),
    C.text,
  ];

  @override
  Widget build(BuildContext context) {
    final amp = active ? (0.35 + (level.clamp(-2, 10) + 2) / 12 * 0.65) : 0.25;
    final rnd = Random(level.round());
    return SizedBox(
      height: 48,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < _base.length; i++) ...[
            if (i > 0) const SizedBox(width: 5),
            AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              width: 4,
              height: max(
                6,
                _base[i] * amp * (active ? 0.8 + rnd.nextDouble() * 0.4 : 1),
              ),
              decoration: BoxDecoration(
                color: _colors[(_base[i] / 14).floor().clamp(0, 3)],
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _BigMic extends StatelessWidget {
  const _BigMic({
    required this.listening,
    required this.enabled,
    required this.onTap,
  });
  final bool listening;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Container(
    width: 176,
    height: 176,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: C.border),
    ),
    alignment: Alignment.center,
    child: Container(
      width: 132,
      height: 132,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: listening ? C.accent : C.borderAccent),
      ),
      alignment: Alignment.center,
      child: Semantics(
        button: true,
        label: listening ? 'Ferma ascolto' : 'Ascolta',
        child: Material(
          color: enabled ? C.text : C.faint,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled ? onTap : null,
            child: SizedBox(
              width: 92,
              height: 92,
              child: Ico(
                listening ? Ic.stopRounded : Ic.micNoneRounded,
                size: 36,
                color: C.bg,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
