import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:cryptography/cryptography.dart';

import '../data/record.dart';
import '../data/store.dart';
import 'lan_server.dart';
import 'secure_channel.dart';
import 'wire.dart';

// Pasar a un teléfono nuevo.
//
// El teléfono nuevo muestra un QR con sus direcciones en la red local y una clave de
// un solo uso. El viejo lo escanea (con huella / PIN), se conecta y le manda todo:
// las notas tal cual, con sus sellos, y lo que hace de él «el principal» (su
// identidad, los dispositivos enlazados, las personas con las que compartes y el
// buzón del servidor de reenvío). El nuevo lo adopta y pasa a ser el principal: los
// ordenadores enlazados lo reconocen sin volver a escanear nada. El viejo se queda
// con una copia de las notas, pero ya sin enlaces.
//
// La clave solo viaja dentro del QR (por la cámara): todo lo que va por la red va
// cifrado y autenticado con ella (ChaCha20-Poly1305).

/// Lo que hace de un teléfono «el principal» y pasa al nuevo.
const handoverMetaKeys = [
  'identity',
  'peers',
  'contacts',
  'shares',
  'shareInvites',
  'shareSent',
  'relayUrl',
  'relayToken',
];

/// Estado de sincronización ligado a la numeración de este teléfono: no sirve en
/// otro, se empieza de cero (lo que llega otra vez se funde sin duplicar).
const _syncStateKeys = ['cursors', 'acked', 'mailed', 'pending'];

class TransferException implements Exception {
  const TransferException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// El QR del teléfono nuevo.
class TransferOffer {
  TransferOffer({required this.addrs, required this.key, required this.name});

  static const _prefix = 'NVT1:';

  final List<String> addrs;
  final List<int> key; // 32 bytes
  final String name;

  static List<int> newKey() {
    final rng = Random.secure();
    return List.generate(32, (_) => rng.nextInt(256));
  }

  String encode() =>
      _prefix +
      base64Url.encode(
        utf8.encode(
          jsonEncode({'a': addrs, 'k': base64Url.encode(key), 'n': name}),
        ),
      );

  /// `null` si el texto no es un QR de traslado.
  static TransferOffer? tryParse(String text) {
    if (!text.startsWith(_prefix)) return null;
    try {
      final j = jsonDecode(
        utf8.decode(base64Url.decode(text.substring(_prefix.length))),
      ) as Map;
      final key = base64Url.decode(j['k'] as String);
      if (key.length != 32) return null;
      return TransferOffer(
        addrs: ((j['a'] as List?) ?? const []).cast<String>(),
        key: key,
        name: j['n'] as String? ?? '',
      );
    } catch (_) {
      return null;
    }
  }
}

/// Mensajes cifrados con la clave del QR.
class _Box {
  _Box(List<int> key) : _key = SecretKey(key);
  final SecretKey _key;
  static final _aead = Chacha20.poly1305Aead();

  Future<String> seal(Map<String, Object?> m) async {
    final box = await _aead.encrypt(
      utf8.encode(jsonEncode(m)),
      secretKey: _key,
    );
    return base64Encode(box.concatenation());
  }

  /// `null` si no viene de quien tiene la clave.
  Future<Map<String, Object?>?> open(Object raw) async {
    try {
      final box = SecretBox.fromConcatenation(
        base64Decode(raw as String),
        nonceLength: 12,
        macLength: 16,
      );
      final plain = await _aead.decrypt(box, secretKey: _key);
      return (jsonDecode(utf8.decode(plain)) as Map).cast<String, Object?>();
    } catch (_) {
      return null;
    }
  }
}

/// Todo lo que pasa de un teléfono a otro.
class TransferPackage {
  TransferPackage({
    required this.seq,
    required this.meta,
    required this.recs,
    this.from = '',
  });
  final int seq;
  final Map<String, Object?> meta;
  final List<Rec> recs;
  final String from;
}

/// El teléfono nuevo adopta lo recibido: funde las notas (las que ya tuviera se
/// quedan), y pasa a ser el principal con la identidad y los enlaces del viejo.
void adoptTransfer(Store s, TransferPackage p) {
  for (final r in p.recs) {
    s.applyRemote(r, 'transfer');
  }
  s.renumberAbove(p.seq);
  for (final k in [...handoverMetaKeys, ..._syncStateKeys]) {
    s.meta.remove(k);
  }
  for (final k in handoverMetaKeys) {
    if (p.meta.containsKey(k)) s.meta[k] = p.meta[k];
  }
  s.scheduleSave();
}

/// El teléfono viejo, después de pasarlo todo: se queda con las notas, pero con una
/// identidad nueva y sin enlaces, para no competir con el nuevo.
void forgetHandover(Store s) {
  for (final k in [...handoverMetaKeys, ..._syncStateKeys]) {
    if (k == 'relayUrl') continue; // el servidor elegido sigue valiendo
    s.meta.remove(k);
  }
  s.scheduleSave();
}

/// Teléfono nuevo: espera la conexión del viejo mientras se muestra el QR.
class TransferReceiver {
  TransferReceiver._(this._server, this.offer, this._box);

  final LanServer? _server;
  final TransferOffer offer;
  final _Box _box;
  final _done = Completer<TransferPackage>();
  Wire? _wire;

  /// Lo recibido, completo; falla si la conexión se corta a medias.
  Future<TransferPackage> get result => _done.future;

  /// Abre el servidor en la red local. [addrs] solo para los tests (sin servidor).
  static Future<TransferReceiver> start({
    required String name,
    List<String>? addrs,
  }) async {
    final key = TransferOffer.newKey();
    late final TransferReceiver r;
    LanServer? server;
    if (addrs == null) {
      server = await LanServer.start(onConnection: (w) => r.accept(w));
      if (server == null) {
        throw const TransferException(
          'Non riesco ad aprire la connessione nella rete locale.',
        );
      }
    }
    final offer = TransferOffer(
      addrs: addrs ?? await server!.addresses(),
      key: key,
      name: name,
    );
    r = TransferReceiver._(server, offer, _Box(key));
    return r;
  }

  /// Una conexión entrante (solo se atiende la primera que demuestra tener la clave).
  void accept(Wire wire) {
    if (_done.isCompleted || _wire != null) {
      unawaited(wire.close());
      return;
    }
    var seq = 0;
    var from = '';
    var meta = <String, Object?>{};
    final recs = <Rec>[];
    var started = false;
    late final StreamSubscription<Object> sub;
    // Uno detrás de otro, en el orden en que llegan (descifrar es asíncrono).
    var queue = Future<void>.value();
    void inOrder(Future<void> Function() f) => queue = queue.then((_) => f());
    sub = wire.incoming.listen(
      (raw) => inOrder(() async {
        final m = await _box.open(raw);
        if (m == null) {
          // No tiene la clave: fuera (y se sigue esperando al bueno).
          if (!started) {
            await sub.cancel();
            await wire.close();
          }
          return;
        }
        switch (m['t']) {
          case 'head':
            if (started) return;
            started = true;
            _wire = wire;
            seq = (m['seq'] as num?)?.toInt() ?? 0;
            from = m['name'] as String? ?? '';
            meta = (m['meta'] as Map?)?.cast<String, Object?>() ?? {};
          case 'recs':
            if (!started) return;
            for (final r in (m['recs'] as List?) ?? const []) {
              recs.add(Rec.fromJson((r as Map).cast<String, Object?>()));
            }
          case 'end':
            if (!started || _done.isCompleted) return;
            if ((m['count'] as num?)?.toInt() != recs.length) {
              _fail('Il trasferimento è arrivato incompleto. Riprova.');
              return;
            }
            _done.complete(
              TransferPackage(seq: seq, meta: meta, recs: recs, from: from),
            );
        }
      }),
      onDone: () => inOrder(() async {
        if (started) _fail('La connessione si è interrotta. Riprova.');
      }),
      onError: (_) => inOrder(() async {
        if (started) _fail('La connessione si è interrotta. Riprova.');
      }),
    );
  }

  void _fail(String message) {
    if (!_done.isCompleted) _done.completeError(TransferException(message));
  }

  /// Avisa al viejo de que ya está todo guardado aquí (o de que no se pudo).
  Future<void> confirm({String? error}) async {
    final w = _wire;
    if (w == null) return;
    w.send(
      await _box.seal({'t': error == null ? 'done' : 'error', 'm': ?error}),
    );
  }

  Future<void> close() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await _wire?.close();
    await _server?.close();
  }
}

/// Teléfono viejo: lo manda todo al nuevo y espera a que diga que lo ha guardado.
/// [onProgress] recibe la parte enviada, de 0 a 1.
Future<void> sendTransfer(
  TransferOffer offer,
  Store store, {
  required String name,
  Future<Wire?> Function(String address) dial = ChannelWire.connect,
  void Function(double done)? onProgress,
  Duration wait = const Duration(minutes: 3),
}) async {
  Wire? wire;
  for (final a in offer.addrs) {
    wire = await dial(a);
    if (wire != null) break;
  }
  if (wire == null) {
    throw const TransferException(
      'Non trovo il telefono nuovo. Devono essere nella stessa rete Wi-Fi, '
      'con il codice ancora aperto.',
    );
  }
  final box = _Box(offer.key);
  final answer = Completer<Map<String, Object?>>();
  // Puede fallar (se desconecta) mientras aún se envía: se recoge al final.
  answer.future.ignore();
  final sub = wire.incoming.listen(
    (raw) async {
      final m = await box.open(raw);
      if (m != null && !answer.isCompleted) answer.complete(m);
    },
    onDone: () {
      if (!answer.isCompleted) {
        answer.completeError(
          const TransferException('Il telefono nuovo si è disconnesso.'),
        );
      }
    },
  );
  try {
    await store.flush();
    final all = store.since(0); // también los borrados: que no reaparezcan
    wire.send(
      await box.seal({
        't': 'head',
        'v': 1,
        'name': name,
        'seq': store.seq,
        'meta': {
          for (final k in handoverMetaKeys)
            if (store.meta.containsKey(k)) k: store.meta[k],
        },
      }),
    );
    // En tandas de ~512 KB: las imágenes y los audios van dentro de las notas.
    var batch = <Map<String, Object?>>[];
    var size = 0;
    var sent = 0;
    Future<void> flush() async {
      if (batch.isEmpty) return;
      wire!.send(await box.seal({'t': 'recs', 'recs': batch}));
      sent += batch.length;
      batch = [];
      size = 0;
      onProgress?.call(all.isEmpty ? 1 : sent / all.length);
      // Deja respirar al bucle de eventos (la barra de progreso, el socket).
      await Future<void>.delayed(Duration.zero);
    }

    for (final r in all) {
      final j = r.toJson();
      batch.add(j);
      size += jsonEncode(j).length;
      if (size > 512 * 1024 || batch.length >= 400) await flush();
    }
    await flush();
    wire.send(await box.seal({'t': 'end', 'count': all.length}));
    final m = await answer.future.timeout(
      wait,
      onTimeout: () => throw const TransferException(
        'Il telefono nuovo non ha risposto in tempo.',
      ),
    );
    if (m['t'] != 'done') {
      throw TransferException(
        m['m'] as String? ?? 'Il telefono nuovo non ha potuto salvare i dati.',
      );
    }
  } finally {
    await sub.cancel();
    await wire.close();
  }
}
