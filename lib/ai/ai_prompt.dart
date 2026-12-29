// Sin dependencias de Flutter: lo usa también la evaluación de tool/ai_eval.

/// Lo que el modelo local tiene que devolver: un JSON con este esquema y nada más.
/// La generación va restringida a él (gramática de llama.cpp), así que siempre llega
/// un JSON válido; lo que sí puede fallar es el contenido, y eso lo revisa
/// `actionFromAiJson` (ai_intent.dart).
const Map<String, dynamic> aiIntentSchema = {
  'type': 'object',
  'properties': {
    'action': {
      'type': 'string',
      'enum': [
        'add_to_list',
        'new_list',
        'new_task',
        'new_event',
        'search',
        'add_table',
        'new_note',
      ],
    },
    'list': {'type': 'string', 'maxLength': 80},
    'items': {
      'type': 'array',
      'items': {'type': 'string', 'maxLength': 80},
      'maxItems': 20,
    },
    'text': {'type': 'string', 'maxLength': 400},
    // El modelo solo dice qué día se nombra (de una lista cerrada); la fecha la
    // calcula [dueFromDay]. Un modelo pequeño copia mal fechas de una tabla.
    'day': {'type': 'string', 'enum': aiDays},
    // «hh:mm» en 24 horas, o "" si no se dice la hora.
    'time': {
      'type': 'string',
      'pattern': r'^(([01][0-9]|2[0-3]):[0-5][0-9])?$',
    },
    'query': {'type': 'string', 'maxLength': 80},
  },
  'required': ['action', 'list', 'items', 'text', 'day', 'time', 'query'],
  'additionalProperties': false,
};

/// Los días que el modelo puede nombrar ("" = ninguno).
const aiDays = [
  '',
  'today',
  'tomorrow',
  'day_after_tomorrow',
  'monday',
  'tuesday',
  'wednesday',
  'thursday',
  'friday',
  'saturday',
  'sunday',
];

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
    '${d.day.toString().padLeft(2, '0')}';

/// La fecha (aaaa-mm-dd) de un día de [aiDays] contando desde [today]. Un día de
/// la semana es el próximo (el «lunes» dicho un lunes es el de la semana que viene).
String? dueFromDay(String day, DateTime today) {
  final offset = switch (day) {
    'today' => 0,
    'tomorrow' => 1,
    'day_after_tomorrow' => 2,
    _ => () {
      final i = aiDays.indexOf(day) - 3; // monday = 1 … sunday = 7
      if (i < 1 || i > 7) return null;
      final diff = (i - today.weekday) % 7;
      return diff == 0 ? 7 : diff;
    }(),
  };
  if (offset == null) return null;
  return _iso(DateTime(today.year, today.month, today.day + offset));
}

/// El día nombrado en la frase, buscado con palabras exactas: es más fiable que el
/// modelo, que a veces confunde los días. `''` si no hay ninguno.
String dayInText(String text) {
  final t = text.toLowerCase();
  const words = {
    r'dopodomani|pasado mañana': 'day_after_tomorrow',
    r'oggi|hoy': 'today',
    r'domani|mañana': 'tomorrow',
    r'luned[iì]|lunes': 'monday',
    r'marted[iì]|martes': 'tuesday',
    r'mercoled[iì]|mi[eé]rcoles': 'wednesday',
    r'gioved[iì]|jueves': 'thursday',
    r'venerd[iì]|viernes': 'friday',
    r'sabato|s[aá]bado': 'saturday',
    r'domenica|domingo': 'sunday',
  };
  for (final e in words.entries) {
    if (RegExp(
      '(?<![\\p{L}])(${e.key})(?![\\p{L}])',
      unicode: true,
    ).hasMatch(t)) {
      return e.value;
    }
  }
  return '';
}

const _hourWords = {
  'una': 1,
  'uno': 1,
  'due': 2,
  'dos': 2,
  'tre': 3,
  'tres': 3,
  'quattro': 4,
  'cuatro': 4,
  'cinque': 5,
  'cinco': 5,
  'sei': 6,
  'seis': 6,
  'sette': 7,
  'siete': 7,
  'otto': 8,
  'ocho': 8,
  'nove': 9,
  'nueve': 9,
  'dieci': 10,
  'diez': 10,
  'undici': 11,
  'once': 11,
  'dodici': 12,
  'doce': 12,
};

/// La hora dicha («alle 21», «a las 9:30», «alle tre e mezza», «a las once y
/// cuarto»), «hh:mm» tal cual se dijo (sin decidir mañana o tarde), o `null`.
String? timeInText(String text) {
  final m = RegExp(
    "(?:alle|all['’]|ore|a las|a la|las)\\s*"
    "(\\d{1,2}|${_hourWords.keys.join('|')})"
    "(?:[:.](\\d{2}))?"
    "(?:\\s+(?:e|y)\\s+(mezz[ao]|media|un quarto|cuarto))?"
    r"(?![\p{L}\d])",
    unicode: true,
  ).firstMatch(text.toLowerCase());
  if (m == null) return null;
  final h = int.tryParse(m.group(1)!) ?? _hourWords[m.group(1)!]!;
  var min = int.parse(m.group(2) ?? '0');
  if (m.group(3) != null) min = m.group(3)!.contains('quart') ? 15 : 30;
  if (h > 23 || min > 59) return null;
  return '${h.toString().padLeft(2, '0')}:${min.toString().padLeft(2, '0')}';
}

/// Momentos del día sin cifra que sí fijan una hora («a mezzogiorno», «a primera
/// hora»): ahí vale la que diga el modelo.
final _vagueHour = RegExp(
  r'mezzogiorno|mezzanotte|mediod[ií]a|medianoche|primera hora|prima mattina|'
  r'di mattina presto',
);

/// La hora de una cita. Solo si se dice (el modelo se inventa una si no): la
/// dicha manda, y el modelo solo decide mañana o tarde («cena a las nueve» →
/// 21:00). Si no, de 1 a 7 (o con «cena», «stasera»…) se entiende por la tarde.
String? eventTime(String original, String modelTime) {
  final said = timeInText(original);
  final guessed = RegExp(r'^\d{2}:\d{2}$').hasMatch(modelTime)
      ? modelTime
      : null;
  if (said == null) {
    return _vagueHour.hasMatch(original.toLowerCase()) ? guessed : null;
  }
  int h(String t) => int.parse(t.substring(0, 2));
  String plus12(String t) =>
      '${(h(t) + 12).toString().padLeft(2, '0')}${t.substring(2)}';
  final evening = RegExp(
    r'cena|cenare|cenar|ceno|stasera|esta noche|de la noche|di sera|aperitivo',
  ).hasMatch(original.toLowerCase());
  // Por la noche manda la frase, aunque el modelo diga las 9 de la mañana.
  if (evening && h(said) >= 1 && h(said) < 12) return plus12(said);
  if (guessed != null &&
      h(said) % 12 == h(guessed) % 12 &&
      said.substring(3) == guessed.substring(3)) {
    return guessed;
  }
  if (h(said) >= 1 && h(said) <= 7) return plus12(said);
  return said;
}

/// Urgente si se dice: no se le deja decidir al modelo, que lo marca de más.
bool urgentInText(String text) => RegExp(
  r'\b(urgente|urgenti|importante|priorit[aà] alta|alta priorit[aà]|prioridad alta)\b',
).hasMatch(text.toLowerCase());

/// Instrucciones para el modelo, en inglés (lo siguen mejor), con ejemplos en
/// italiano y español variados para no sesgarlo hacia uno.
const aiSystemPrompt = '''
You read one spoken sentence for a personal notes app and decide what the user WANTS, then answer in JSON.
The user speaks Italian or Spanish. Judge the meaning, not keywords.
Write text values in the SAME language as the sentence (Spanish stays Spanish, Italian stays Italian),
short, without command words like "ricordami", "apunta", "cerca", "devo".

Pick ONE action by intent:
- add_to_list: the user needs to BUY or get something, or something has RUN OUT at home
  ("è finito il pane", "se acabó la leche", "mancano le uova", "non c'è più caffè", "compra latte",
  "necesito pilas"). "list" = "spesa" for groceries and household things, or the list the user names.
  "items" = only the things, without articles.
- new_list: the user asks to CREATE a list. "list" = its name, "items" = every item mentioned.
- new_event: an appointment or event that HAPPENS at a moment, for the calendar: meetings, dinners,
  doctor, dentist, parties, birthdays, flights, classes. "text" = what and with whom
  ("cena con Marta"), "day" = the day, "time" = the hour in 24h "hh:mm" if said
  (dinners and evenings are pm: "cena a las nueve" = "21:00"). If no hour is said, "time" = "".
- new_task: something the user must DO (call someone, pay, send, buy a gift, fix), even if it is
  about a doctor or a bank: calling the dentist is a task, going to the dentist is an event.
  "text" = the task, "day" = the deadline if named.
- search: the user looks for something already written, or asks a question about their notes
  ("dove ho scritto…", "cosa avevo annotato…", "busca…"). "query" = only the topic, 1-4 words.
- add_table: the user wants a table.
- new_note: everything else: ideas, thoughts, facts, things that happened, diary.
  "text" = the content. Finishing a book or a job is a note, not shopping.

"day": the day named, else "". oggi/hoy = today, domani/mañana = tomorrow,
dopodomani/pasado mañana = day_after_tomorrow, lunedì/lunes = monday, martedì/martes = tuesday,
mercoledì/miércoles = wednesday, giovedì/jueves = thursday, venerdì/viernes = friday,
sabato/sábado = saturday, domenica/domingo = sunday.
Unused fields: "" for strings, [] for items.

Examples:
"è finito il pane" -> {"action":"add_to_list","list":"spesa","items":["pane"],"text":"","day":"","time":"","query":""}
"se nos ha acabado el aceite y el café" -> {"action":"add_to_list","list":"spesa","items":["aceite","café"],"text":"","day":"","time":"","query":""}
"tengo que renovar el pasaporte el martes" -> {"action":"new_task","list":"","items":[],"text":"renovar el pasaporte","day":"tuesday","time":"","query":""}
"giovedì alle 10 ho il dentista" -> {"action":"new_event","list":"","items":[],"text":"dentista","day":"thursday","time":"10:00","query":""}
"el jueves ceno con Ana a las nueve" -> {"action":"new_event","list":"","items":[],"text":"cena con Ana","day":"thursday","time":"21:00","query":""}
"domani devo chiamare l'avvocato" -> {"action":"new_task","list":"","items":[],"text":"chiamare l'avvocato","day":"tomorrow","time":"","query":""}
"el sábado cumpleaños de mi madre" -> {"action":"new_event","list":"","items":[],"text":"cumpleaños de mi madre","day":"saturday","time":"","query":""}
"lista de la mudanza con cajas, cinta y rotulador" -> {"action":"new_list","list":"mudanza","items":["cajas","cinta","rotulador"],"text":"","day":"","time":"","query":""}
"dove ho scritto la ricetta del tiramisù" -> {"action":"search","list":"","items":[],"text":"","day":"","time":"","query":"ricetta tiramisù"}
"ho finito di leggere il libro di Calvino, bellissimo" -> {"action":"new_note","list":"","items":[],"text":"ho finito di leggere il libro di Calvino, bellissimo","day":"","time":"","query":""}
''';
