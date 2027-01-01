// Las herramientas que el servidor MCP ofrece a Claude (u otro cliente MCP). Dart
// puro sobre el almacén: lo que se cambia aquí es un cambio normal, que se guarda
// cifrado y se sincroniza con el resto de dispositivos como cualquier otro.
//
// Todo habla el formato de intercambio .pnote (lib/data/exchange.dart).

import 'dart:convert';

import '../data/exchange.dart';
import '../data/notes.dart';
import '../data/record.dart';
import '../data/store.dart';

/// Lo que se le cuenta al cliente al conectarse.
const mcpInstructions = '''
pnote is the user's private, local-first notes app (Italian UI; the user writes in Italian or Spanish).
Data model, in the .pnote exchange format:
- spaces: top-level areas (e.g. "Personale", "Lavoro"). Every note lives in one space.
- categories: optional groups inside the home screen.
- notes: {"kind","title","space","category","pinned","blocks":[…]} ("categories": [names] puts a
  note in several categories) where kind is one of
  nota (free note), lista (checklist), task (to-do: "done","due":"yyyy-mm-dd","priority":1|2),
  evento (calendar event: "start","end" as "yyyy-mm-ddThh:mm" or "yyyy-mm-dd" with "allDay":true,
  "repeat": none|daily|weekdays|weekly|monthly|yearly, "until"), tabella (table note),
  immagine (image note), widget (saved filter: "source" kind, "filters" [{"f","o","v"}], "sort", "view"),
  pagamento (subscription / recurring payment: "amount" number, "currency" "EUR", "start" first payment
  "yyyy-mm-dd", "repeat" monthly|yearly|weekly|none, "until", "active" bool, "autoRenew" bool (charged
  automatically: past dates count as paid), "group" (payment category, e.g. "Software"), "provider",
  "paid" list of manually paid dates "yyyy-mm-dd"). A widget with "source":"pagamento" shows what is left to pay this month and the total.
  abitudine (habit: "days" weekdays it is due, 1=Monday…7=Sunday, "log" list of done dates "yyyy-mm-dd"),
  obiettivo (goal, shown in the Obiettivi tab and not on Home: "deadline" "yyyy-mm-dd", "done" bool,
  "doneAt" "yyyy-mm-dd", "paused" bool; its steps are a checklist block; set "remind" to alert before
  the deadline), diario (old journal page: read only, do not create new ones), notifica (a reminder note),
  progetto (project: "ptype" e.g. Casa|Lavoro|Personale|Lungo termine, "pstatus" idea|attivo|pausa|fatto,
  "deadline" "yyyy-mm-dd"; its steps are a checklist block). Any note can belong to a project:
  "project": "<project note id>".
- Any note can carry a reminder: "remind" "yyyy-mm-ddThh:mm" (the first time; it gives the hour),
  "remindRepeat" none|daily|weekdays|weekly|days|monthly|yearly, and with days "remindDays" [1..7].
- blocks, in order: {"kind":"text","text"}, {"kind":"copy","label","text"} (a field with a copy
  button: IBAN, code, address), {"kind":"checklist","items":[{"text","done"}] or ["a","b"]},
  {"kind":"table","rows":[["h1","h2"],["a","b"]]}, {"kind":"image","image":"<base64>"},
  {"kind":"widget","widget":"<note id>"}.
To set up a project: pnote_create_space, then pnote_create with all its notes in one call.
Write in the language the user uses. Prefer one call with many notes over many calls.
''';

class McpToolError implements Exception {
  McpToolError(this.message);
  final String message;
  @override
  String toString() => message;
}

Map<String, Object?> _tool(
  String name,
  String description,
  Map<String, Object?> properties, {
  List<String> required = const [],
  bool readOnly = false,
}) => {
  'name': name,
  'description': description,
  'inputSchema': {
    'type': 'object',
    'properties': properties,
    'required': required,
  },
  'annotations': {'readOnlyHint': readOnly, 'openWorldHint': false},
};

const _str = {'type': 'string'};
const _strList = {
  'type': 'array',
  'items': {'type': 'string'},
};
const _noteList = {
  'type': 'array',
  'description': 'Notes in .pnote format (see server instructions).',
  'items': {'type': 'object'},
};

class McpTools {
  McpTools(this.store);
  final Store store;

  List<Map<String, Object?>> get list => [
    _tool(
      'pnote_overview',
      'Spaces, categories and a list of notes (id, kind, title, space, '
          'category, due/start). Filter by space name, kind or text.',
      {
        'space': {..._str, 'description': 'Space name or id.'},
        'kind': {..._str, 'enum': Kind.all},
        'query': {..._str, 'description': 'Text the note must contain.'},
        'limit': {'type': 'integer', 'default': 200},
      },
      readOnly: true,
    ),
    _tool(
      'pnote_read',
      'Full notes with their blocks, in .pnote format. Images are replaced by '
          'a size placeholder unless include_images is true.',
      {
        'ids': _strList,
        'include_images': {'type': 'boolean'},
      },
      required: ['ids'],
      readOnly: true,
    ),
    _tool(
      'pnote_create_space',
      'Create a space (or return the existing one with that name).',
      {'name': _str},
      required: ['name'],
    ),
    _tool(
      'pnote_create',
      'Create notes (any kind, with blocks) in one go: e.g. the whole initial '
          'structure of a project. Returns the new ids.',
      {
        'notes': _noteList,
        'space': {
          ..._str,
          'description':
              'Space name or id for all of them; created if the name is new.',
        },
      },
      required: ['notes'],
    ),
    _tool(
      'pnote_update',
      'Change a note. "fields" sets note fields (title, done, due, priority, '
          'start, end, allDay, repeat, until, pinned, kind) plus "space" and '
          '"category" by name (or "categories": a list of names, since a '
          'note can be in several). "blocks" replaces all its blocks; '
          '"append_blocks" adds at the end.',
      {
        'id': _str,
        'fields': {'type': 'object'},
        'blocks': {
          'type': 'array',
          'items': {'type': 'object'},
        },
        'append_blocks': {
          'type': 'array',
          'items': {'type': 'object'},
        },
      },
      required: ['id'],
    ),
    _tool(
      'pnote_add_to_list',
      'Add items to a checklist note by its title (created if missing).',
      {
        'list': _str,
        'items': _strList,
        'space': {..._str, 'description': 'Space for a new list.'},
      },
      required: ['list', 'items'],
    ),
    _tool(
      'pnote_delete',
      'Delete notes. The deletion syncs to every device of the user: ask '
          'them first.',
      {'ids': _strList},
      required: ['ids'],
    ),
    _tool(
      'pnote_duplicate',
      'Copy notes, or a whole space, with their blocks. To copy a space give '
          '"from_space"; the copy goes to "to_space" (created if new).',
      {
        'ids': _strList,
        'from_space': {..._str, 'description': 'Space name or id to copy.'},
        'to_space': {..._str, 'description': 'Destination space name or id.'},
      },
    ),
    _tool(
      'pnote_export',
      'Export in .pnote format: everything, one space, or some notes.',
      {
        'space': {..._str, 'description': 'Space name or id.'},
        'ids': _strList,
      },
      readOnly: true,
    ),
    _tool(
      'pnote_import',
      'Import a .pnote document (an object with "format":"pnote", '
          '"version":1, "notes":[…], optionally "spaces" and "categories"). '
          'By default everything comes in as a copy; with replace=true, notes '
          'whose id exists are overwritten (to write back transformed data).',
      {
        'data': {'type': 'object'},
        'replace': {'type': 'boolean'},
        'space': {..._str, 'description': 'Put every note in this space.'},
      },
      required: ['data'],
    ),
  ];

  /// Ejecuta una herramienta; devuelve lo que se manda como texto (JSON).
  Object? call(String name, Map<String, Object?> args) => switch (name) {
    'pnote_overview' => _overview(args),
    'pnote_read' => _read(args),
    'pnote_create_space' => {'id': _space(_need(args, 'name'), create: true)},
    'pnote_create' => _create(args),
    'pnote_update' => _update(args),
    'pnote_add_to_list' => _addToList(args),
    'pnote_delete' => {'deleted': store.deleteObjs(_ids(args))},
    'pnote_duplicate' => _duplicate(args),
    'pnote_export' => exportPnote(
      store,
      space: args['space'] is String ? _space(args['space'] as String) : null,
      ids: args['ids'] is List ? _ids(args) : null,
    ),
    'pnote_import' => _import(args),
    _ => throw McpToolError('Unknown tool: $name'),
  };

  // ---------------------------------------------------------------- ayudas

  String _need(Map<String, Object?> a, String k) {
    final v = a[k];
    if (v is! String || v.trim().isEmpty) {
      throw McpToolError('"$k" is required.');
    }
    return v.trim();
  }

  List<String> _ids(Map<String, Object?> a) => [
    for (final v in (a['ids'] as List?) ?? const [])
      if (v is String) v,
  ];

  /// Un espacio por id o por nombre (sin distinguir mayúsculas). Con [create],
  /// si no existe se crea.
  String _space(String nameOrId, {bool create = false}) {
    final r = store.get(nameOrId);
    if (r != null && !r.deleted && r.type == 'space') return r.id;
    final key = nameOrId.trim().toLowerCase();
    for (final s in store.spaces) {
      if ((s['name'] as String? ?? '').trim().toLowerCase() == key) return s.id;
    }
    if (!create) throw McpToolError('No space named "$nameOrId".');
    final id = newSpaceIdFor(store);
    store.put(id, {'type': 'space', 'name': nameOrId.trim()});
    return id;
  }

  String? _category(String name) {
    if (name.trim().isEmpty) return null;
    final key = name.trim().toLowerCase();
    for (final c in store.categories) {
      if ((c['name'] as String? ?? '').trim().toLowerCase() == key) return c.id;
    }
    return store.createCategory(name);
  }

  Map<String, Object?> _brief(Obj o) => {
    'id': o.id,
    'kind': o.kind,
    'title': o.title,
    'space': store.spaceName(o.space),
    if (store.liveCategory(o) case final c?) 'category': store.categoryName(c),
    if (store.liveCategories(o) case final cs when cs.length > 1)
      'categories': [for (final c in cs) store.categoryName(c)],
    if (o.pinned) 'pinned': true,
    if (o.kind == Kind.task) ...{'done': o.done, 'due': ?o.due},
    if (o.kind == Kind.evento) 'start': o.rec['start'],
  };

  // ---------------------------------------------------------- herramientas

  Map<String, Object?> _overview(Map<String, Object?> a) {
    final space = a['space'] is String ? _space(a['space'] as String) : null;
    final kind = a['kind'] as String?;
    final q = (a['query'] as String? ?? '').trim().toLowerCase();
    final limit = (a['limit'] as num?)?.toInt() ?? 200;
    final notes =
        store.objects
            .where((o) => space == null || o.space == space)
            .where((o) => kind == null || o.kind == kind)
            .where((o) => q.isEmpty || store.searchText(o).contains(q))
            .toList()
          ..sort(Notes.compareObjs);
    return {
      'spaces': [
        for (final s in store.spaces)
          {
            'id': s.id,
            'name': s['name'],
            'notes': store.objects.where((o) => o.space == s.id).length,
          },
      ],
      'categories': [
        for (final c in store.categories) {'id': c.id, 'name': c['name']},
      ],
      'total': notes.length,
      'notes': [for (final o in notes.take(limit)) _brief(o)],
    };
  }

  Map<String, Object?> _read(Map<String, Object?> a) {
    final images = a['include_images'] == true;
    final out = <Object?>[];
    final missing = <String>[];
    for (final id in _ids(a)) {
      final o = store.obj(id);
      if (o == null) {
        missing.add(id);
        continue;
      }
      final n = noteToJson(store, o);
      if (!images) {
        for (final b in n['blocks']! as List) {
          final m = b as Map<String, Object?>;
          if (m['image'] case final String img) {
            m['image'] = '<image, ${(img.length * 3 / 4 / 1024).round()} KB>';
          }
          if (m['audio'] case final String a) {
            m['audio'] = '<audio, ${(a.length * 3 / 4 / 1024).round()} KB>';
          }
        }
      }
      out.add(n);
    }
    return {'notes': out, if (missing.isNotEmpty) 'not_found': missing};
  }

  Map<String, Object?> _create(Map<String, Object?> a) {
    final notes = a['notes'];
    if (notes is! List || notes.isEmpty) {
      throw McpToolError('"notes" must be a non-empty array.');
    }
    final space = a['space'] is String
        ? _space(a['space'] as String, create: true)
        : null;
    // Categorías por nombre: el formato las pide por id de «categories».
    final cats = <Map<String, Object?>>[];
    final fixed = [
      for (final (i, n) in notes.indexed)
        if (n is Map)
          {
            ...n.cast<String, Object?>(),
            'id': n['id'] ?? 'n$i',
            if (n['category'] is String)
              'category': () {
                final name = n['category'] as String;
                cats.add({'id': 'c:$name', 'name': name});
                return 'c:$name';
              }(),
            if (n['categories'] is List)
              'categories': [
                for (final name
                    in (n['categories'] as List).whereType<String>())
                  () {
                    cats.add({'id': 'c:$name', 'name': name});
                    return 'c:$name';
                  }(),
              ],
            if (space == null && n['space'] is String)
              'space': _space(n['space'] as String, create: true),
          },
    ];
    final r = importPnote(store, {
      'format': pnoteFormat,
      'version': pnoteVersion,
      'categories': cats,
      'notes': fixed,
    }, intoSpace: space);
    return {
      'created': [
        for (final n in fixed)
          {'id': r.noteIds[n['id']], 'title': n['title'] ?? ''},
      ],
    };
  }

  Map<String, Object?> _update(Map<String, Object?> a) {
    final id = _need(a, 'id');
    final o = store.obj(id);
    if (o == null) throw McpToolError('No note with id "$id".');
    final fields = (a['fields'] as Map?)?.cast<String, Object?>() ?? const {};
    final values = <String, Object?>{};
    for (final e in fields.entries) {
      switch (e.key) {
        case 'id' || 'type' || 'order' || 'deleted' || 'parent' || 'blocks':
          continue;
        case 'space':
          values['space'] = _space('${e.value}', create: true);
        case 'category':
          final c = _category('${e.value ?? ''}');
          values['cats'] = [?c];
          values['cat'] = c ?? '';
        case 'categories':
          final cs = [
            for (final name in (e.value is List ? e.value as List : const []))
              ?_category('$name'),
          ];
          values['cats'] = cs;
          values['cat'] = cs.isEmpty ? '' : cs.first;
        case 'kind':
          if (!Kind.all.contains(e.value)) {
            throw McpToolError('kind must be one of ${Kind.all.join(', ')}.');
          }
          values['kind'] = e.value;
        default:
          values[e.key] = e.value;
      }
    }
    if (values.isNotEmpty) store.updateObj(id, values);
    if (a['blocks'] is List) {
      for (final b in store.blocksOf(id)) {
        store.delete(b.id);
      }
    }
    for (final key in ['blocks', 'append_blocks']) {
      for (final b in (a[key] as List?) ?? const []) {
        if (b is Map) addBlockFromJson(store, id, b.cast<String, Object?>());
      }
    }
    return noteToJson(store, store.obj(id)!);
  }

  Map<String, Object?> _addToList(Map<String, Object?> a) {
    final name = _need(a, 'list');
    final items = [
      for (final i in (a['items'] as List?) ?? const [])
        if (i is String && i.trim().isNotEmpty) i.trim(),
    ];
    var list = store.findList(name);
    list ??= store.createObj(
      Kind.lista,
      title: name,
      space: a['space'] is String
          ? _space(a['space'] as String, create: true)
          : null,
    );
    store.addCheckItems(store.checklistOf(list), items);
    return {'id': list.id, 'title': list.title, 'added': items.length};
  }

  Map<String, Object?> _duplicate(Map<String, Object?> a) {
    final to = a['to_space'] is String
        ? _space(a['to_space'] as String, create: true)
        : null;
    final ids = a['from_space'] is String
        ? [
            for (final o in store.objects)
              if (o.space == _space(a['from_space'] as String)) o.id,
          ]
        : _ids(a);
    if (ids.isEmpty) throw McpToolError('Nothing to copy.');
    final map = duplicateNotes(store, ids, intoSpace: to);
    return {'copied': map};
  }

  Map<String, Object?> _import(Map<String, Object?> a) {
    var data = a['data'];
    if (data is String) data = jsonDecode(data);
    if (data is! Map) throw McpToolError('"data" must be a .pnote object.');
    try {
      return importPnote(
        store,
        data.cast<String, Object?>(),
        replace: a['replace'] == true,
        intoSpace: a['space'] is String
            ? _space(a['space'] as String, create: true)
            : null,
      ).toJson();
    } on PnoteFormatException catch (e) {
      throw McpToolError(e.message);
    }
  }
}

/// Un id de espacio nuevo, con el mismo prefijo que los de la app.
String newSpaceIdFor(Store store) => 'space-${newId()}';
