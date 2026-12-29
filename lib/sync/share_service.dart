import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../data/notes.dart';
import '../data/record.dart';
import '../data/store.dart';
import 'mailbox.dart';
import 'relay_client.dart';
import 'secure_channel.dart';

/// Una persona con la que se comparten notas: su móvil (identidad y buzón).
class Contact {
  Contact({
    required this.id,
    required this.name,
    required this.publicKey,
    required this.inbox,
    this.alias,
  });

  final String id;

  /// El nombre que se puso esa persona (llega con ella).
  String name;

  /// El que le pongo yo (solo en este móvil); manda sobre [name].
  String? alias;

  /// Cómo se la ve aquí.
  String get display {
    final a = alias?.trim() ?? '';
    if (a.isNotEmpty) return a;
    return name.trim().isEmpty ? 'Senza nome' : name;
  }

  final String publicKey; // base64, fijada al aceptar la invitación
  String inbox;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'pk': publicKey,
    'inbox': inbox,
    if (alias != null) 'alias': alias,
  };

  static Contact fromJson(Map<String, Object?> j) => Contact(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    publicKey: j['pk'] as String,
    inbox: j['inbox'] as String? ?? '',
    alias: j['alias'] as String?,
  );
}

/// Lo que lleva una invitación (en un QR o un enlace que se pega): con qué servidor,
/// el código de un solo uso y quién invita.
class ShareInvite {
  const ShareInvite({
    required this.relay,
    required this.code,
    required this.id,
    required this.publicKey,
    required this.inbox,
    required this.name,
  });

  final String relay;
  final String code;
  final String id;
  final String publicKey;
  final String inbox;
  final String name;

  static const prefix = 'pirecord:invito/';

  String encode() =>
      prefix +
      base64Url
          .encode(
            utf8.encode(
              jsonEncode({
                'r': relay,
                'c': code,
                'i': id,
                'k': publicKey,
                'b': inbox,
                'n': name,
              }),
            ),
          )
          .replaceAll('=', '');

  /// La invitación de un texto (también si viene dentro de un mensaje más largo).
  static ShareInvite? parse(String text) {
    final at = text.indexOf(prefix);
    if (at < 0) return null;
    var b64 = RegExp(r'^[A-Za-z0-9_-]+')
        .stringMatch(text.substring(at + prefix.length));
    if (b64 == null) return null;
    b64 += '=' * ((4 - b64.length % 4) % 4);
    try {
      final j = (jsonDecode(utf8.decode(base64Url.decode(b64))) as Map)
          .cast<String, Object?>();
      return ShareInvite(
        relay: j['r'] as String,
        code: j['c'] as String,
        id: j['i'] as String,
        publicKey: j['k'] as String,
        inbox: j['b'] as String,
        name: j['n'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

class ShareException implements Exception {
  const ShareException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Notas compartidas en vivo con otras personas.
///
/// Solo en el móvil (el principal): sus otros dispositivos ven las notas compartidas
/// como cualquier otra, a través de él. Con cada persona se habla por su buzón del
/// servidor, en sobres sellados ([Mailbox]): si los dos están conectados llega al
/// momento; si no, cuando se conecte. El servidor solo ve bytes cifrados.
///
/// De una nota compartida viajan la nota y sus bloques, nada más; y de la nota, solo
/// lo que es de todos: el espacio, la categoría, el orden, si está fijada y si está
/// borrada son de cada uno. Borrar una nota compartida es dejar de compartirla: a los
/// demás no se les borra nada.
///
/// Quien comparte hace de centro: lo que cambia uno de los invitados se lo reenvía a
/// los demás. Un invitado solo habla con quien le compartió la nota.
class ShareService extends ChangeNotifier {
  ShareService(this.store, this.identity, this.relayOf);

  final Store store;
  final Identity identity;
  final RelayClient? Function() relayOf;

  /// Campos de la nota que son de cada uno y no se comparten.
  static const localFields = {
    'space',
    'cat',
    'cats',
    'locked',
    'folder',
    'pinned',
    'order',
    'deleted',
    'share',
  };

  StreamSubscription<Change>? _sub;
  Timer? _timer;
  bool _flushing = false;
  bool _again = false;

  /// Por persona: id de registro → sello de lo último que nos llegó de ella. Lo que
  /// sigue igual no se le devuelve.
  final _got = <String, Map<String, String>>{};

  void start() {
    _sub ??= store.changes.listen(_onChange);
    schedule(immediate: true);
  }

  @override
  void dispose() {
    _sub?.cancel();
    _timer?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------------ personas

  List<Contact> get contacts => [
    for (final c in ((store.meta['contacts'] as Map?) ?? const {}).values)
      Contact.fromJson((c as Map).cast<String, Object?>()),
  ]..sort((a, b) => a.display.toLowerCase().compareTo(b.display.toLowerCase()));

  Contact? contact(String id) {
    final raw = (store.meta['contacts'] as Map?)?[id];
    return raw == null
        ? null
        : Contact.fromJson((raw as Map).cast<String, Object?>());
  }

  /// Le pongo nombre a una persona (vacío: el suyo). Se ve también en las
  /// notas compartidas con ella.
  void renameContact(String id, String alias) {
    final c = contact(id);
    if (c == null) return;
    c.alias = alias.trim().isEmpty ? null : alias.trim();
    _saveContact(c);
    for (final note in _shares.keys.toList()) {
      if (_members(note).contains(id)) _mark(note);
    }
  }

  void _saveContact(Contact c) {
    final m = Map<String, Object?>.from(
      (store.meta['contacts'] as Map?) ?? const {},
    );
    m[c.id] = c.toJson();
    store.meta['contacts'] = m;
    store.scheduleSave();
    notifyListeners();
  }

  /// Crea una invitación para otra persona. Con [notes], al aceptarla se le
  /// comparten esas notas sin más pasos. Lanza [ShareException] si no se puede.
  Future<ShareInvite> createInvite({
    List<String> notes = const [],
    String? space,
  }) async {
    final r = relayOf();
    if (r == null || !r.connected) {
      throw const ShareException(
        'Serve la connessione al server per invitare.',
      );
    }
    final code = await r.createInvite();
    if (code == null) {
      throw const ShareException(
        'Solo chi amministra il server può invitare nuove persone.',
      );
    }
    final pending = Map<String, Object?>.from(
      (store.meta['shareInvites'] as Map?) ?? const {},
    );
    final now = DateTime.now().millisecondsSinceEpoch;
    pending.removeWhere((_, exp) => (exp as num) < now);
    pending[code] = DateTime.now()
        .add(const Duration(days: 14))
        .millisecondsSinceEpoch;
    store.meta['shareInvites'] = pending;
    if (notes.isNotEmpty) {
      final byCode = Map<String, Object?>.from(
        (store.meta['inviteNotes'] as Map?) ?? const {},
      )..removeWhere((c, _) => !pending.containsKey(c));
      byCode[code] = notes;
      store.meta['inviteNotes'] = byCode;
    }
    if (space != null) {
      final byCode = Map<String, Object?>.from(
        (store.meta['inviteSpaces'] as Map?) ?? const {},
      )..removeWhere((c, _) => !pending.containsKey(c));
      byCode[code] = space;
      store.meta['inviteSpaces'] = byCode;
    }
    store.scheduleSave();
    return ShareInvite(
      relay: r.url,
      code: code,
      id: identity.id,
      publicKey: identity.publicKeyB64,
      inbox: await r.ownInbox(),
      name: identity.name,
    );
  }

  /// Acepta la invitación de otra persona: entra en su servidor (si hace falta) y se
  /// presenta. Devuelve la persona añadida.
  Future<Contact> acceptInvite(
    ShareInvite inv, {
    required Future<void> Function(String url) useRelay,
  }) async {
    if (inv.id == identity.id) {
      throw const ShareException('Questo invito è tuo.');
    }
    var r = relayOf();
    if (r == null || r.url != inv.relay) {
      await useRelay(inv.relay);
      r = relayOf();
    }
    if (r == null) throw const ShareException('Server non raggiungibile.');
    for (var i = 0; i < 80 && !r.connected && !r.pending; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (!r.connected && !r.pending) {
      throw const ShareException('Server non raggiungibile.');
    }
    if (!await r.redeem(inv.code)) {
      throw const ShareException('Invito non valido o già usato.');
    }
    final c = Contact(
      id: inv.id,
      name: inv.name,
      publicKey: inv.publicKey,
      inbox: inv.inbox,
      alias: contact(inv.id)?.alias,
    );
    _saveContact(c);
    final box = await Mailbox.seal(identity, c.id, base64Decode(c.publicKey), {
      't': 'intro',
      'code': inv.code,
      'name': identity.name,
      'inbox': await r.ownInbox(),
    });
    final intro = base64Encode(
      utf8.encode(
        jsonEncode({'intro': 1, 'pk': identity.publicKeyB64, 'box': box}),
      ),
    );
    if (!await r.post(c.inbox, intro)) {
      throw const ShareException(
        'Non è stato possibile contattare chi invita.',
      );
    }
    return c;
  }

  /// Deja de compartir todo con esa persona y la quita.
  Future<void> removeContact(String id) async {
    for (final sp in _spaces.keys.toList()) {
      final s = _spaces[sp]!;
      if (s['from'] == id || ((s['with'] as List?) ?? const []).contains(id)) {
        await unshareSpace(sp, id);
      }
    }
    for (final note in _shares.keys.toList()) {
      if (_members(note).contains(id)) await unshare(note, id);
    }
    final m = Map<String, Object?>.from(
      (store.meta['contacts'] as Map?) ?? const {},
    )..remove(id);
    store.meta['contacts'] = m;
    store.scheduleSave();
    notifyListeners();
  }

  // ------------------------------------------------------------------ notas compartidas

  Map<String, Map<String, Object?>> get _shares => {
    for (final e in ((store.meta['shares'] as Map?) ?? const {}).entries)
      e.key as String: (e.value as Map).cast<String, Object?>(),
  };

  void _setShare(String note, Map<String, Object?>? value) {
    final m = Map<String, Object?>.from(
      (store.meta['shares'] as Map?) ?? const {},
    );
    if (value == null) {
      m.remove(note);
    } else {
      m[note] = value;
    }
    store.meta['shares'] = m;
    store.scheduleSave();
    _mark(note);
    notifyListeners();
  }

  /// Con quién se habla de esa nota: los invitados, o quien la compartió.
  List<String> _members(String note) {
    final s = _shares[note];
    if (s == null) return const [];
    final from = s['from'] as String?;
    return from != null
        ? [from]
        : ((s['with'] as List?) ?? const []).cast<String>();
  }

  bool isShared(String note) => _shares.containsKey(note);

  /// Quien me la compartió (`null` si es mía o no está compartida).
  Contact? sharedBy(String note) {
    final from = _shares[note]?['from'] as String?;
    return from == null ? null : contact(from);
  }

  List<Contact> sharedWith(String note) => [
    if (_shares[note]?['from'] == null)
      for (final id in _members(note)) ?contact(id),
  ];

  /// El campo `share` de la nota (llega a mis otros dispositivos, no a los demás):
  /// para que también allí se vea que está compartida y con quién.
  void _mark(String note) {
    if (store.get(note) == null) return;
    final by = sharedBy(note);
    final names = [for (final c in sharedWith(note)) c.display];
    final value = by != null
        ? {'by': by.display}
        : names.isEmpty
        ? null
        : {'with': names};
    if (jsonEncode(store.get(note)!['share']) != jsonEncode(value)) {
      store.put(note, {'share': value});
    }
  }

  /// Comparte la nota con [contactId] (y le manda ya todo lo que tiene).
  Future<void> share(String note, String contactId, {String? space}) async {
    final s = _shares[note];
    if (s?['from'] != null) {
      throw const ShareException(
        'Solo chi l\'ha condivisa può aggiungere persone.',
      );
    }
    final c = contact(contactId);
    if (c == null) return;
    final members = {
      ...((s?['with'] as List?) ?? const []).cast<String>(),
      contactId,
    };
    final sp = space ?? s?['space'] as String?;
    _setShare(note, {'with': members.toList(), 'space': ?sp});
    await _send(c, {
      't': 'share',
      'note': note,
      'space': ?sp,
      'recs': [for (final r in _recsOf(note)) _outgoing(r).toJson()],
    });
  }

  // ------------------------------------------------------------------ espacios

  /// Espacios compartidos: id → `{'with': [personas]}` si es mío o
  /// `{'from': persona}` si me lo compartieron (y `name`).
  Map<String, Map<String, Object?>> get _spaces => {
    for (final e in ((store.meta['spaceShares'] as Map?) ?? const {}).entries)
      e.key as String: (e.value as Map).cast<String, Object?>(),
  };

  void _setSpace(String space, Map<String, Object?>? value) {
    final m = Map<String, Object?>.from(
      (store.meta['spaceShares'] as Map?) ?? const {},
    );
    if (value == null) {
      m.remove(space);
    } else {
      m[space] = value;
    }
    store.meta['spaceShares'] = m;
    store.scheduleSave();
    notifyListeners();
  }

  bool isSpaceShared(String space) => _spaces.containsKey(space);

  /// Con quién comparto el espacio (vacío si no es mío o no lo comparto).
  List<Contact> spaceSharedWith(String space) => [
    for (final id
        in ((_spaces[space]?['with'] as List?) ?? const []).cast<String>())
      ?contact(id),
  ];

  /// Quien me compartió el espacio (`null` si es mío o no está compartido).
  Contact? spaceSharedBy(String space) {
    final from = _spaces[space]?['from'] as String?;
    return from == null ? null : contact(from);
  }

  /// El espacio principal es de cada uno (mismo id en todos los móviles): no se
  /// comparte.
  static bool canShareSpace(String space) => space != defaultSpaceId;

  /// Comparte el espacio [space] con [contactId]: todo lo que hay dentro, y lo
  /// que se añada después, le llega solo.
  Future<void> shareSpace(String space, String contactId) async {
    if (!canShareSpace(space)) {
      throw const ShareException('Lo spazio principale non si condivide.');
    }
    final s = _spaces[space];
    if (s?['from'] != null) {
      throw const ShareException(
        'Solo chi l\'ha condiviso può aggiungere persone.',
      );
    }
    final c = contact(contactId);
    if (c == null) return;
    final name = store.get(space)?['name'] as String? ?? '';
    _setSpace(space, {
      'with': {
        ...((s?['with'] as List?) ?? const []).cast<String>(),
        contactId,
      }.toList(),
      'name': name,
    });
    await _send(c, {'t': 'space', 'space': space, 'name': name});
    await _syncSpaces();
  }

  /// Deja de compartir el espacio con [contactId] (si me lo compartieron, lo
  /// dejo yo). Las notas se quedan, para los dos.
  Future<void> unshareSpace(String space, String contactId) async {
    final s = _spaces[space];
    if (s == null) return;
    final c = contact(contactId);
    if (s['from'] == contactId) {
      _setSpace(space, null);
      for (final e in _shares.entries.toList()) {
        if (e.value['space'] == space && e.value['from'] == contactId) {
          await unshare(e.key, contactId);
        }
      }
    } else {
      final rest = ((s['with'] as List?) ?? const []).cast<String>().toList()
        ..remove(contactId);
      _setSpace(space, rest.isEmpty ? null : {...s, 'with': rest});
      for (final e in _shares.entries.toList()) {
        if (e.value['space'] == space && _members(e.key).contains(contactId)) {
          await unshare(e.key, contactId);
        }
      }
    }
    if (c != null) await _send(c, {'t': 'unspace', 'space': space});
  }

  /// Pone al día lo compartido por espacios: en los míos, cada nota con todas
  /// las personas del espacio (y las que salen del espacio dejan de estarlo);
  /// en los que me compartieron, lo que añado yo se lo mando a quien comparte,
  /// que lo reparte.
  Future<void> _syncSpaces() async {
    final spaces = _spaces;
    if (spaces.isEmpty) return;
    // Notas que salieron de un espacio mío: se dejan de compartir.
    for (final e in _shares.entries.toList()) {
      final sp = e.value['space'] as String?;
      if (sp == null || e.value['from'] != null) continue;
      final o = store.get(e.key);
      if (o == null || o['space'] == sp) continue;
      final members = spaces[sp]?['with'] as List? ?? const [];
      for (final id in members.cast<String>()) {
        if (_members(e.key).contains(id)) await unshare(e.key, id);
      }
      final left = _shares[e.key];
      if (left != null) _setShare(e.key, {...left}..remove('space'));
    }
    for (final o in store.objects) {
      if (o.rec.deleted || o.kind == Kind.widget) continue;
      final sp = spaces[o.space];
      if (sp == null) continue;
      final s = _shares[o.id];
      final from = sp['from'] as String?;
      if (from != null) {
        // Mía, en un espacio que me compartieron: a quien lo comparte.
        if (s != null) continue;
        final c = contact(from);
        if (c == null) continue;
        _setShare(o.id, {'from': from, 'space': o.space});
        await _send(c, {
          't': 'contribute',
          'space': o.space,
          'note': o.id,
          'recs': [for (final r in _recsOf(o.id)) _outgoing(r).toJson()],
        });
        continue;
      }
      if (s?['from'] != null) continue; // me la compartió otra persona
      final have = _members(o.id).toSet();
      for (final id in ((sp['with'] as List?) ?? const []).cast<String>()) {
        if (!have.contains(id)) await share(o.id, id, space: o.space);
      }
    }
  }

  /// Deja de compartir la nota con [contactId]; si me la compartieron, la dejo yo.
  /// La nota se queda, para los dos.
  Future<void> unshare(String note, String contactId) async {
    final s = _shares[note];
    if (s == null) return;
    final c = contact(contactId);
    if (s['from'] == contactId) {
      _setShare(note, null);
    } else {
      final rest = ((s['with'] as List?) ?? const []).cast<String>().toList()
        ..remove(contactId);
      _setShare(note, rest.isEmpty ? null : {'with': rest});
    }
    if (c != null) await _send(c, {'t': 'unshare', 'note': note});
  }

  /// Deja de compartirla con todos.
  Future<void> stopSharing(String note) async {
    for (final id in _members(note).toList()) {
      await unshare(note, id);
    }
  }

  // ------------------------------------------------------------------ enviar

  /// La nota y sus bloques (también los borrados: el borrado de un bloque viaja).
  List<Rec> _recsOf(String note) => [
    for (final r in store.since(0))
      if (r.id == note ||
          ((r.type == 'block' || r.type == 'comment') && r['parent'] == note))
        r,
  ];

  /// De qué nota compartida es un registro (`null` si de ninguna).
  String? _noteOf(Rec r) {
    if (r.type == 'obj') return r.id;
    // Los comentarios viajan con su nota, igual que los bloques.
    if (r.type == 'block' || r.type == 'comment') return r['parent'] as String?;
    return null;
  }

  Rec _outgoing(Rec r) {
    if (r.type != 'obj') return r;
    return Rec(r.id, {
      for (final e in r.fields.entries)
        if (!localFields.contains(e.key)) e.key: e.value,
    });
  }

  /// El sello de lo compartido de un registro (sin los campos de cada uno).
  static String _sharedHlc(Rec r) {
    var best = '';
    r.fields.forEach((k, f) {
      if (r.type == 'obj' && localFields.contains(k)) return;
      if (f.hlc.compareTo(best) > 0) best = f.hlc;
    });
    return best;
  }

  void _onChange(Change c) {
    final note = _noteOf(c.rec);
    if (note != null && isShared(note)) {
      schedule();
    } else if (c.rec.type == 'obj' && isSpaceShared('${c.rec['space']}')) {
      schedule(); // nueva en un espacio compartido
    }
  }

  void schedule({bool immediate = false}) {
    _timer?.cancel();
    _timer = Timer(
      immediate ? Duration.zero : const Duration(milliseconds: 800),
      () => unawaited(flush()),
    );
  }

  int _sent(String contactId) =>
      ((store.meta['shareSent'] as Map?)?[contactId] as num?)?.toInt() ?? 0;

  void _setSent(String contactId, int seq) {
    final m = Map<String, Object?>.from(
      (store.meta['shareSent'] as Map?) ?? const {},
    );
    m[contactId] = seq;
    store.meta['shareSent'] = m;
    store.scheduleSave();
  }

  /// Manda a cada persona lo que ha cambiado en las notas que comparte con ella.
  Future<void> flush() async {
    final r = relayOf();
    if (r == null || !r.connected) return;
    if (_flushing) {
      _again = true;
      return;
    }
    _flushing = true;
    try {
      // Una nota compartida que he borrado: la dejo de compartir (a los demás no se
      // les borra).
      for (final note in _shares.keys.toList()) {
        if (store.get(note)?.deleted ?? false) await stopSharing(note);
      }
      await _syncSpaces();
      final shares = _shares;
      for (final c in contacts) {
        final notes = {
          for (final e in shares.entries)
            if (_members(e.key).contains(c.id)) e.key,
        };
        final from = _sent(c.id);
        final upto = store.seq;
        if (notes.isEmpty) {
          if (from < upto) _setSent(c.id, upto);
          continue;
        }
        final got = _got[c.id] ?? const {};
        final out = [
          for (final rec in store.since(from))
            if (notes.contains(_noteOf(rec)) && got[rec.id] != _sharedHlc(rec))
              _outgoing(rec),
        ];
        if (out.isEmpty || await _sendRecs(c, out)) _setSent(c.id, upto);
      }
    } finally {
      _flushing = false;
      if (_again) {
        _again = false;
        schedule();
      }
    }
  }

  /// En sobres de hasta ~2 MB.
  Future<bool> _sendRecs(Contact c, List<Rec> recs) async {
    var i = 0;
    while (i < recs.length) {
      final chunk = <Map<String, Object?>>[];
      var size = 0;
      while (i < recs.length && (chunk.isEmpty || size < 2 * 1024 * 1024)) {
        final j = recs[i].toJson();
        chunk.add(j);
        size += jsonEncode(j).length;
        i++;
      }
      if (!await _send(c, {'t': 'recs', 'recs': chunk})) return false;
    }
    return true;
  }

  Future<bool> _send(Contact c, Map<String, Object?> msg) async {
    final r = relayOf();
    if (r == null || !r.connected) return false;
    final sealed = await Mailbox.seal(
      identity,
      c.id,
      base64Decode(c.publicKey),
      msg,
    );
    return r.post(c.inbox, sealed);
  }

  // ------------------------------------------------------------------ recibir

  /// Un mensaje del buzón que no es de un dispositivo propio. `true` si era para
  /// esto (de una persona, o alguien que se presenta con una invitación).
  Future<bool> onMail(String data) async {
    final intro = _intro(data);
    if (intro != null) return _onIntro(intro.$1, intro.$2);
    final sender = Mailbox.senderOf(data);
    final c = sender == null ? null : contact(sender);
    if (c == null) return false;
    final msg = await Mailbox.open(identity, base64Decode(c.publicKey), data);
    if (msg == null) return true;
    switch (msg['t']) {
      case 'welcome':
        if (msg['name'] is String) {
          c.name = msg['name'] as String;
          _saveContact(c);
        }
      case 'share':
        final note = msg['note'] as String?;
        if (note == null) break;
        final s = _shares[note];
        // Solo se acepta de quien la comparte, o si aún no estaba.
        if (s != null && s['from'] != c.id) break;
        final isNew = store.get(note) == null;
        if (s == null) _setShare(note, {'from': c.id});
        _apply(c, note, (msg['recs'] as List?) ?? const []);
        // De un espacio que me comparte esa persona: va a ese espacio.
        final sp = msg['space'] as String?;
        if (sp != null && _spaces[sp]?['from'] == c.id) {
          if (store.get(note)?['space'] != sp) store.put(note, {'space': sp});
          final cur = _shares[note];
          if (cur != null && cur['space'] != sp) {
            _setShare(note, {...cur, 'space': sp});
          }
        } else if (isNew || store.get(note)?['space'] == null) {
          store.put(note, {'space': defaultSpaceId});
        }
        _mark(note);
      case 'space':
        final sp = msg['space'] as String?;
        if (sp == null || !canShareSpace(sp)) break;
        final cur = _spaces[sp];
        if (cur != null && cur['from'] != c.id) break; // es mío
        final name = msg['name'] as String? ?? '';
        final rec = store.get(sp);
        if (rec == null || rec.deleted) {
          store.put(sp, {'type': 'space', 'name': name, 'deleted': false});
        }
        _setSpace(sp, {'from': c.id, 'name': name});
      case 'unspace':
        final sp = msg['space'] as String?;
        final cur = sp == null ? null : _spaces[sp];
        if (cur == null) break;
        if (cur['from'] == c.id) {
          _setSpace(sp!, null);
        } else {
          final rest = ((cur['with'] as List?) ?? const [])
              .cast<String>()
              .where((id) => id != c.id)
              .toList();
          _setSpace(sp!, rest.isEmpty ? null : {...cur, 'with': rest});
        }
      case 'contribute':
        // Una nota nueva de alguien en un espacio que le comparto: me la quedo
        // como mía y la reparto a todo el espacio (también a quien la hizo).
        final sp = msg['space'] as String?;
        final note = msg['note'] as String?;
        final cur = sp == null ? null : _spaces[sp];
        if (note == null || cur == null || cur['from'] != null) break;
        final members = ((cur['with'] as List?) ?? const []).cast<String>();
        if (!members.contains(c.id) || _shares.containsKey(note)) break;
        if (store.get(note) != null) break; // no se pisa una nota mía
        _setShare(note, {
          'with': [c.id],
          'space': sp,
        });
        _apply(c, note, (msg['recs'] as List?) ?? const []);
        if (store.get(note) == null) {
          _setShare(note, null);
          break;
        }
        store.put(note, {'space': sp});
        for (final id in members) {
          await share(note, id, space: sp);
        }
      case 'recs':
        final recs = (msg['recs'] as List?) ?? const [];
        _apply(c, null, recs);
      case 'unshare':
        final note = msg['note'] as String?;
        final s = note == null ? null : _shares[note];
        if (s == null) break;
        if (s['from'] == c.id) {
          _setShare(note!, null);
        } else if (_members(note!).contains(c.id)) {
          final rest = _members(note).toList()..remove(c.id);
          _setShare(note, rest.isEmpty ? null : {'with': rest});
        }
    }
    return true;
  }

  /// Aplica lo que manda [c], pero solo de notas que comparte conmigo (y si viene
  /// [onlyNote], solo de esa).
  void _apply(Contact c, String? onlyNote, List<Object?> raw) {
    final got = _got.putIfAbsent(c.id, () => {});
    for (final x in raw) {
      Rec rec;
      try {
        rec = Rec.fromJson((x as Map).cast<String, Object?>());
      } catch (_) {
        continue;
      }
      final existing = store.get(rec.id);
      final type = rec.type.isNotEmpty ? rec.type : existing?.type ?? '';
      final String? note;
      if (type == 'obj') {
        note = rec.id;
      } else if (type == 'block' || type == 'comment') {
        // La nota del bloque es la que ya tenía (si existía): no se puede mover un
        // bloque mío a otra nota.
        note = (existing?['parent'] as String?) ?? (rec['parent'] as String?);
        if (rec['parent'] != null && rec['parent'] != note) continue;
      } else {
        continue;
      }
      if (note == null || (onlyNote != null && note != onlyNote)) continue;
      if (!_members(note).contains(c.id)) continue;
      if (type == 'obj') {
        rec.fields.removeWhere((k, _) => localFields.contains(k));
      }
      store.applyRemote(rec, c.id);
      got[rec.id] = _sharedHlc(store.get(rec.id)!);
    }
    store.scheduleSave();
  }

  (String pk, String box)? _intro(String data) {
    try {
      final j = (jsonDecode(utf8.decode(base64Decode(data))) as Map)
          .cast<String, Object?>();
      if (j['intro'] != 1) return null;
      return (j['pk'] as String, j['box'] as String);
    } catch (_) {
      return null;
    }
  }

  /// Alguien acepta una invitación mía: se queda como persona si el código es uno
  /// que di yo y no ha caducado.
  Future<bool> _onIntro(String pk, String box) async {
    final msg = await Mailbox.open(identity, base64Decode(pk), box);
    final id = Mailbox.senderOf(box);
    if (msg == null || id == null || msg['t'] != 'intro') return true;
    final pending = Map<String, Object?>.from(
      (store.meta['shareInvites'] as Map?) ?? const {},
    );
    final exp = (pending[msg['code']] as num?)?.toInt() ?? 0;
    if (exp < DateTime.now().millisecondsSinceEpoch) return true;
    pending.remove(msg['code']);
    store.meta['shareInvites'] = pending;
    final c = Contact(
      id: id,
      name: msg['name'] as String? ?? '',
      publicKey: pk,
      inbox: msg['inbox'] as String? ?? '',
      alias: contact(id)?.alias,
    );
    _saveContact(c);
    await _send(c, {'t': 'welcome', 'name': identity.name});
    // La invitación se hizo desde una o varias notas: se le comparten ya.
    final byCode = Map<String, Object?>.from(
      (store.meta['inviteNotes'] as Map?) ?? const {},
    );
    final notes = switch (byCode.remove(msg['code'])) {
      final String one => [one],
      final List<Object?> many => many.whereType<String>().toList(),
      _ => const <String>[],
    };
    store.meta['inviteNotes'] = byCode;
    store.scheduleSave();
    for (final note in notes) {
      if (store.get(note) == null) continue;
      try {
        await share(note, c.id);
      } on ShareException catch (e) {
        debugPrint('No se pudo compartir la nota de la invitación: $e');
      }
    }
    // O un espacio entero.
    final spaces = Map<String, Object?>.from(
      (store.meta['inviteSpaces'] as Map?) ?? const {},
    );
    final space = spaces.remove(msg['code']);
    store.meta['inviteSpaces'] = spaces;
    if (space is String && store.get(space) != null) {
      try {
        await shareSpace(space, c.id);
      } on ShareException catch (e) {
        debugPrint('No se pudo compartir el espacio de la invitación: $e');
      }
    }
    return true;
  }
}
