import 'dart:async';
import 'dart:convert';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:record/record.dart';

import '../data/notes.dart';
import 'audio_files.dart';
import 'icons.dart';
import 'theme.dart';

/// Grabar audio: en la web no (el navegador no deja un fichero que leer).
bool get canRecordAudio => !kIsWeb;

/// Lo más largo que se graba de una vez (el audio va dentro de la nota cifrada
/// y se sincroniza entero).
const maxRecording = Duration(minutes: 10);

String formatMs(int ms) {
  final s = ms ~/ 1000;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Abre la hoja de grabación. Devuelve los datos del bloque de audio (`audio`,
/// `mime`, `ms`), o `null` si se cancela o no hay permiso.
Future<Map<String, Object?>?> recordAudio(BuildContext context) =>
    showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isDismissible: false,
      enableDrag: false,
      builder: (_) => const _RecorderSheet(),
    );

class _RecorderSheet extends StatefulWidget {
  const _RecorderSheet();

  @override
  State<_RecorderSheet> createState() => _RecorderSheetState();
}

class _RecorderSheetState extends State<_RecorderSheet> {
  final _rec = AudioRecorder();
  final _watch = Stopwatch();
  Timer? _tick;
  StreamSubscription<Amplitude>? _amp;
  final _levels = <double>[];
  String? _path;
  String _mime = 'audio/mp4';
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  Future<void> _start() async {
    try {
      if (!await _rec.hasPermission()) {
        setState(() => _error = 'Serve il permesso del microfono.');
        return;
      }
      // AAC (m4a) dove c'è; se no Opus o, come ultima cosa, WAV.
      var (encoder, ext, mime) = (AudioEncoder.aacLc, 'm4a', 'audio/mp4');
      if (!await _rec.isEncoderSupported(encoder)) {
        (encoder, ext, mime) = await _rec.isEncoderSupported(AudioEncoder.opus)
            ? (AudioEncoder.opus, 'opus', 'audio/ogg')
            : (AudioEncoder.wav, 'wav', 'audio/wav');
      }
      _mime = mime;
      _path = await tempPath(
        'pirecord-${DateTime.now().millisecondsSinceEpoch}.$ext',
      );
      await _rec.start(
        RecordConfig(
          encoder: encoder,
          bitRate: 48000,
          sampleRate: 32000,
          numChannels: 1,
          noiseSuppress: true,
        ),
        path: _path!,
      );
      _watch.start();
      _tick = Timer.periodic(const Duration(milliseconds: 250), (_) {
        if (_watch.elapsed >= maxRecording) {
          unawaited(_stop(save: true));
        } else {
          setState(() {});
        }
      });
      _amp = _rec.onAmplitudeChanged(const Duration(milliseconds: 120)).listen((
        a,
      ) {
        // dBFS (-60…0) → 0…1.
        final v = ((a.current + 60) / 60).clamp(0.04, 1.0);
        setState(() {
          _levels.add(v);
          if (_levels.length > 48) _levels.removeAt(0);
        });
      });
      setState(() {});
    } catch (e) {
      setState(() => _error = 'Non si può registrare: $e');
    }
  }

  Future<void> _stop({required bool save}) async {
    if (_saving) return;
    _saving = true;
    _tick?.cancel();
    await _amp?.cancel();
    _watch.stop();
    final ms = _watch.elapsedMilliseconds;
    Map<String, Object?>? result;
    try {
      final path = await _rec.stop() ?? _path;
      if (save && path != null && ms > 300) {
        final bytes = await takeFile(path);
        result = {'audio': base64Encode(bytes), 'mime': _mime, 'ms': ms};
      } else if (path != null) {
        await deleteFile(path);
      }
    } catch (e) {
      debugPrint('Audio: $e');
    }
    if (mounted) Navigator.of(context).pop(result);
  }

  @override
  void dispose() {
    _tick?.cancel();
    _amp?.cancel();
    _rec.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            _error ?? (_watch.isRunning ? 'Sto registrando…' : 'Un momento…'),
            style: TextStyle(
              fontSize: 15,
              color: _error != null ? C.danger : C.text2,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            formatMs(_watch.elapsedMilliseconds),
            style: const TextStyle(
              fontSize: 40,
              fontWeight: FontWeight.w300,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(height: 44, child: _Levels(_levels)),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _Btn(
                label: 'Annulla',
                icon: Ic.close,
                onTap: () => _error != null
                    ? Navigator.of(context).pop()
                    : _stop(save: false),
              ),
              const SizedBox(width: 28),
              _Btn(
                label: 'Salva',
                icon: Ic.stopRounded,
                big: true,
                onTap: _error != null || !_watch.isRunning
                    ? null
                    : () => _stop(save: true),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

/// El nivel de la voz, en barras que corren de derecha a izquierda.
class _Levels extends StatelessWidget {
  const _Levels(this.levels);
  final List<double> levels;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 0; i < 48; i++)
        Container(
          width: 3,
          margin: const EdgeInsets.symmetric(horizontal: 1.5),
          height:
              44 *
              (i < 48 - levels.length
                  ? 0.04
                  : levels[i - (48 - levels.length)]),
          decoration: BoxDecoration(
            color: C.accent,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
    ],
  );
}

class _Btn extends StatelessWidget {
  const _Btn({
    required this.label,
    required this.icon,
    required this.onTap,
    this.big = false,
  });
  final String label;
  final IconGlyph icon;
  final VoidCallback? onTap;
  final bool big;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: label,
    excludeSemantics: true,
    child: Material(
      color: big ? C.danger : C.surface3,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox.square(
          dimension: big ? 72 : 52,
          child: Ico(icon, size: big ? 30 : 22, color: big ? C.bg : C.text2),
        ),
      ),
    ),
  );
}

/// Reproductor de un bloque de audio: play/pausa, progreso y duración.
class AudioBlockView extends StatefulWidget {
  const AudioBlockView({super.key, required this.block, this.compact = false});
  final Block block;

  /// En la tarjeta de inicio: más pequeño.
  final bool compact;

  @override
  State<AudioBlockView> createState() => _AudioBlockViewState();
}

class _AudioBlockViewState extends State<AudioBlockView> {
  AudioPlayer? _player;
  final _subs = <StreamSubscription<Object?>>[];
  PlayerState _state = PlayerState.stopped;
  Duration _pos = Duration.zero;
  Duration? _dur;

  Future<AudioPlayer> _ensure() async {
    final p = _player;
    if (p != null) return p;
    final player = _player = AudioPlayer();
    _subs.addAll([
      player.onPlayerStateChanged.listen((s) => setState(() => _state = s)),
      player.onPositionChanged.listen((d) => setState(() => _pos = d)),
      player.onDurationChanged.listen((d) => setState(() => _dur = d)),
      player.onPlayerComplete.listen(
        (_) => setState(() {
          _pos = Duration.zero;
          _state = PlayerState.completed;
        }),
      ),
    ]);
    final b = widget.block;
    final data = b.audio!;
    if (kIsWeb) {
      await player.setSource(UrlSource('data:${b.mime};base64,$data'));
    } else {
      // Al reproductor, desde un fichero temporal (el audio vive en la nota).
      final ext = switch (b.mime) {
        'audio/ogg' => 'opus',
        'audio/wav' => 'wav',
        _ => 'm4a',
      };
      final path = await cacheFile(
        'pirecord-play-${b.id}.$ext',
        base64Decode(data),
      );
      await player.setSource(DeviceFileSource(path));
    }
    return player;
  }

  Future<void> _toggle() async {
    if (widget.block.audio == null) return;
    final p = await _ensure();
    if (_state == PlayerState.playing) {
      await p.pause();
    } else {
      await p.resume();
    }
  }

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    _player?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final total = _dur ?? Duration(milliseconds: widget.block.ms);
    final playing = _state == PlayerState.playing;
    final progress = total.inMilliseconds == 0
        ? 0.0
        : (_pos.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final size = widget.compact ? 34.0 : 44.0;
    return Container(
      padding: EdgeInsets.all(widget.compact ? 6 : 10),
      decoration: BoxDecoration(
        color: C.surface2,
        borderRadius: BorderRadius.circular(size),
        border: Border.all(color: C.border),
      ),
      child: Row(
        children: [
          Semantics(
            button: true,
            label: playing ? 'Pausa' : 'Riproduci',
            excludeSemantics: true,
            child: Material(
              color: C.text,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _toggle,
                child: SizedBox.square(
                  dimension: size,
                  child: Ico(
                    playing ? Ic.pause : Ic.play,
                    size: size * 0.45,
                    color: C.bg,
                  ),
                ),
              ),
            ),
          ),
          SizedBox(width: widget.compact ? 8 : 12),
          Expanded(
            child: widget.compact
                ? ClipRRect(
                    borderRadius: BorderRadius.circular(2),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 3,
                      color: C.accent,
                      backgroundColor: C.border,
                    ),
                  )
                : SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 6,
                      ),
                      overlayShape: SliderComponentShape.noOverlay,
                      activeTrackColor: C.accent,
                      inactiveTrackColor: C.border,
                      thumbColor: C.accent,
                    ),
                    child: Slider(
                      value: progress,
                      onChanged: (v) async {
                        final p = await _ensure();
                        await p.seek(total * v);
                      },
                    ),
                  ),
          ),
          SizedBox(width: widget.compact ? 8 : 12),
          Text(
            formatMs(
              (playing || _pos > Duration.zero ? _pos : total).inMilliseconds,
            ),
            style: TextStyle(
              fontSize: widget.compact ? 12 : 13,
              color: C.muted,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          SizedBox(width: widget.compact ? 6 : 8),
        ],
      ),
    );
  }
}
