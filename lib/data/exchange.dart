// Formato de intercambio .pnote: un JSON legible (por personas y por una IA) con
// espacios, categorías y notas con sus bloques. Sirve para exportar e importar,
// para copiar notas o espacios enteros, para transformar los datos fuera de la app
// y es lo que habla el servidor MCP.
//
// {
//   "format": "pnote", "version": 1, "exportedAt": "2026-12-12T11:42:00",
//   "spaces":     [{"id": "…", "name": "Lavoro"}],
//   "categories": [{"id": "…", "name": "Idee"}],
//   "notes": [{
//     "id": "…", "kind": "nota|lista|task|tabella|immagine|widget|evento|abitudine|obiettivo|…",
//     "title": "…", "space": "<id de spaces>", "category": "<id de categories>",
//     "pinned": false, "created": "2026-12-12T11:42:00",
//     // task:   "done", "due": "aaaa-mm-dd", "priority": 1|2
//     // evento: "start", "end" («aaaa-mm-ddThh:mm» o «aaaa-mm-dd»), "allDay",
//     //         "repeat": none|daily|weekdays|weekly|monthly|yearly, "until"
//     // abitudine: "days" [1..7] (1 = lunedì), "log" ["aaaa-mm-dd", …]
//     // obiettivo: "deadline" "aaaa-mm-dd", "done", "doneAt", "paused"
//     // progetto: "ptype", "pstatus" idea|attivo|pausa|fatto, "deadline" "aaaa-mm-dd"
//     // cualquiera: "project" (id del progetto al que pertenece)
//     // cualquiera: "remind" «aaaa-mm-ddThh:mm», "remindRepeat"
//     //         none|daily|weekdays|weekly|days|monthly|yearly, "remindDays" [1..7]
//     "blocks": [
//       {"kind": "text", "text": "…"},
//       {"kind": "copy", "label": "IBAN", "text": "…"},
//       {"kind": "checklist", "items": [{"text": "pane", "done": false}]},
//       {"kind": "table", "rows": [["a", "b"], ["1", "2"]]},
//       {"kind": "image", "image": "<base64>"},
//       {"kind": "widget", "widget": "<id de una nota widget>"}
//     ]
//   }]
// }
//
// Lo que no se conoce se copia tal cual (campos nuevos de versiones futuras). Lo
// interno de la sincronización (sellos, secuencias, orden fraccionario) no sale: el
// orden es el de la lista.

import 'notes.dart';
import 'record.dart';
import 'store.dart';

const pnoteFormat = 'pnote';
const pnoteVersion = 1;

/// Campos de registro que son de la sincronización o se escriben aparte.
const _internal = {'type', 'order', 'deleted', 'parent'};

String _iso(int millis) =>
    DateTime.fromMillisecondsSinceEpoch(millis)
        .toIso8601String()
        .split('.')
        .first;

int? _millis(Object? v) => switch (v) {
  num n => n.toInt(),
  String s => DateTime.tryParse(s)?.millisecondsSinceEpoch,
  _ => null,
};

/// Los campos de un registro como valores simples.
Map<String, Object?> _values(Rec r) => {
  for (final e in r.fields.entries)
    if (!_internal.contains(e.key)) e.key: e.value.value,
};

// ------------------------------------------------------------------ exportar

/// Una nota con sus bloques, en el formato de intercambio.
Map<String, Object?> noteToJson(Store store, Obj o) {
  final v = _values(o.rec);
  final cats = store.liveCategories(o);
  v.remove('cat');
  v.remove('cats');
  v.remove('pinned');
  return {
    'id': o.id,
    'kind': o.kind,
    'title': o.title,
    'space': o.space,
    if (cats.isNotEmpty) 'category': cats.first,
    if (cats.length > 1) 'categories': cats,
    if (o.pinned) 'pinned': true,
    'created': _iso(o.created),
    for (final e in v.entries)
      if (!const {'kind', 'title', 'space', 'created'}.contains(e.key))
        e.key: e.value,
    'blocks': [for (final b in store.blocksOf(o.id)) _blockToJson(b)],
  };
}

Map<String, Object?> _blockToJson(Block b) {
  final v = _values(b.rec);
  if (b.kind == BlockKind.checklist) {
    v['items'] = [
      for (final i in b.items) {'text': i.text, 'done': i.done},
    ];
  }
  return {'kind': b.kind, ...v..remove('kind')};
}

/// Exporta el almacén (o solo [space], o solo las notas [ids]) en formato .pnote.
/// Las notas van en el orden de la pantalla principal.
Map<String, Object?> exportPnote(
  Store store, {
  String? space,
  Iterable<String>? ids,
}) {
  final only = ids?.toSet();
  final notes =
      store.objects
          .where((o) => space == null || o.space == space)
          .where((o) => only == null || only.contains(o.id))
          .toList()
        ..sort(Notes.compareObjs);
  final usedSpaces = {for (final o in notes) o.space};
  final usedCats = {for (final o in notes) ...store.liveCategories(o)};
  final whole = space == null && only == null;
  return {
    'format': pnoteFormat,
    'version': pnoteVersion,
    'exportedAt': _iso(DateTime.now().millisecondsSinceEpoch),
    'spaces': [
      for (final s in store.spaces)
        if (whole || usedSpaces.contains(s.id))
          {'id': s.id, 'name': s['name'] ?? ''},
    ],
    'categories': [
      for (final c in store.categories)
        if (whole || usedCats.contains(c.id))
          {'id': c.id, 'name': c['name'] ?? ''},
    ],
    'notes': [for (final o in notes) noteToJson(store, o)],
  };
}

// ------------------------------------------------------------------ importar

class PnoteFormatException implements Exception {
  PnoteFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Lo que hizo una importación: ids nuevos de cada nota (id del fichero → id aquí).
class ImportResult {
  ImportResult(this.noteIds, this.spaces, this.categories);
  final Map<String, String> noteIds;
  final int spaces;
  final int categories;

  int get notes => noteIds.length;

  Map<String, Object?> toJson() => {
    'notes': notes,
    'spaces': spaces,
    'categories': categories,
    'ids': noteIds,
  };
}

/// Comprueba que [data] es un .pnote que se sabe leer.
void checkPnote(Map<String, Object?> data) {
  if (data['format'] != pnoteFormat) {
    throw PnoteFormatException(
      'Non è un file .pnote (manca "format": "pnote").',
    );
  }
  final v = (data['version'] as num?)?.toInt() ?? 0;
  if (v < 1 || v > pnoteVersion) {
    throw PnoteFormatException(
      'Versione $v del formato non supportata (al massimo $pnoteVersion).',
    );
  }
  if (data['notes'] is! List) {
    throw PnoteFormatException('Manca la lista "notes".');
  }
}

/// Importa un .pnote. Por defecto todo entra como **copia** (ids nuevos), así que
/// importar dos veces duplica en vez de pisar; los espacios y categorías se
/// reutilizan si ya hay uno con el mismo nombre. Con [intoSpace], todas las notas
/// van a ese espacio. Con [replace], las notas cuyo id ya existe se sobrescriben
/// (para devolver datos transformados fuera de la app).
ImportResult importPnote(
  Store store,
  Map<String, Object?> data, {
  String? intoSpace,
  bool replace = false,
}) {
  checkPnote(data);
  List<Map<String, Object?>> list(String k) => [
    for (final e in (data[k] as List?) ?? const [])
      if (e is Map) e.cast<String, Object?>(),
  ];

  String norm(Object? s) => (s as String? ?? '').trim().toLowerCase();

  // Espacios: por nombre; si no hay, se crea.
  var newSpaces = 0;
  final spaceIds = <String, String>{};
  for (final s in list('spaces')) {
    final id = s['id'] as String? ?? '';
    final name = (s['name'] as String? ?? '').trim();
    if (name.isEmpty) continue;
    final same = store.spaces.where((r) => norm(r['name']) == norm(name));
    if (same.isNotEmpty) {
      spaceIds[id] = same.first.id;
    } else {
      final nid = 'space-${newId()}';
      store.put(nid, {'type': 'space', 'name': name});
      spaceIds[id] = nid;
      newSpaces++;
    }
  }

  // Categorías: igual.
  var newCats = 0;
  final catIds = <String, String>{};
  for (final c in list('categories')) {
    final id = c['id'] as String? ?? '';
    final name = (c['name'] as String? ?? '').trim();
    if (name.isEmpty) continue;
    final same = store.categories.where((r) => norm(r['name']) == norm(name));
    if (same.isNotEmpty) {
      catIds[id] = same.first.id;
    } else {
      catIds[id] = store.createCategory(name);
      newCats++;
    }
  }

  final notes = list('notes');
  // Ids nuevos antes de escribir: un bloque widget puede apuntar a otra nota del
  // mismo fichero.
  final targets = [
    for (final n in notes)
      replace && n['id'] is String && store.obj(n['id'] as String) != null
          ? n['id'] as String
          : newId(),
  ];
  final noteIds = <String, String>{
    for (var i = 0; i < notes.length; i++)
      if (notes[i]['id'] case final String orig) orig: targets[i],
  };

  // Las importadas, arriba y en el orden del fichero.
  String? first;
  for (final o in store.objects) {
    final k = o.order;
    if (k != null && (first == null || k.compareTo(first) < 0)) first = k;
  }
  String? prev;

  for (var i = 0; i < notes.length; i++) {
    final n = notes[i];
    final id = targets[i];
    final existed = store.obj(id) != null;
    final kind = Kind.all.contains(n['kind']) ? n['kind'] as String : Kind.nota;
    final space =
        intoSpace ??
        spaceIds[n['space']] ??
        (store.get(n['space'] as String? ?? '')?.type == 'space'
            ? n['space'] as String
            : defaultSpaceId);
    final values = <String, Object?>{
      for (final e in n.entries)
        if (!_internal.contains(e.key) &&
            !const {
              'id',
              'blocks',
              'category',
              'categories',
              'created',
              'space',
            }.contains(e.key))
          e.key: e.value,
      'type': 'obj',
      'kind': kind,
      'title': (n['title'] as String? ?? '').trim(),
      'space': space,
      ...() {
        // Varias en `categories`; las de antes, una sola en `category`.
        final ids = [
          for (final c
              in n['categories'] is List
                  ? n['categories'] as List
                  : [n['category']])
            ?catIds[c],
        ];
        return {'cats': ids, 'cat': ids.isEmpty ? '' : ids.first};
      }(),
      'created': _millis(n['created']) ?? DateTime.now().millisecondsSinceEpoch,
    };
    if (!existed) {
      final order = orderBetween(prev, first);
      values['order'] = order;
      prev = order;
    }
    store.put(id, values);

    // Bloques: los de antes se sustituyen.
    if (existed) {
      for (final b in store.blocksOf(id)) {
        store.delete(b.id);
      }
    }
    for (final b in (n['blocks'] as List?) ?? const []) {
      if (b is! Map) continue;
      addBlockFromJson(store, id, b.cast<String, Object?>(), noteIds: noteIds);
    }
  }
  return ImportResult(
    {
      for (var i = 0; i < notes.length; i++)
        (notes[i]['id'] as String?) ?? targets[i]: targets[i],
    },
    newSpaces,
    newCats,
  );
}

/// Añade al final de [parent] un bloque en formato de intercambio.
Block addBlockFromJson(
  Store store,
  String parent,
  Map<String, Object?> b, {
  Map<String, String> noteIds = const {},
}) {
  final kind = b['kind'] as String? ?? BlockKind.text;
  final data = <String, Object?>{
    for (final e in b.entries)
      if (!_internal.contains(e.key) && e.key != 'kind' && e.key != 'id')
        e.key: e.value,
  };
  if (kind == BlockKind.checklist) {
    data['items'] = [
      for (final i in (b['items'] as List?) ?? const [])
        if (i is String)
          CheckItem(i).toJson()
        else if (i is Map)
          CheckItem(
            (i['text'] ?? i['t'] ?? '') as String,
            done: i['done'] == true || i['d'] == true,
          ).toJson(),
    ];
  }
  if (kind == BlockKind.table) {
    data['rows'] = [
      for (final r in (b['rows'] as List?) ?? const [])
        if (r is List) [for (final c in r) '${c ?? ''}'],
    ];
  }
  if (kind == BlockKind.widget && data['widget'] is String) {
    data['widget'] = noteIds[data['widget']] ?? data['widget'];
  }
  return store.addBlock(parent, kind, data: data);
}

/// Copia notas (con sus bloques) dentro del mismo almacén; devuelve los ids nuevos.
Map<String, String> duplicateNotes(
  Store store,
  Iterable<String> ids, {
  String? intoSpace,
}) => importPnote(
  store,
  exportPnote(store, ids: ids),
  intoSpace: intoSpace,
).noteIds;
