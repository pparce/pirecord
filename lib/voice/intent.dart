import '../data/notes.dart';
import '../data/store.dart';

/// Lo que se ha entendido de una frase dicha. Se muestra antes de aplicarlo
/// ("AZIONE CAPITA") y solo se aplica al confirmar.
sealed class VoiceAction {
  const VoiceAction();

  String get title;
  String get detail;
}

class AddToList extends VoiceAction {
  const AddToList(this.listName, this.items);
  final String listName;
  final List<String> items;

  @override
  String get title =>
      'Aggiungi ${items.length} ${items.length == 1 ? 'elemento' : 'elementi'} a «${_cap(listName)}»';
  @override
  String get detail => items.map(_cap).join(' · ');
}

class NewList extends VoiceAction {
  const NewList(this.name, this.items);
  final String name;
  final List<String> items;

  @override
  String get title => 'Nuova lista «${_cap(name)}»';
  @override
  String get detail => items.isEmpty ? 'Vuota' : items.map(_cap).join(' · ');
}

class NewTask extends VoiceAction {
  const NewTask(this.text, {this.due, this.priority = 1});
  final String text;
  final String? due; // aaaa-mm-dd
  final int priority;

  @override
  String get title => 'Nuovo task';
  @override
  String get detail => [
    _cap(text),
    if (due != null) 'scadenza $due',
    if (priority == 2) 'priorità alta',
  ].join(' · ');
}

/// Una cita en el calendario: [day] «aaaa-mm-dd» y [time] «hh:mm» (o `null`,
/// todo el día). Dura una hora; luego se cambia en el evento.
class NewEvent extends VoiceAction {
  const NewEvent(this.text, {required this.day, this.time});
  final String text;
  final String day;
  final String? time;

  @override
  String get title => 'Nuovo evento';
  @override
  String get detail => [_cap(text), day, time ?? 'tutto il giorno'].join(' · ');
}

class SearchFor extends VoiceAction {
  const SearchFor(this.query);
  final String query;

  @override
  String get title => 'Cerca «$query»';
  @override
  String get detail => 'In tutte le note';
}

class AddTable extends VoiceAction {
  const AddTable();
  @override
  String get title => 'Aggiungi una tabella';
  @override
  String get detail => 'Nuova nota con tabella 3 × 3';
}

class NewNote extends VoiceAction {
  const NewNote(this.text);
  final String text;

  @override
  String get title => 'Nuova nota';
  @override
  String get detail => _cap(text);
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// Interpreta una frase (italiano, y lo básico en español). Reglas simples y
/// previsibles: si nada encaja, se guarda como nota.
VoiceAction parseIntent(String input, {DateTime? today}) =>
    matchIntent(input, today: today) ?? NewNote(_clean(input));

String _clean(String input) =>
    input.trim().replaceAll(RegExp(r'[.!?]+$'), '').trim();

/// Como [parseIntent], pero devuelve `null` si ninguna regla encaja (en lugar de
/// guardarlo como nota): es cuando se le pregunta al modelo local, si lo hay.
VoiceAction? matchIntent(String input, {DateTime? today}) {
  final text = _clean(input);
  final t = text.toLowerCase();
  final now = today ?? DateTime.now();

  if (RegExp(
    r'^(aggiungi|crea|inserisci|añade|agrega|crea)\s+(una\s+)?(tabella|tabla)\b',
  ).hasMatch(t)) {
    return const AddTable();
  }

  final search = RegExp(
    r'^(cerca|trova|busca|buscar)\s+(le\s+|las\s+)?(?:(note|nota|notas)\s+)?(?:(su|di|sobre|de)\s+)?(.+)$',
  ).firstMatch(t);
  if (search != null) return SearchFor(search.group(5)!.trim());

  final newList = RegExp(
    r'^(nuova lista|crea (una )?lista|nueva lista|crea (una )?lista)\s+(.+?)(\s*(?:con|:)\s*(.+))?$',
  ).firstMatch(t);
  if (newList != null) {
    final name = newList
        .group(4)!
        .replaceFirst(RegExp(r'^(della|del|di|de la|de)\s+'), '');
    return NewList(name.trim(), _items(newList.group(6) ?? ''));
  }

  final add = RegExp(
    r'^(aggiungi|metti|añade|agrega|pon)\s+(.+?)\s+(?:a la|en la|alla|nella|alle|nelle|al|nel|a|in|en)\s+'
    r'(?:(?:mia\s+)?lista\s+(?:della|delle|del|dei|di|de la|de los|de)?\s*)?(.+)$',
  ).firstMatch(t);
  if (add != null) {
    return AddToList(add.group(3)!.trim(), _items(add.group(2)!));
  }

  // «È finito il pane», «mancano le uova», «se acabó la leche», «compra latte e
  // pane»…: a la lista de la compra.
  final shopping = _shopping(t);
  if (shopping != null) return shopping;

  final task = RegExp(
    r'^(nuovo task|nuova attività|nuovo compito|ricordami di|ricorda di|da fare|nueva tarea|recuérdame|recordarme)\s*(?:per\s+|para\s+)?(.*)$',
  ).firstMatch(t);
  if (task != null) {
    var rest = task.group(2)!.trim();
    String? due;
    int dayOffset(String w) => switch (w) {
      'oggi' || 'hoy' => 0,
      'domani' || 'mañana' => 1,
      'dopodomani' || 'pasado mañana' => 2,
      _ => -1,
    };
    final dueWord = RegExp(
      r'\b(oggi|domani|dopodomani|hoy|pasado mañana|mañana)\b',
    ).firstMatch(rest);
    if (dueWord != null) {
      final d = DateTime(
        now.year,
        now.month,
        now.day + dayOffset(dueWord.group(1)!),
      );
      due =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-'
          '${d.day.toString().padLeft(2, '0')}';
      rest = rest.replaceFirst(dueWord.group(0)!, '').trim();
    }
    var priority = 1;
    final urgent = RegExp(
      r'\b(urgente|priorità alta|alta priorità|prioridad alta)\b',
    );
    if (urgent.hasMatch(rest)) {
      priority = 2;
      rest = rest.replaceAll(urgent, '').trim();
    }
    rest = rest.replaceFirst(RegExp(r'^[:,]\s*'), '').trim();
    return NewTask(rest.isEmpty ? text : rest, due: due, priority: priority);
  }

  final note = RegExp(
    r'^(nuova nota|annota|nueva nota|apunta|nota)\s*:?\s*(.+)$',
  ).firstMatch(t);
  if (note != null) {
    return NewNote(text.substring(text.length - note.group(2)!.length));
  }

  return null;
}

/// La lista a la que va lo que se acaba o hay que comprar.
const shoppingList = 'spesa';

AddToList? _shopping(String t) {
  // Lo que falta va delante: «è finito il pane», «se acabó la leche».
  final before = RegExp(
    r"^(?:(?:ho|abbiamo)\s+)?(?:è|e|sono)\s+finit[oaie]\s+(?:anche\s+)?(.+)$|"
    r"^non\s+(?:c'è|ce)\s+più\s+(.+)$|"
    r"^non\s+ci\s+sono\s+più\s+(.+)$|"
    r'^(?:manca|mancano|finito|finita|finiti|finite)\s+(.+)$|'
    r'^(?:compra|comprare|prendi|prendere|bisogna comprare|devo comprare|'
    r'dobbiamo comprare|da comprare)\s+(.+)$|'
    r'^(?:se\s+(?:ha|han)\s+acabado|se\s+acab(?:ó|o|aron)|se\s+terminó|se\s+terminaron)\s+(.+)$|'
    r'^no\s+(?:queda|quedan|hay)(?:\s+más)?\s+(.+)$|'
    r'^(?:falta|faltan|compra|comprar|compre|hay que comprar|tengo que comprar|'
    r'tenemos que comprar)\s+(.+)$',
  ).firstMatch(t);
  // O detrás: «il pane è finito», «la leche se acabó».
  final after = RegExp(
    r'^(.+?)\s+(?:è|sono)\s+finit[oaie]$|^(.+?)\s+(?:è|sono)\s+(?:terminat[oaie])$|'
    r'^(.+?)\s+(?:se\s+(?:ha|han)\s+acabado|se\s+acab(?:ó|o|aron)|se\s+terminó|se\s+terminaron)$',
  ).firstMatch(t);
  final m = before ?? after;
  if (m == null) return null;
  final what = [for (var i = 1; i <= m.groupCount; i++) m.group(i)]
      .firstWhere((g) => g != null)!;
  final items = _items(
    what.replaceFirst(RegExp(r'\s+(?:a casa|en casa)$'), ''),
  );
  return items.isEmpty ? null : AddToList(shoppingList, items);
}

List<String> _items(String s) => s
    .split(RegExp(r',|\s+e\s+|\s+ed\s+|\s+y\s+|\s+poi\s+'))
    .map(
      (e) => e
          .replaceFirst(
            RegExp(
              r'^(il|lo|la|i|gli|le|un|una|uno|del|della|dei|delle|el|los|las|unos|unas)\s+',
            ),
            '',
          )
          .trim(),
    )
    .where((e) => e.isNotEmpty)
    .toList();

/// Aplica una acción al almacén. Devuelve el id del objeto creado o tocado (o `null`
/// si es una búsqueda, que la resuelve la interfaz).
String? applyAction(Store store, VoiceAction a, {String? space}) {
  switch (a) {
    case AddToList(:final listName, :final items):
      final list =
          store.findList(listName) ??
          store.createObj(Kind.lista, title: _cap(listName), space: space);
      store.addCheckItems(store.checklistOf(list), items.map(_cap).toList());
      return list.id;
    case NewList(:final name, :final items):
      final list = store.createObj(Kind.lista, title: _cap(name), space: space);
      store.addCheckItems(store.checklistOf(list), items.map(_cap).toList());
      return list.id;
    case NewTask(:final text, :final due, :final priority):
      return store
          .createObj(
            Kind.task,
            title: _cap(text),
            space: space,
            extra: {'done': false, 'due': ?due, 'priority': priority},
          )
          .id;
    case NewEvent(:final text, :final day, :final time):
      final d = parseLocal(day)!;
      final start = time == null ? d : parseLocal('${day}T$time') ?? d;
      return store
          .createObj(
            Kind.evento,
            title: _cap(text),
            space: space,
            extra: {
              'allDay': time == null,
              'start': formatLocal(start, time: time != null),
              'end': time == null
                  ? formatLocal(start, time: false)
                  : formatLocal(start.add(const Duration(hours: 1))),
              'repeat': Repeat.none,
            },
          )
          .id;
    case AddTable():
      final o = store.createObj(
        Kind.tabella,
        title: 'Nuova tabella',
        space: space,
      );
      store.addBlock(
        o.id,
        BlockKind.table,
        data: {
          'rows': [
            ['', '', ''],
            ['', '', ''],
            ['', '', ''],
          ],
        },
      );
      return o.id;
    case NewNote(:final text):
      final firstLine = text.split(RegExp(r'[.\n]')).first.trim();
      final title = firstLine.length > 48
          ? '${firstLine.substring(0, 45)}…'
          : firstLine;
      final o = store.createObj(Kind.nota, title: _cap(title), space: space);
      if (text.trim() != firstLine) {
        store.addBlock(o.id, BlockKind.text, data: {'text': _cap(text.trim())});
      }
      return o.id;
    case SearchFor():
      return null;
  }
}
