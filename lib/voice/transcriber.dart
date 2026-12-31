import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/notes.dart';
import '../data/record.dart';
import '../data/store.dart';
import '../ui/audio_files.dart';
import 'tinyasr_engine.dart';
import 'whisper_engine.dart';

/// Un modelo de transcripción que se puede elegir.
typedef SpeechOption = ({String id, String name, int megabytes, String note});

/// El de TinyASR; los demás son de Whisper.
const tinyAsrId = 'tinyasr';

/// El primero es el de por defecto.
const speechModels = <SpeechOption>[
  (
    id: tinyAsrId,
    name: 'TinyASR',
    megabytes: 39,
    note: 'Consigliato: preciso e leggero',
  ),
  (
    id: 'tiny',
    name: 'Whisper Tiny',
    megabytes: 78,
    note: 'Il più leggero di Whisper',
  ),
  (id: 'base', name: 'Whisper Base', megabytes: 148, note: 'Buon equilibrio'),
  (
    id: 'small',
    name: 'Whisper Small',
    megabytes: 488,
    note: 'Il più preciso di Whisper, più lento',
  ),
];

/// Lenguas de la transcripción («auto»: la detecta el modelo).
const speechLanguages = [
  ('auto', 'Automatica'),
  ('it', 'Italiano'),
  ('es', 'Español'),
  ('en', 'English'),
];

/// El modelo con el que se arranca: el elegido; si nunca se eligió, el de por defecto,
/// salvo que ya se hubiera bajado Whisper Base (el de antes), que se conserva.
SpeechOption initialModel(String? saved, {required bool hasWhisperBase}) {
  final id = saved ?? (hasWhisperBase ? 'base' : tinyAsrId);
  return speechModels.firstWhere(
    (m) => m.id == id,
    orElse: () => speechModels.first,
  );
}

Future<bool> _has(String id) =>
    id == tinyAsrId ? tinyHasModel() : whisperHasModel(id);

enum SpeechStatus { missing, downloading, ready, error }

/// La transcripción de audios (TinyASR o Whisper), en el dispositivo y sin red (solo
/// para bajar el modelo, una vez). El modelo y la lengua son de cada
/// dispositivo (shared_preferences), como el de la IA local.
///
/// Lo transcrito va en un bloque de texto justo después del audio, que queda
/// marcado (`transcribed`): así se busca, sale en la vista previa y entra en
/// el resumen del diario.
class Transcriber extends ChangeNotifier {
  static const _modelKey = 'whisper.model';
  static const _langKey = 'whisper.lang';

  bool get supported => whisperSupported;

  SpeechOption model = speechModels.first;
  String lang = 'auto';
  SpeechStatus status = SpeechStatus.missing;
  String? error;

  /// Descarga en curso: lo bajado, en bytes.
  int received = 0;
  double? get fraction => status == SpeechStatus.downloading
      ? (received / (model.megabytes * 1e6)).clamp(0.0, 1.0)
      : null;

  /// Audios que se están transcribiendo (id del bloque → porcentaje).
  final working = <String, int>{};

  bool get ready => status == SpeechStatus.ready;

  Future<void>? _init;
  Future<void> init() => _init ??= _load();

  Future<void> _load() async {
    if (!supported) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString(_modelKey);
      model = initialModel(
        id,
        hasWhisperBase: id == null && await whisperHasModel('base'),
      );
      lang = prefs.getString(_langKey) ?? 'auto';
      status = await _has(model.id) ? SpeechStatus.ready : SpeechStatus.missing;
    } catch (e) {
      debugPrint('Trascrizione: $e');
    }
    notifyListeners();
  }

  Future<void> setLang(String l) async {
    lang = l;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_langKey, l);
  }

  /// Elige otro modelo; si ya está en el disco, queda listo.
  Future<void> select(SpeechOption m) async {
    if (status == SpeechStatus.downloading) return;
    model = m;
    status = await _has(m.id) ? SpeechStatus.ready : SpeechStatus.missing;
    error = null;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modelKey, m.id);
  }

  Future<bool> isDownloaded(SpeechOption m) => _has(m.id);

  Future<void>? _downloading;

  /// Baja el modelo elegido (si no está). `true` si al final está listo.
  Future<bool> download() async {
    if (!supported) return false;
    if (status == SpeechStatus.ready) return true;
    await (_downloading ??= _download().whenComplete(
      () => _downloading = null,
    ));
    return ready;
  }

  Future<void> _download() async {
    final m = model;
    status = SpeechStatus.downloading;
    received = 0;
    error = null;
    notifyListeners();
    final poll = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      received = m.id == tinyAsrId
          ? tinyReceivedBytes
          : await whisperPartialBytes(m.id);
      notifyListeners();
    });
    try {
      await (m.id == tinyAsrId ? tinyDownload() : whisperDownload(m.id));
      status = SpeechStatus.ready;
    } catch (e) {
      status = SpeechStatus.error;
      error = 'Download non riuscito. Controlla la connessione e riprova.';
      debugPrint('Trascrizione: $e');
    } finally {
      poll.cancel();
    }
    notifyListeners();
  }

  Future<void> deleteModel(SpeechOption m) async {
    await (m.id == tinyAsrId ? tinyDelete() : whisperDelete(m.id));
    if (m.id == model.id) status = SpeechStatus.missing;
    notifyListeners();
  }

  /// Transcribe el audio [block] y pone el texto en un bloque nuevo justo
  /// después. Devuelve el texto (vacío si no se ha oído nada), o `null` si no
  /// se pudo (sin modelo, o falla).
  Future<String?> transcribeBlock(Store store, Block block) async {
    final data = block.audio;
    if (!ready || data == null || working.containsKey(block.id)) return null;
    working[block.id] = 0;
    notifyListeners();
    String? path;
    try {
      final ext = switch (block.mime) {
        'audio/ogg' => 'ogg',
        'audio/wav' => 'wav',
        _ => 'm4a',
      };
      path = await cacheFile(
        'whisper-${DateTime.now().millisecondsSinceEpoch}.$ext',
        base64Decode(data),
      );
      void onProgress(int p) {
        if (!working.containsKey(block.id)) return;
        working[block.id] = p;
        notifyListeners();
      }

      final text = model.id == tinyAsrId
          ? await tinyTranscribe(path, lang: lang, onProgress: onProgress)
          : await whisperTranscribe(
              model.id,
              path,
              lang: lang,
              onProgress: onProgress,
            );
      if (text == null) return null;
      final clean = cleanTranscript(text);
      if (clean.isNotEmpty) insertTranscript(store, block, clean);
      store.updateBlock(block.id, {'transcribed': true});
      return clean;
    } catch (e) {
      debugPrint('Trascrizione: $e');
      return null;
    } finally {
      if (path != null) unawaited(deleteFile(path));
      working.remove(block.id);
      notifyListeners();
    }
  }
}

/// Sin las marcas de Whisper ([BLANK_AUDIO], (musica)…) ni espacios de más.
String cleanTranscript(String raw) => raw
    .replaceAll(RegExp(r'\[[^\]]*\]|\([^)]*\)'), ' ')
    .replaceAll(RegExp(r'[ \t]+'), ' ')
    .replaceAll(RegExp(r' *\n *'), '\n')
    .trim();

/// Un bloque de texto con [text] justo después de [audio] (antes del siguiente).
Block insertTranscript(Store store, Block audio, String text) {
  final siblings = store.blocksOf(audio.parent);
  final i = siblings.indexWhere((b) => b.id == audio.id);
  final next = i >= 0 && i + 1 < siblings.length ? siblings[i + 1] : null;
  final id = newId();
  store.put(id, {
    'type': 'block',
    'parent': audio.parent,
    'order': orderBetween(audio.order, next?.order),
    'kind': BlockKind.text,
    'text': text,
  });
  return Block(store.get(id)!);
}
