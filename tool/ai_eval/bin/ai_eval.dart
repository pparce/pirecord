// Pasa frases reales por el modelo local, con el mismo prompt y esquema que la app,
// y dice cuántas entiende y cuánto tarda. Usa el modelo de la caché de llamadart (si
// no está, lo descarga: ≈1,1 GB).
//
//   cd tool/ai_eval && dart run bin/ai_eval.dart [ruta-o-url-del-modelo.gguf]
//
// (Con `flutter test` no se puede: ahí no se carga el motor nativo.)
import 'package:llamadart/llamadart.dart';

import '../../../lib/ai/ai_prompt.dart';

const _defaultModel =
    'https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf';

typedef Check =
    bool Function(
      Map<String, dynamic> j,
      String? due,
      bool urgent,
      String? time,
    );

final _today = DateTime(2026, 12, 12); // sábado

final Map<String, Check> _cases = {
  'Compra latte, pane e due mele': (j, d, u, h) =>
      j['action'] == 'add_to_list' && (j['items'] as List).length == 3,
  'Devo chiamare il dentista venerdì, è urgente': (j, d, u, h) =>
      j['action'] == 'new_task' && d == '2026-12-18' && u,
  'Dove avevo segnato la password del wifi?': (j, d, u, h) =>
      j['action'] == 'search',
  'Apúntame que mañana tengo que llamar al fontanero': (j, d, u, h) =>
      j['action'] == 'new_task' &&
      d == '2026-12-13' &&
      !u &&
      (j['text'] as String).contains('llamar'),
  'Crea una lista per le vacanze con costume e crema solare': (j, d, u, h) =>
      j['action'] == 'new_list' && (j['items'] as List).length == 2,
  "Idea: un'app per annaffiare le piante": (j, d, u, h) =>
      j['action'] == 'new_note',
  'Mi serve una tabella per i conti di casa': (j, d, u, h) =>
      j['action'] == 'add_table',
  'Ricordami di pagare la bolletta lunedì': (j, d, u, h) =>
      j['action'] == 'new_task' && d == '2026-12-14' && !u,
  'Metti il detersivo nella lista della spesa': (j, d, u, h) =>
      j['action'] == 'add_to_list',
  'El jueves tengo cena con Marta a las nueve': (j, d, u, h) =>
      j['action'] == 'new_event' && d == '2026-12-17' && h == '21:00',
  'Busca lo que escribí sobre el viaje a Roma': (j, d, u, h) =>
      j['action'] == 'search',
  'Oggi il tram era pienissimo, ho fatto tardi al lavoro': (j, d, u, h) =>
      j['action'] == 'new_note',
  'Necesito comprar pilas y una bombilla': (j, d, u, h) =>
      j['action'] == 'add_to_list' && (j['items'] as List).length == 2,
  'Il compleanno di Luca è domenica, devo comprargli un regalo': (j, d, u, h) =>
      (j['action'] == 'new_task' || j['action'] == 'new_event') &&
      d == '2026-12-13',
  'Mañana a primera hora llamar al banco, es importante': (j, d, u, h) =>
      j['action'] == 'new_task' && d == '2026-12-13' && u,
  'Cosa avevo annotato sul corso di Flutter?': (j, d, u, h) =>
      j['action'] == 'search',
  // Lo que se acaba va a la compra; terminar otra cosa, no.
  'È finito il pane': (j, d, u, h) =>
      j['action'] == 'add_to_list' &&
      j['list'] == 'spesa' &&
      (j['items'] as List).join() == 'pane',
  'Sono finite le uova e anche il latte': (j, d, u, h) =>
      j['action'] == 'add_to_list' && (j['items'] as List).length == 2,
  "Non c'è più caffè": (j, d, u, h) => j['action'] == 'add_to_list',
  'Se acabó la leche': (j, d, u, h) =>
      j['action'] == 'add_to_list' && j['list'] == 'spesa',
  'No queda papel higiénico': (j, d, u, h) => j['action'] == 'add_to_list',
  'Ho finito il report per il capo': (j, d, u, h) =>
      j['action'] == 'new_note' || j['action'] == 'new_task',
  // Citas: tarea con día (y la hora en el texto).
  'Martedì alle tre riunione con Paolo': (j, d, u, h) =>
      j['action'] == 'new_event' &&
      d == '2026-12-15' &&
      (h == '15:00' || h == '03:00'),
  'El viernes tengo médico a las once': (j, d, u, h) =>
      j['action'] == 'new_event' && d == '2026-12-18' && h == '11:00',
  'Domani alle 18:30 aperitivo con Giulia': (j, d, u, h) =>
      j['action'] == 'new_event' && d == '2026-12-13' && h == '18:30',
  'Il 20 dicembre è il compleanno di mia sorella': (j, d, u, h) =>
      j['action'] == 'new_event' || j['action'] == 'new_task',
  'Devo pagare l\'affitto lunedì': (j, d, u, h) =>
      j['action'] == 'new_task' && d == '2026-12-14',
};

Future<void> main(List<String> args) async {
  await LlamaLogging.configure();
  // --cpu: sin GPU y con 4 hilos, para parecerse a un móvil.
  final cpu = args.contains('--cpu');
  final models = args.where((a) => !a.startsWith('--')).toList();
  if (models.isEmpty) models.add(_defaultModel);
  final summary = <String>[];
  for (final model in models) {
    summary.add(await _evaluate(model, cpu: cpu));
  }
  print('\n${summary.join('\n')}');
}

Future<String> _evaluate(String model, {required bool cpu}) async {
  final name = model.split('/').last;
  print('\n== $name${cpu ? ' (solo CPU, 4 hilos)' : ''}');
  final engine = LlamaEngine(LlamaBackend());
  final load = Stopwatch()..start();
  await engine.setModel(
    LlamaModel(
      model.startsWith('http')
          ? ModelSource.parse(model)
          : ModelSource.path(model),
    ),
    params: ModelParams(
      contextSize: 2048,
      gpuLayers: cpu ? 0 : ModelParams.maxGpuLayers,
      numberOfThreads: cpu ? 4 : 0,
      numberOfThreadsBatch: cpu ? 4 : 0,
    ),
  );
  // Calentar, como la app: el prompt de instrucciones se procesa una vez.
  final warm = Stopwatch()..start();
  await _ask(engine, 'ok');
  print(
    'Cargado en ${load.elapsedMilliseconds} ms · calentado en ${warm.elapsedMilliseconds} ms\n',
  );

  var ok = 0;
  var total = 0;
  for (final e in _cases.entries) {
    final sw = Stopwatch()..start();
    Map<String, dynamic>? j;
    try {
      j = await _ask(engine, e.key);
    } catch (err) {
      print('✗ error «${e.key}»: $err');
      continue;
    }
    final ms = sw.elapsedMilliseconds;
    total += ms;
    // Lo mismo que hace la app (actionFromAiJson): día y urgencia, por palabras.
    final day = dayInText(e.key).isNotEmpty
        ? dayInText(e.key)
        : j['day'] as String;
    final due = dueFromDay(day, _today);
    final urgent = urgentInText(e.key);
    final good = e.value(
      j,
      due,
      urgent,
      eventTime(e.key, j['time'] as String? ?? ''),
    );
    if (good) ok++;
    final shown = {
      for (final k in j.keys)
        if (j[k] != '' && !(j[k] is List && (j[k] as List).isEmpty)) k: j[k],
    };
    print(
      '${good ? '✓' : '✗'} ${ms.toString().padLeft(5)} ms  «${e.key}»\n           $shown',
    );
  }
  await engine.dispose();
  final line =
      '${name.padRight(40)} $ok / ${_cases.length} bien · media ${total ~/ _cases.length} ms';
  print('\n$line');
  return line;
}

Future<Map<String, dynamic>> _ask(LlamaEngine engine, String text) =>
    engine.createStructuredJson(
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
      params: const GenerationParams(maxTokens: 128, temp: 0),
      enableThinking: false,
    );
