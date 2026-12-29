import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../data/notes.dart';
import '../data/store.dart';
import '../voice/intent.dart';
import 'ai_intent.dart';
import 'gemini_prompt.dart';

export 'gemini_prompt.dart'
    show GeminiModelOption, geminiModels, geminiModelById;

/// Lo que la pantalla de voz necesita de una IA: la local o Gemini.
abstract interface class IntentInterpreter {
  bool get ready;
  Duration? get lastLatency;
  Future<VoiceAction?> interpret(String text, {DateTime? today});
  void cancelPending();
}

/// Lo gastado en un mes en este dispositivo.
class GeminiUsage {
  const GeminiUsage(this.calls, this.input, this.output);
  final int calls;
  final int input;
  final int output;

  /// Dólares, con el precio de [m].
  double cost(GeminiModelOption m) =>
      input / 1e6 * m.inPerM + output / 1e6 * m.outPerM;
}

/// La IA en línea: Gemini, con la clave que pone la persona en Impostazioni.
/// La clave va en el almacén (sincronizado y cifrado de extremo a extremo), así
/// que el ordenador y la web enlazados la usan también.
///
/// Solo sale del dispositivo la frase dicha y los títulos de las listas, los
/// espacios y las categorías (ver [geminiContextOf]); nunca el contenido.
class GeminiModel extends ChangeNotifier implements IntentInterpreter {
  GeminiModel(this._store, {this.client});

  final Store? Function() _store;

  /// Para las pruebas; si no, uno nuevo por llamada.
  final http.Client? client;

  static const _endpoint =
      'https://generativelanguage.googleapis.com/v1beta/models';

  String get _key => _store()?.geminiKey ?? '';
  GeminiModelOption get model => geminiModelById(_store()?.geminiModel);

  @override
  bool get ready => _key.isNotEmpty;

  @override
  Duration? lastLatency;

  /// El último error (clave mal, sin red, cuota…), para Impostazioni.
  String? error;

  int _ticket = 0;

  @override
  void cancelPending() => _ticket++;

  @override
  Future<VoiceAction?> interpret(String text, {DateTime? today}) async {
    cancelPending();
    final ticket = _ticket;
    final store = _store();
    if (!ready || store == null || text.trim().isEmpty) return null;
    final now = today ?? DateTime.now();
    final sw = Stopwatch()..start();
    final json = await ask(
      geminiSystemPrompt(geminiContextOf(store), now),
      text.trim(),
    );
    lastLatency = sw.elapsed;
    notifyListeners();
    if (json == null || ticket != _ticket) return null;
    return actionFromAiJson(json, text, today: now);
  }

  /// Comprueba la clave con una frase de prueba. `null` si va bien, o el error.
  Future<String?> test() async {
    final r = await ask(
      geminiSystemPrompt((
        lists: const ['Spesa'],
        spaces: const [],
        categories: const [],
      ), DateTime.now()),
      'è finito il latte',
    );
    return r == null ? (error ?? 'Nessuna risposta') : null;
  }

  /// Una llamada a `generateContent` con [system] e [text]. `null` si falla.
  Future<Map<String, dynamic>?> ask(String system, String text) async {
    final key = _key;
    if (key.isEmpty) return null;
    final m = model;
    final c = client ?? http.Client();
    try {
      var body = geminiRequest(model: m.id, system: system, text: text);
      var res = await _post(c, m.id, key, body);
      // Un modelo que no admite fijar el razonamiento o el esquema: sin esa
      // opción (el prompt ya pide el JSON con ejemplos).
      final config = body['generationConfig'] as Map;
      for (final (word, field) in [
        ('thinking', 'thinkingConfig'),
        ('chema', 'responseJsonSchema'),
      ]) {
        if (res.statusCode == 400 &&
            res.body.contains(word) &&
            config.containsKey(field)) {
          config.remove(field);
          res = await _post(c, m.id, key, body);
        }
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (res.statusCode != 200) {
        final err = decoded is Map ? decoded['error'] : null;
        final msg = err is Map ? err['message'] : null;
        error = switch (res.statusCode) {
          400 when '$msg'.contains('API key') => 'Chiave non valida',
          403 => 'Chiave non autorizzata per questo modello',
          404 => 'Modello non disponibile per questa chiave',
          429 => 'Limite di richieste raggiunto: riprova più tardi',
          _ => 'Errore ${res.statusCode}${msg == null ? '' : ': $msg'}',
        };
        notifyListeners();
        return null;
      }
      final response = (decoded as Map).cast<String, Object?>();
      await _count(geminiUsage(response));
      final out = geminiText(response);
      if (out == null) {
        error = 'Risposta vuota';
        return null;
      }
      error = null;
      return (jsonDecode(out) as Map).cast<String, dynamic>();
    } on TimeoutException {
      error = 'Nessuna risposta (rete lenta?)';
      return null;
    } catch (e) {
      error = 'Senza connessione o risposta non valida';
      // ignore: avoid_print
      print('Gemini: $e');
      return null;
    } finally {
      if (client == null) c.close();
    }
  }

  Future<http.Response> _post(
    http.Client client,
    String model,
    String key,
    Map<String, Object?> body,
  ) => client
      .post(
        Uri.parse('$_endpoint/$model:generateContent'),
        // En la cabecera, no en la URL: así no queda en ningún registro de URLs.
        headers: {'content-type': 'application/json', 'x-goog-api-key': key},
        body: jsonEncode(body),
      )
      .timeout(const Duration(seconds: 15));

  static String _monthKey(DateTime d) =>
      'gemini.usage.${d.year}-${d.month.toString().padLeft(2, '0')}';

  Future<void> _count(({int input, int output}) u) async {
    final prefs = await SharedPreferences.getInstance();
    final k = _monthKey(DateTime.now());
    final old = prefs.getStringList(k) ?? const ['0', '0', '0'];
    int at(int i) => int.tryParse(old.length > i ? old[i] : '0') ?? 0;
    await prefs.setStringList(k, [
      '${at(0) + 1}',
      '${at(1) + u.input}',
      '${at(2) + u.output}',
    ]);
  }

  /// Lo gastado este mes en este dispositivo.
  Future<GeminiUsage> usageThisMonth() async {
    final prefs = await SharedPreferences.getInstance();
    final l = prefs.getStringList(_monthKey(DateTime.now())) ?? const [];
    int at(int i) => int.tryParse(l.length > i ? l[i] : '0') ?? 0;
    return GeminiUsage(at(0), at(1), at(2));
  }

  /// Guarda la clave (vacía = quitarla) y el modelo.
  void configure({String? key, String? model}) {
    _store()?.setGemini(key: key, model: model);
    error = null;
    notifyListeners();
  }
}
