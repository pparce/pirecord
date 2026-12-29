import 'package:flutter/foundation.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Dictado con el reconocedor del sistema (en el dispositivo cuando lo permite).
/// En la web solo funciona en contexto seguro (https o localhost): servida por el
/// móvil en la red local no hay micrófono, y la pantalla de voz deja escribir.
class VoiceService extends ChangeNotifier {
  final _stt = SpeechToText();
  bool _ready = false;
  bool listening = false;
  String text = '';
  double level = 0;
  String? error;
  String? _locale;

  Future<bool> init() async {
    if (_ready) return true;
    try {
      _ready = await _stt.initialize(
        onError: (e) {
          error = e.errorMsg;
          listening = false;
          notifyListeners();
        },
        onStatus: (s) {
          listening = s == 'listening';
          notifyListeners();
        },
      );
      if (_ready) {
        final locales = await _stt.locales();
        final it = locales.where(
          (l) => l.localeId.toLowerCase().startsWith('it'),
        );
        _locale = it.isNotEmpty
            ? it.first.localeId
            : (await _stt.systemLocale())?.localeId;
      }
    } catch (e) {
      error = '$e';
      _ready = false;
    }
    notifyListeners();
    return _ready;
  }

  bool get available => _ready;

  Future<void> start() async {
    if (!await init()) return;
    text = '';
    error = null;
    await _stt.listen(
      onResult: _onResult,
      onSoundLevelChange: (l) {
        level = l;
        notifyListeners();
      },
      listenOptions: SpeechListenOptions(
        localeId: _locale,
        partialResults: true,
        listenMode: ListenMode.dictation,
        pauseFor: const Duration(seconds: 3),
        listenFor: const Duration(seconds: 60),
      ),
    );
    listening = true;
    notifyListeners();
  }

  Future<void> stop() async {
    await _stt.stop();
    listening = false;
    notifyListeners();
  }

  void _onResult(SpeechRecognitionResult r) {
    text = r.recognizedWords;
    notifyListeners();
  }

  @override
  void dispose() {
    _stt.cancel();
    super.dispose();
  }
}
