import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/comments.dart';
import '../data/notes.dart';
import '../data/store.dart';

/// Una alerta que ya salió: la nota, cuándo y si ya se vio.
class InboxEntry {
  InboxEntry({
    required this.id,
    required this.at,
    required this.title,
    this.read = false,
    this.comment,
    this.who = '',
    this.text = '',
    this.reply = false,
  });

  /// La nota que avisó.
  final String id;
  final DateTime at;

  /// El título cuando avisó (por si luego se borra la nota).
  final String title;
  bool read;

  /// Si es un comentario: su id, quién y qué escribió.
  final String? comment;
  final String who;
  final String text;

  /// El comentario es una respuesta.
  final bool reply;

  /// Una por nota y hora (o por comentario): no se apunta dos veces.
  String get key =>
      comment != null ? 'c:$comment' : '$id@${at.toIso8601String()}';

  Map<String, Object?> toJson() => {
    'id': id,
    'at': at.toIso8601String(),
    't': title,
    if (read) 'r': true,
    'c': ?comment,
    if (who.isNotEmpty) 'w': who,
    if (text.isNotEmpty) 'x': text,
    if (reply) 'rp': true,
  };

  static InboxEntry? fromJson(Object? v) {
    if (v is! Map) return null;
    final id = v['id'], at = DateTime.tryParse('${v['at']}');
    if (id is! String || at == null) return null;
    return InboxEntry(
      id: id,
      at: at,
      title: v['t'] as String? ?? '',
      read: v['r'] == true,
      comment: v['c'] as String?,
      who: v['w'] as String? ?? '',
      text: v['x'] as String? ?? '',
      reply: v['rp'] == true,
    );
  }
}

/// Las veces que avisan [objs] en `(from, to]`, de la más reciente a la más
/// antigua (como mucho [limit]).
List<(Obj, DateTime)> firedBetween(
  Iterable<Obj> objs,
  DateTime from,
  DateTime to, {
  int limit = 200,
}) {
  final out = <(Obj, DateTime)>[];
  for (final o in objs) {
    var after = from;
    for (var n = 0; n < limit; n++) {
      final at = nextReminder(o, after);
      if (at == null || at.isAfter(to)) break;
      out.add((o, at));
      after = at;
    }
  }
  out.sort((a, b) => b.$2.compareTo(a.$2));
  return out.length > limit ? out.sublist(0, limit) : out;
}

/// Las alertas que han salido en este dispositivo, con la app abierta o
/// cerrada: al abrirla se apuntan las que llegaron mientras tanto.
///
/// Se guardan en `meta['inbox']` (cifrado con el resto del almacén, sin
/// sincronizar: cada dispositivo tiene su bandeja) y `meta['inboxChecked']`
/// dice hasta dónde se ha mirado.
class ReminderInbox extends ChangeNotifier {
  /// Cuántas se guardan como mucho, y hasta cuántos días atrás.
  static const max = 200;
  static const keepDays = 30;

  /// La primera vez, cuántos días atrás se recogen.
  static const firstDays = 3;

  Store? _store;
  List<InboxEntry> _entries = [];
  StreamSubscription<Object?>? _changes;

  /// Los ids con que firmo yo (mi persona y este dispositivo): mis comentarios
  /// no me avisan.
  Set<String> Function() mine = () => const {};

  final _commented = StreamController<InboxEntry>.broadcast();

  /// Un comentario de otra persona que acaba de llegar (para la notificación).
  Stream<InboxEntry> get commented => _commented.stream;

  /// De la más reciente a la más antigua.
  List<InboxEntry> get entries => List.unmodifiable(_entries);
  int get unread => _entries.where((e) => !e.read).length;

  void attach(Store store, DateTime now) {
    _store = store;
    _entries = [
      for (final v in (store.meta['inbox'] as List?) ?? const [])
        ?InboxEntry.fromJson(v),
    ]..sort((a, b) => b.at.compareTo(a.at));
    // Desde cuándo avisan los comentarios: los de antes de existir esto, no.
    store.meta['commentsSince'] ??= now.millisecondsSinceEpoch;
    _changes = store.changes.listen((c) {
      if (c.origin != null && c.rec.type == 'comment') _onComment(c.rec.id);
    });
    catchUp(now);
    notifyListeners();
  }

  void _onComment(String id) {
    final store = _store;
    final r = store?.get(id);
    if (store == null || r == null || r.deleted) return;
    final c = Comment(r);
    final since = (store.meta['commentsSince'] as num?)?.toInt() ?? 0;
    if (c.text.isEmpty || c.created < since || mine().contains(c.by)) return;
    final seen = ((store.meta['commentsSeen'] as List?) ?? const [])
        .whereType<String>()
        .toList();
    if (seen.contains(id)) return;
    final o = store.obj(c.note);
    if (o == null) return;
    store.meta['commentsSeen'] = [...seen, id].length > 500
        ? [...seen.skip(seen.length - 499), id]
        : [...seen, id];
    final e = InboxEntry(
      id: c.note,
      at: c.at,
      title: _titleOf(o),
      comment: id,
      who: c.byName.trim().isEmpty ? 'Qualcuno' : c.byName.trim(),
      text: c.text,
      reply: c.replyTo != null,
    );
    _entries = [e, ..._entries]..sort((a, b) => b.at.compareTo(a.at));
    if (_entries.length > max) _entries = _entries.sublist(0, max);
    _save();
    _commented.add(e);
  }

  void detach() {
    _changes?.cancel();
    _changes = null;
    _store = null;
    _entries = [];
    notifyListeners();
  }

  /// Apunta lo que ha salido desde la última vez hasta [now].
  void catchUp(DateTime now) {
    final store = _store;
    if (store == null) return;
    final oldest = now.subtract(const Duration(days: keepDays));
    var from =
        DateTime.tryParse('${store.meta['inboxChecked']}') ??
        now.subtract(const Duration(days: firstDays));
    if (from.isBefore(oldest)) from = oldest;
    if (from.isAfter(now)) from = now;
    final known = {for (final e in _entries) e.key};
    final added = [
      for (final (o, at) in firedBetween(store.objects, from, now, limit: max))
        if (!known.contains('${o.id}@${at.toIso8601String()}'))
          InboxEntry(id: o.id, at: at, title: _titleOf(o)),
    ];
    store.meta['inboxChecked'] = now.toIso8601String();
    _entries.removeWhere((e) => e.at.isBefore(oldest));
    if (added.isNotEmpty) {
      _entries = [...added, ..._entries]..sort((a, b) => b.at.compareTo(a.at));
      if (_entries.length > max) _entries = _entries.sublist(0, max);
    }
    _save(notify: added.isNotEmpty);
  }

  void setRead(InboxEntry e, bool read) {
    if (e.read == read) return;
    e.read = read;
    _save();
  }

  /// Todas las de la nota [id], vistas (se abrió desde una notificación).
  void readNote(String id) {
    var changed = false;
    for (final e in _entries) {
      if (e.id == id && !e.read) {
        e.read = true;
        changed = true;
      }
    }
    if (changed) _save();
  }

  void readAll() {
    if (unread == 0) return;
    for (final e in _entries) {
      e.read = true;
    }
    _save();
  }

  void remove(InboxEntry e) {
    _entries.removeWhere((x) => x.key == e.key);
    _save();
  }

  /// Vuelve a poner [e] donde estaba (deshacer un borrado).
  void restore(InboxEntry e) {
    if (_entries.any((x) => x.key == e.key)) return;
    _entries = [..._entries, e]..sort((a, b) => b.at.compareTo(a.at));
    _save();
  }

  /// Borra las vistas.
  void clearRead() {
    _entries.removeWhere((e) => e.read);
    _save();
  }

  void clear() {
    _entries.clear();
    _save();
  }

  void _save({bool notify = true}) {
    final store = _store;
    if (store == null) return;
    store.meta['inbox'] = [for (final e in _entries) e.toJson()];
    store.scheduleSave();
    if (notify) notifyListeners();
  }

  static String _titleOf(Obj o) =>
      o.title.trim().isEmpty ? Kind.label(o.kind) : o.title.trim();
}
