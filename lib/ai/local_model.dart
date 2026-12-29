import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:llamadart/llamadart.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../voice/intent.dart';
import 'ai_intent.dart';
import 'gemini_model.dart' show IntentInterpreter;
import 'model_catalog.dart';
import 'model_storage.dart';

enum AiStatus {
  /// Nunca se ha preguntado en este dispositivo: al entrar se ofrece la descarga.
  unasked,

  /// El usuario dijo que no (se puede activar en Impostazioni).
  off,
  downloading,

  /// Descargado: cargándolo en memoria.
  loading,
  ready,
  error,
}

/// El modelo de IA local (llama.cpp, vía `llamadart`). No va dentro de la app: se
/// descarga la primera vez que el usuario lo acepta, se guarda en la carpeta de
/// datos de la app (ver model_storage_io.dart; en la web, la caché del navegador)
/// y en cada arranque se carga desde ahí sin red.
///
/// La elección es de cada dispositivo (shared_preferences, no el almacén que se
/// sincroniza): cada uno descarga su copia.
class LocalModel extends ChangeNotifier implements IntentInterpreter {
  /// Un modelo fuera del catálogo, fijado al compilar:
  /// `--dart-define=AI_MODEL_URL=https://…/modelo.gguf` (y AI_MODEL_SHA256).
  static const _customUrl = String.fromEnvironment('AI_MODEL_URL');
  static const _customSha256 = String.fromEnvironment('AI_MODEL_SHA256');

  /// El modelo elegido en este dispositivo (Impostazioni › Intelligenza locale).
  AiModelOption model = _customUrl.isEmpty
      ? aiModels.first
      : AiModelOption(
          id: 'custom',
          name: Uri.parse(_customUrl).pathSegments.last,
          url: _customUrl,
          sha256: _customSha256.isEmpty ? null : _customSha256,
          megabytes: 0,
          note: 'Fissato alla compilazione',
        );
  String? get _sha256 => model.sha256;

  static const _prefKey = 'ai.model';
  static const _modelPrefKey = 'ai.modelId';

  AiStatus status = AiStatus.unasked;
  double? fraction;
  int receivedBytes = 0;
  int? totalBytes;
  String? error;

  /// Lo que tardó la última interpretación, para la prueba de concepto.
  @override
  Duration? lastLatency;

  LlamaEngine? _engine;
  ModelDownloadCancelToken? _cancel;
  Future<void>? _starting;
  Future<void> _queue = Future.value();

  @override
  bool get ready => status == AiStatus.ready;
  bool get busy => status == AiStatus.downloading || status == AiStatus.loading;

  ModelSource get _source => ModelSource.parse(model.url);

  Future<void>? _init;

  /// Lee la elección guardada y, si estaba activado, lo carga (o sigue la descarga).
  /// Se puede llamar varias veces: todas esperan a la misma lectura.
  Future<void> init() => _init ??= _readChoice();

  Future<void> _readChoice() async {
    final prefs = await SharedPreferences.getInstance();
    if (_customUrl.isEmpty) model = aiModelById(prefs.getString(_modelPrefKey));
    switch (prefs.getString(_prefKey)) {
      case 'on':
        unawaited(start());
      case 'off':
        status = AiStatus.off;
        notifyListeners();
      default:
        status = AiStatus.unasked;
        notifyListeners();
    }
  }

  /// El usuario acepta: se guarda y se descarga / carga.
  Future<void> enable() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, 'on');
    await start();
  }

  /// El usuario no lo quiere (ahora). Si [deleteFile], además borra el modelo.
  Future<void> disable({bool deleteFile = false}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefKey, 'off');
    _cancel?.cancel();
    final engine = _engine;
    _engine = null;
    _starting = null;
    final manager =
        engine?.modelDownloadManager ??
        await modelManager(_source, sha256: _sha256);
    await engine?.dispose();
    if (deleteFile && !kIsWeb) {
      try {
        await manager.remove(_source.cacheKey);
      } catch (_) {
        // Si no estaba descargado (o se está usando en otro lado), nada que borrar.
      }
    }
    status = AiStatus.off;
    fraction = null;
    error = null;
    notifyListeners();
  }

  /// Cambia de modelo: libera el actual y, si la IA está activada, descarga (si
  /// hace falta) y carga el nuevo. El anterior se queda en el dispositivo.
  Future<void> select(AiModelOption option) async {
    if (option.id == model.id) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_modelPrefKey, option.id);
    final wasOn = status != AiStatus.off && status != AiStatus.unasked;
    _cancel?.cancel();
    final engine = _engine;
    _engine = null;
    _starting = null;
    await engine?.dispose();
    _recent.clear();
    model = option;
    if (wasOn) {
      status = AiStatus.loading;
      notifyListeners();
      await start();
    } else {
      notifyListeners();
    }
  }

  /// Si [option] ya está descargado en este dispositivo (en la web no se sabe).
  Future<bool> isDownloaded(AiModelOption option) async {
    if (kIsWeb) return false;
    try {
      final source = ModelSource.parse(option.url);
      final m = await modelManager(source, sha256: option.sha256);
      return await m.get(source.cacheKey) != null;
    } catch (_) {
      return false;
    }
  }

  /// Borra [option] del dispositivo (no el que está en uso).
  Future<void> deleteDownloaded(AiModelOption option) async {
    if (kIsWeb || option.id == model.id) return;
    try {
      final source = ModelSource.parse(option.url);
      final m = await modelManager(source, sha256: option.sha256);
      await m.remove(source.cacheKey);
    } catch (_) {}
    notifyListeners();
  }

  /// Descarga el modelo si hace falta (sigue desde donde se quedó) y lo carga.
  Future<void> start() => _starting ??= _start().whenComplete(() {
    _starting = null;
  });

  Future<void> _start() async {
    if (ready) return;
    error = null;
    fraction = null;
    status = AiStatus.loading;
    notifyListeners();

    final engine = _engine ??= LlamaEngine(
      LlamaBackend(),
      modelDownloadManager: await modelManager(_source, sha256: _sha256),
    );
    final cancel = _cancel = ModelDownloadCancelToken();
    try {
      await engine.setModel(
        LlamaModel(_source),
        // La orden y la tabla de fechas caben de sobra en 2048 tokens.
        params: const ModelParams(contextSize: 2048),
        // En la web descarga el navegador: no admite ni cancelar ni comprobar el hash.
        download: kIsWeb
            ? ModelLoadOptions.defaults
            : ModelLoadOptions(cancelToken: cancel, sha256: _sha256),
        onProgress: (p) {
          if (_engine != engine) return;
          final done = p.totalBytes != null && p.receivedBytes >= p.totalBytes!;
          status = done ? AiStatus.loading : AiStatus.downloading;
          fraction = p.fraction;
          receivedBytes = p.receivedBytes;
          totalBytes = p.totalBytes;
          notifyListeners();
        },
      );
      if (_engine != engine) return;
      // Calentar: procesar ya el prompt de instrucciones (≈700 tokens). llama.cpp
      // reutiliza ese prefijo en las siguientes llamadas, así que cada frase solo
      // tiene que leer sus propias palabras. En un móvil sin GPU es casi todo el
      // tiempo de una petición.
      await _run(engine, 'ok', DateTime.now(), label: 'riscaldamento');
      if (_engine != engine) return;
      status = AiStatus.ready;
    } on LlamaException catch (e) {
      if (_engine != engine || cancel.isCancelled) return;
      status = AiStatus.error;
      error = e.message;
    } catch (e) {
      if (_engine != engine) return;
      status = AiStatus.error;
      error = '$e';
    }
    notifyListeners();
  }

  /// Sube con cada petición nueva: las que se quedaron en cola ya no hacen falta.
  int _ticket = 0;

  /// Las últimas respuestas del modelo, por frase (la más reciente al final).
  final _recent = <String, Map<String, dynamic>>{};

  /// Pregunta al modelo qué acción es [text]. `null` si el modelo no está listo,
  /// falla o la petición se ha sustituido por otra (y entonces la frase se queda
  /// como nota, igual que sin IA).
  @override
  Future<VoiceAction?> interpret(String text, {DateTime? today}) {
    // Un motor genera una cosa cada vez: van en cola, y si llega otra frase
    // (el dictado aún cambiaba, o se cerró la pantalla) la anterior no cuenta.
    cancelPending();
    final ticket = _ticket;
    final next = _queue.then((_) async {
      final engine = _engine;
      if (ticket != _ticket ||
          !ready ||
          engine == null ||
          text.trim().isEmpty) {
        return null;
      }
      final sw = Stopwatch()..start();
      final key = text.trim().toLowerCase();
      // Con temperatura 0 la misma frase da siempre lo mismo, y repetirla tal
      // cual hace que llama.cpp vuelva a leer el prompt entero (≈20 s en el
      // móvil): mejor contestar de memoria.
      final json =
          _recent[key] ?? await _run(engine, text, today ?? DateTime.now());
      if (json != null) {
        _recent.remove(key);
        _recent[key] = json;
        if (_recent.length > 32) _recent.remove(_recent.keys.first);
      }
      lastLatency = sw.elapsed;
      notifyListeners();
      if (json == null || ticket != _ticket) return null;
      return actionFromAiJson(json, text, today: today);
    });
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// Un resumen breve, en italiano y en segunda persona, de las páginas del
  /// diario de [digest] (una línea por día). `null` si el modelo no está listo
  /// o falla.
  Future<String?> summarizeDiary(String digest) {
    final next = _queue.then((_) async {
      final engine = _engine;
      if (!ready || engine == null || digest.trim().isEmpty) return null;
      // Lo más reciente si es muy largo: el contexto del modelo es pequeño.
      final text = digest.length > 6000
          ? digest.substring(digest.length - 6000)
          : digest;
      try {
        final json = await engine.createStructuredJson(
          [
            const LlamaChatMessage.fromText(
              role: LlamaChatRole.system,
              text:
                  'Sei un diario personale. Ricevi le pagine di alcuni giorni '
                  '(data, umore da 1 a 5 e testo). Scrivi un riassunto breve e '
                  'gentile in italiano, in seconda persona: come sono andati '
                  'questi giorni, cosa si ripete, cosa ha fatto stare bene o '
                  'male. Massimo 5 frasi. Non inventare niente che non ci sia.',
            ),
            LlamaChatMessage.fromText(role: LlamaChatRole.user, text: text),
          ],
          output: LlamaStructuredOutput.jsonSchema(
            schema: const {
              'type': 'object',
              'properties': {
                'riassunto': {'type': 'string'},
              },
              'required': ['riassunto'],
            },
            decoder: (m) => m,
          ),
          params: const GenerationParams(maxTokens: 320, temp: 0.3),
          enableThinking: false,
        );
        final r = json['riassunto'];
        return r is String && r.trim().isNotEmpty ? r.trim() : null;
      } catch (e) {
        // ignore: avoid_print
        print('IA locale (diario): $e');
        return null;
      } finally {
        await _logPerf(engine, 'diario');
      }
    });
    _queue = next.then((_) {}, onError: (_) {});
    return next;
  }

  /// Deja sin efecto lo que esté pensando o en cola. No corta la generación en
  /// curso (acaba sola en unos segundos): cortarla a medias estropea el prompt
  /// ya procesado y la siguiente petición tendría que volver a leerlo entero
  /// (≈20 s en un móvil sin GPU).
  @override
  void cancelPending() => _ticket++;

  Future<Map<String, dynamic>?> _run(
    LlamaEngine engine,
    String text,
    DateTime today, {
    String label = 'comando',
  }) async {
    try {
      return await engine.createStructuredJson(
        [
          const LlamaChatMessage.fromText(
            role: LlamaChatRole.system,
            text: aiSystemPrompt,
          ),
          LlamaChatMessage.fromText(role: LlamaChatRole.user, text: text),
        ],
        output: LlamaStructuredOutput.jsonSchema(
          schema: aiIntentSchema,
          decoder: (m) => m,
        ),
        // El JSON completo son ≈50 tokens.
        params: const GenerationParams(maxTokens: 128, temp: 0),
        // Qwen3 «piensa» antes de contestar si no se le dice: aquí sobra.
        enableThinking: false,
      );
    } catch (e) {
      // ignore: avoid_print
      print('IA locale ($label): $e');
      return null;
    } finally {
      await _logPerf(engine, label);
    }
  }

  /// En el log (también en release, `adb logcat -s flutter`): dónde se va el tiempo.
  Future<void> _logPerf(LlamaEngine engine, String label) async {
    try {
      final p = await engine.getPerformanceContext();
      if (p == null) return;
      // ignore: avoid_print
      print(
        'IA locale ($label): prompt ${p.promptEvalTokens} tok '
        '${p.promptEvalMs.round()} ms · risposta ${p.evalTokens} tok '
        '${p.evalMs.round()} ms · campionamento ${p.sampleMs.round()} ms',
      );
    } catch (_) {}
  }

  @override
  void dispose() {
    _cancel?.cancel();
    unawaited(_engine?.dispose());
    _engine = null;
    super.dispose();
  }

  /// Para cerrar la app (escritorio): libera el modelo antes de salir.
  Future<void> shutdown() async {
    _cancel?.cancel();
    final engine = _engine;
    _engine = null;
    await engine?.dispose();
  }
}
