// Sin dependencias de Flutter: lo que se manda a Gemini y cómo se lee lo que vuelve.

import '../data/notes.dart';
import '../data/store.dart';
import 'ai_prompt.dart';

/// Un modelo de Gemini que se puede elegir, con su precio (dólares por millón
/// de tokens, nivel de pago estándar) para estimar el gasto.
class GeminiModelOption {
  const GeminiModelOption(
    this.id,
    this.name,
    this.inPerM,
    this.outPerM,
    this.note,
  );
  final String id;
  final String name;
  final double inPerM;
  final double outPerM;
  final String note;
}

/// De más barato a más caro. 2.5 Flash-Lite es el más barato, pero Google solo
/// lo deja usar a proyectos que ya lo usaban: a los nuevos les da error.
const geminiModels = [
  GeminiModelOption(
    'gemini-3.1-flash-lite',
    'Gemini 3.1 Flash-Lite',
    0.25,
    1.50,
    'Il più economico per le chiavi nuove',
  ),
  GeminiModelOption(
    'gemini-2.5-flash-lite',
    'Gemini 2.5 Flash-Lite',
    0.10,
    0.40,
    'Ancora più economico, ma solo per progetti che lo usavano già',
  ),
  GeminiModelOption(
    'gemini-3.5-flash-lite',
    'Gemini 3.5 Flash-Lite',
    0.30,
    2.50,
    'Più recente, un po\' più caro',
  ),
];

GeminiModelOption geminiModelById(String? id) => geminiModels.firstWhere(
  (m) => m.id == id,
  orElse: () => geminiModels.first,
);

/// Cuántas listas se mandan como mucho (las más recientes primero).
const _maxLists = 60;

/// Lo único de las notas que sale del dispositivo: el título de las listas que
/// hay (para poder añadir a una que ya existe), y los nombres de los espacios y
/// las categorías. Ni el contenido de ninguna nota ni los títulos de las
/// protegidas con candado.
({List<String> lists, List<String> spaces, List<String> categories})
geminiContextOf(Store store) {
  final lists =
      store.objects
          .where(
            (o) =>
                o.kind == Kind.lista &&
                !o.locked &&
                !o.categories.any(store.categoryLocked) &&
                o.title.trim().isNotEmpty,
          )
          .toList()
        ..sort((a, b) => b.created.compareTo(a.created));
  String clip(String s) =>
      s.trim().length > 60 ? s.trim().substring(0, 60) : s.trim();
  return (
    lists: [for (final o in lists.take(_maxLists)) clip(o.title)],
    spaces: [
      for (final s in store.spaces)
        if ((s['name'] as String? ?? '').trim().isNotEmpty)
          clip(s['name'] as String),
    ],
    categories: [
      for (final c in store.categories)
        if (c['locked'] != true &&
            (c['name'] as String? ?? '').trim().isNotEmpty)
          clip(c['name'] as String),
    ],
  );
}

const _weekdays = [
  'Monday',
  'Tuesday',
  'Wednesday',
  'Thursday',
  'Friday',
  'Saturday',
  'Sunday',
];

/// Las instrucciones: las mismas del modelo local más lo que hay en la app.
String geminiSystemPrompt(
  ({List<String> lists, List<String> spaces, List<String> categories}) ctx,
  DateTime today,
) {
  String quoted(List<String> l) => l.isEmpty
      ? '(none)'
      : l.map((e) => '"${e.replaceAll('"', "'")}"').join(', ');
  return '''
$aiSystemPrompt
The app has these note types: free notes, lists (checklists), tasks (to-do with a deadline),
calendar events, tables, images, payments and widgets. You can only create lists, tasks, events,
tables and notes, add items to a list, or search.

What already exists in the app (titles only):
- Lists: ${quoted(ctx.lists)}
- Spaces: ${quoted(ctx.spaces)}
- Categories: ${quoted(ctx.categories)}

Lists: if the sentence fits a list that already exists, use add_to_list with that EXACT title in
"list" (things to buy go to the existing shopping list if there is one, e.g. "Spesa", "Compra",
"Supermercato"). Use new_list only when the user asks to create a new list.
Today is ${_weekdays[today.weekday - 1]} ${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}.
''';
}

/// El esquema de la respuesta en el formato de Gemini (`responseJsonSchema`):
/// el del modelo local sin `pattern` ni `maxLength`, que Gemini no admite en
/// todos los modelos.
Map<String, Object?> get geminiResponseSchema {
  final props = (aiIntentSchema['properties'] as Map).map((k, v) {
    final m = Map<String, Object?>.from(v as Map)
      ..remove('pattern')
      ..remove('maxLength');
    if (m['items'] is Map) {
      m['items'] = Map<String, Object?>.from(m['items'] as Map)
        ..remove('maxLength');
    }
    return MapEntry(k as String, m);
  });
  return {
    'type': 'object',
    'properties': props,
    'required': aiIntentSchema['required'],
  };
}

/// El cuerpo de `generateContent`.
Map<String, Object?> geminiRequest({
  required String model,
  required String system,
  required String text,
}) => {
  'systemInstruction': {
    'parts': [
      {'text': system},
    ],
  },
  'contents': [
    {
      'role': 'user',
      'parts': [
        {'text': text},
      ],
    },
  ],
  'generationConfig': {
    'temperature': 0,
    'maxOutputTokens': 256,
    'responseMimeType': 'application/json',
    'responseJsonSchema': geminiResponseSchema,
    // Los 3.x «piensan» si no se les dice, y eso se paga como salida.
    if (!model.startsWith('gemini-2.'))
      'thinkingConfig': {'thinkingLevel': 'minimal'},
  },
};

/// Tokens de una respuesta (`usageMetadata`): entrada y salida (la salida
/// incluye lo que el modelo «pensó», que también se cobra).
({int input, int output}) geminiUsage(Map<String, Object?> response) {
  final u = response['usageMetadata'];
  if (u is! Map) return (input: 0, output: 0);
  int n(String k) => (u[k] as num?)?.toInt() ?? 0;
  return (
    input: n('promptTokenCount'),
    output: n('candidatesTokenCount') + n('thoughtsTokenCount'),
  );
}

/// El texto de la respuesta (el JSON), o `null`.
String? geminiText(Map<String, Object?> response) {
  final c = response['candidates'];
  if (c is! List || c.isEmpty) return null;
  final parts = ((c.first as Map)['content'] as Map?)?['parts'];
  if (parts is! List) return null;
  final t = parts
      .whereType<Map>()
      .where((p) => p['thought'] != true)
      .map((p) => p['text'])
      .whereType<String>()
      .join();
  return t.trim().isEmpty ? null : t;
}
