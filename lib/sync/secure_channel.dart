import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

/// Lo mínimo que necesita el canal de un transporte (un WebSocket, en la práctica):
/// mensajes de texto para el saludo y binarios para todo lo demás.
abstract class Wire {
  Stream<Object> get incoming;
  void send(Object message);
  Future<void> close();
}

/// Identidad de largo plazo de este dispositivo: un par X25519 que no sale nunca
/// del almacén cifrado. Su clave pública es lo que el otro lado "fija" al enlazar.
class Identity {
  Identity({
    required this.id,
    required this.name,
    required this.platform,
    required this.keyPair,
    required this.publicKey,
  });

  final String id;
  final String name;
  final String platform;
  final SimpleKeyPair keyPair;
  final List<int> publicKey;

  String get publicKeyB64 => base64Encode(publicKey);

  static final _x = X25519();

  static Future<Identity> fromSeed({
    required String id,
    required String name,
    required String platform,
    required List<int> seed,
  }) async {
    final kp = await _x.newKeyPairFromSeed(seed);
    final pk = await kp.extractPublicKey();
    return Identity(
      id: id,
      name: name,
      platform: platform,
      keyPair: kp,
      publicKey: pk.bytes,
    );
  }
}

/// El saludo de cada lado, en claro: solo lleva claves públicas y datos que no son secretos.
class Hello {
  Hello(this.raw) : _j = (jsonDecode(raw) as Map).cast<String, Object?>();

  final String raw;
  final Map<String, Object?> _j;

  String get id => _j['id'] as String;
  String get name => _j['name'] as String? ?? '';
  String get platform => _j['platform'] as String? ?? '';
  String get mode => _j['mode'] as String? ?? 'resume';
  List<int> get staticKey => base64Decode(_j['spk'] as String);
  List<int> get ephemeralKey => base64Decode(_j['epk'] as String);
  String get staticKeyB64 => _j['spk'] as String;

  static Future<String> build(
    Identity me,
    SimplePublicKey eph,
    String mode,
  ) async => jsonEncode({
    't': 'hello',
    'v': 1,
    'id': me.id,
    'name': me.name,
    'platform': me.platform,
    'mode': mode,
    'spk': me.publicKeyB64,
    'epk': base64Encode(eph.bytes),
  });
}

class HandshakeRejected implements Exception {
  HandshakeRejected(this.reason);
  final String reason;
  @override
  String toString() => 'HandshakeRejected: $reason';
}

/// Lo que decide el que responde al ver el saludo del otro: si sigue, y con qué
/// secreto de enlace (solo al enlazar; `null` al reconectar).
typedef HelloDecision = Future<({bool accept, List<int>? pairSecret})> Function(
  Hello hello,
);

/// Sesión cifrada sobre un [Wire] ya autenticado.
///
/// Saludo (tipo Noise KK, con el secreto del QR mezclado al enlazar):
///   ikm  = DH(efímera_I, efímera_R) ‖ DH(estática_I, estática_R) ‖ secreto_QR?
///   sal  = SHA-256(saludo_I ‖ saludo_R)
///   HKDF-SHA256(ikm, sal) → clave I→R ‖ clave R→I
/// Las efímeras dan secreto hacia adelante; las estáticas autentican a cada lado (solo
/// quien tenga la clave privada fijada puede derivar lo mismo); el secreto del QR
/// impide que alguien en la misma red se meta en medio durante el enlace.
///
/// Cada mensaje va con ChaCha20-Poly1305 y un contador de 64 bits como nonce; el que
/// recibe exige que el contador sea exactamente el siguiente, así que un mensaje
/// repetido, reordenado o manipulado corta la sesión.
class SecureSession {
  SecureSession._(
    this._wire,
    this._pump,
    this.peer,
    this._sendKey,
    this._recvKey,
    this.isInitiator,
  ) {
    // Si la sesión muere antes de confirmarse, el error lo recoge quien espera el
    // "fin"; esto solo evita que se cuente como error sin atender.
    _fin.future.ignore();
    // Al cerrarse el transporte, primero se termina de descifrar lo ya recibido (p. ej.
    // un último aviso justo antes del cierre).
    _pump.attach(_onFrame, () => _decryptQueue.whenComplete(_shutdown));
  }

  static final _x = X25519();
  static final _aead = Chacha20.poly1305Aead();
  static const _timeout = Duration(seconds: 20);

  final Wire _wire;
  final Hello peer;
  final SecretKey _sendKey;
  final SecretKey _recvKey;
  final bool isInitiator;
  final _Pump _pump;
  final _messages = StreamController<Map<String, Object?>>();
  final _closed = Completer<void>();
  final _fin = Completer<Map<String, Object?>>();
  int _sendCounter = 0;
  int _recvCounter = 0;
  Future<void> _decryptQueue = Future.value();
  Future<void> _sendQueue = Future.value();

  Stream<Map<String, Object?>> get messages => _messages.stream;
  Future<void> get done => _closed.future;
  bool get isClosed => _closed.isCompleted;

  /// Abre la sesión como quien llama. [expectedPeerKey] es la clave estática fijada del
  /// otro (al reconectar); al enlazar se pasa `null` y manda el [pairSecret] del QR.
  static Future<SecureSession> initiate(
    Wire wire,
    Identity me, {
    required String mode,
    List<int>? expectedPeerKey,
    List<int>? pairSecret,
    Map<String, Object?> finExtra = const {},
    Duration helloTimeout = _timeout,
  }) async {
    final eph = await _x.newKeyPair();
    final myHello = await Hello.build(me, await eph.extractPublicKey(), mode);
    final reader = _Pump(wire.incoming);
    try {
      wire.send(myHello);
      // Al enlazar, el móvil no contesta hasta que alguien escanea el QR y lo aprueba.
      final theirRaw = await reader.next().timeout(helloTimeout);
      if (theirRaw is! String) throw HandshakeRejected('saludo inesperado');
      final their = Hello(theirRaw);
      if (expectedPeerKey != null && !_eq(their.staticKey, expectedPeerKey)) {
        throw HandshakeRejected('la clave del otro dispositivo no coincide');
      }
      if (mode == 'pair' && pairSecret == null) {
        throw HandshakeRejected('falta el secreto');
      }
      final keys = await _derive(
        me: me,
        eph: eph,
        their: their,
        transcript: myHello + theirRaw,
        pairSecret: pairSecret,
        mode: mode,
      );
      return await _finish(
        wire,
        reader,
        their,
        keys.i2r,
        keys.r2i,
        true,
        finExtra,
      );
    } catch (_) {
      await reader.cancel();
      await wire.close();
      rethrow;
    }
  }

  /// Responde a una conexión entrante.
  static Future<SecureSession> respond(
    Wire wire,
    Identity me, {
    required HelloDecision decide,
    Map<String, Object?> finExtra = const {},
  }) async {
    final reader = _Pump(wire.incoming);
    try {
      final theirRaw = await reader.next().timeout(_timeout);
      if (theirRaw is! String) throw HandshakeRejected('saludo inesperado');
      final their = Hello(theirRaw);
      // La decisión puede tardar (el móvil espera a que escaneen el QR y aprueben
      // con huella), así que aquí no hay límite corto: lo pone quien decide.
      final d = await decide(their);
      if (!d.accept) throw HandshakeRejected('rechazado');
      final eph = await _x.newKeyPair();
      final myHello = await Hello.build(
        me,
        await eph.extractPublicKey(),
        their.mode,
      );
      wire.send(myHello);
      final keys = await _derive(
        me: me,
        eph: eph,
        their: their,
        transcript: theirRaw + myHello,
        pairSecret: d.pairSecret,
        mode: their.mode,
      );
      return await _finish(
        wire,
        reader,
        their,
        keys.r2i,
        keys.i2r,
        false,
        finExtra,
      );
    } catch (_) {
      await reader.cancel();
      await wire.close();
      rethrow;
    }
  }

  static Future<({SecretKey i2r, SecretKey r2i})> _derive({
    required Identity me,
    required SimpleKeyPair eph,
    required Hello their,
    required String transcript,
    required List<int>? pairSecret,
    required String mode,
  }) async {
    Future<List<int>> dh(SimpleKeyPair mine, List<int> theirs) async =>
        (await _x.sharedSecretKey(
          keyPair: mine,
          remotePublicKey: SimplePublicKey(theirs, type: KeyPairType.x25519),
        )).extractBytes();

    final ee = await dh(eph, their.ephemeralKey);
    final ss = await dh(me.keyPair, their.staticKey);
    final salt = (await Sha256().hash(utf8.encode(transcript))).bytes;
    final okm = await Hkdf(hmac: Hmac.sha256(), outputLength: 64).deriveKey(
      secretKey: SecretKey([...ee, ...ss, ...?pairSecret]),
      nonce: salt,
      info: utf8.encode('pnote/v1/$mode'),
    );
    final bytes = await okm.extractBytes();
    return (
      i2r: SecretKey(bytes.sublist(0, 32)),
      r2i: SecretKey(bytes.sublist(32)),
    );
  }

  /// Cada lado manda un primer mensaje cifrado y espera el del otro: si las claves no
  /// cuadran (secreto del QR distinto, clave privada que no es la fijada…), el
  /// descifrado falla y la sesión no se abre.
  static Future<SecureSession> _finish(
    Wire wire,
    _Pump reader,
    Hello their,
    SecretKey sendKey,
    SecretKey recvKey,
    bool initiator,
    Map<String, Object?> finExtra,
  ) async {
    final s = SecureSession._(wire, reader, their, sendKey, recvKey, initiator);
    await s.send({'t': 'fin', ...finExtra});
    try {
      final first = await s._fin.future.timeout(_timeout);
      if (first['t'] != 'fin') {
        throw HandshakeRejected('confirmación inesperada');
      }
      s.peerFin = first;
    } catch (e) {
      await s.close();
      if (e is HandshakeRejected) rethrow;
      throw HandshakeRejected('no se pudo confirmar el canal');
    }
    return s;
  }

  /// El primer mensaje cifrado del otro lado (nombre, direcciones en las que escucha…).
  Map<String, Object?> peerFin = const {};

  Future<void> send(Map<String, Object?> message) {
    final op = _sendQueue.then((_) async {
      if (isClosed) return;
      final counter = ++_sendCounter;
      final box = await _aead.encrypt(
        utf8.encode(jsonEncode(message)),
        secretKey: _sendKey,
        nonce: _nonce(counter),
      );
      final frame = BytesBuilder(copy: false)
        ..add(_u64(counter))
        ..add(box.cipherText)
        ..add(box.mac.bytes);
      _wire.send(frame.toBytes());
    });
    _sendQueue = op.catchError((_) {});
    return op;
  }

  void _onFrame(Object frame) {
    _decryptQueue = _decryptQueue.then((_) async {
      if (isClosed) return;
      try {
        if (frame is! List<int>) {
          throw const FormatException('trama no binaria');
        }
        final bytes = Uint8List.fromList(frame);
        if (bytes.length < 8 + 16) throw const FormatException('trama corta');
        final counter = _readU64(bytes);
        if (counter != _recvCounter + 1) {
          throw const FormatException('contador fuera de orden');
        }
        final clear = await _aead.decrypt(
          SecretBox(
            bytes.sublist(8, bytes.length - 16),
            nonce: _nonce(counter),
            mac: Mac(bytes.sublist(bytes.length - 16)),
          ),
          secretKey: _recvKey,
        );
        _recvCounter = counter;
        final msg = (jsonDecode(utf8.decode(clear)) as Map)
            .cast<String, Object?>();
        if (!_fin.isCompleted) {
          _fin.complete(msg);
        } else {
          _messages.add(msg);
        }
      } catch (_) {
        await close();
      }
    });
  }

  Future<void> close() async {
    await _pump.cancel();
    await _wire.close();
    _shutdown();
  }

  void _shutdown() {
    if (_closed.isCompleted) return;
    _closed.complete();
    if (!_fin.isCompleted) _fin.completeError(StateError('sesión cerrada'));
    _messages.close();
  }

  static List<int> _nonce(int counter) => [0, 0, 0, 0, ..._u64(counter)];

  static Uint8List _u64(int v) =>
      // Dos mitades de 32 bits: en la web (JavaScript) no existen setUint64/getUint64.
      (ByteData(8)
            ..setUint32(0, v ~/ 0x100000000)
            ..setUint32(4, v % 0x100000000))
          .buffer
          .asUint8List();

  static int _readU64(Uint8List b) {
    final d = ByteData.sublistView(b, 0, 8);
    return d.getUint32(0) * 0x100000000 + d.getUint32(4);
  }

  static bool _eq(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}

/// Única suscripción al transporte: durante el saludo se leen mensajes uno a uno con
/// [next]; después, [attach] entrega a la sesión lo pendiente y todo lo que llegue.
class _Pump {
  _Pump(Stream<Object> source) {
    _sub = source.listen(
      _onMessage,
      onError: (Object e) => _end(e),
      onDone: () => _end(StateError('conexión cerrada')),
    );
  }

  late final StreamSubscription<Object> _sub;
  final _buffer = <Object>[];
  final _waiting = <Completer<Object>>[];
  Object? _error;
  bool _ended = false;
  void Function(Object)? _handler;
  void Function()? _onDone;

  void _onMessage(Object m) {
    if (_handler != null) {
      _handler!(m);
    } else if (_waiting.isNotEmpty) {
      _waiting.removeAt(0).complete(m);
    } else {
      _buffer.add(m);
    }
  }

  void _end(Object e) {
    if (_ended) return;
    _ended = true;
    _error = e;
    for (final c in _waiting) {
      c.completeError(e);
    }
    _waiting.clear();
    _onDone?.call();
  }

  Future<Object> next() {
    if (_buffer.isNotEmpty) return Future.value(_buffer.removeAt(0));
    if (_error != null) return Future.error(_error!);
    final c = Completer<Object>();
    _waiting.add(c);
    return c.future;
  }

  void attach(void Function(Object) handler, void Function() onDone) {
    _handler = handler;
    _onDone = onDone;
    final pending = List.of(_buffer);
    _buffer.clear();
    pending.forEach(handler);
    if (_ended) onDone();
  }

  Future<void> cancel() => _sub.cancel();
}
