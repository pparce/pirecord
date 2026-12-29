import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'secure_channel.dart';

/// Un mensaje que esperaba en nuestro buzón del servidor (cifrado por quien lo mandó).
class RelayMail {
  const RelayMail(this.id, this.fromInbox, this.data);
  final String id;
  final String fromInbox;
  final String data;
}

/// Conexión con el servidor de reenvío (ver `relay/lib/relay.dart`).
///
/// El servidor solo une túneles y guarda buzones: todo lo que pasa por aquí ya va
/// cifrado de extremo a extremo (la [SecureSession] corre por encima del túnel, y el
/// buzón lleva sobres sellados). Se reconecta solo, con espera creciente.
class RelayClient extends ChangeNotifier {
  RelayClient({required this.url, required this.token});

  /// `wss://servidor/relay`.
  final String url;

  /// Secreto de este dispositivo (hex): quien lo tiene recibe lo de su buzón.
  final String token;

  void Function(Wire wire, String fromInbox)? onIncoming;
  void Function(RelayMail mail)? onMail;

  /// Buzón de este dispositivo (SHA-256 del token), público: es su "dirección".
  String? inbox;
  bool get connected => _ready;
  String? lastError;

  /// El servidor es solo con invitación y este dispositivo aún no está autorizado:
  /// sigue conectado, esperando.
  bool get pending => _pending;
  bool _pending = false;

  /// `open` (servidor abierto), `member` u `owner` (administrador). `null` sin conexión.
  String? role;
  bool get isOwner => role == 'owner';
  bool get isOpen => role == 'open';

  /// Respuestas a las órdenes de acceso, por tipo (una de cada a la vez).
  final _asks = <String, Completer<Map<String, Object?>?>>{};

  WebSocketChannel? _ch;
  StreamSubscription<dynamic>? _sub;
  bool _ready = false;
  bool _stopped = true;
  int _backoff = 1;
  Timer? _retry;
  final _wires = <String, _RelayWire>{};
  final _dials = <String, Completer<bool>>{};
  final _posts = <String, Completer<bool>>{};
  static final _rng = Random.secure();

  static String newToken() => _hex(List.generate(32, (_) => _rng.nextInt(256)));

  void start() {
    if (!_stopped) return;
    _stopped = false;
    _connect();
  }

  /// El buzón propio sin esperar al servidor: es SHA-256 del token, igual que allí.
  Future<String> ownInbox() async {
    if (inbox != null) return inbox!;
    final h = await Sha256().hash(utf8.encode(token));
    return _hex(h.bytes);
  }

  /// Al volver a primer plano: si se perdió la conexión, reintenta ya, sin esperar
  /// la pausa creciente entre intentos. Si sigue conectado, no toca nada.
  /// [force]: también si hay conexión pero el servidor aún no la ha aceptado
  /// (puede ser una que se quedó colgada).
  void wake({bool force = false}) {
    if (_stopped || _ready) return;
    if (_ch != null && !force) return;
    _retry?.cancel();
    _backoff = 1;
    if (_ch != null) {
      unawaited(_teardown().then((_) => _connect()));
    } else {
      _connect();
    }
  }

  Future<void> stop() async {
    _stopped = true;
    _retry?.cancel();
    await _teardown();
  }

  Future<void> _connect() async {
    if (_stopped) return;
    try {
      final ch = WebSocketChannel.connect(Uri.parse(url));
      await ch.ready.timeout(const Duration(seconds: 8));
      if (_stopped) {
        await ch.sink.close();
        return;
      }
      _ch = ch;
      _sub = ch.stream.listen(
        _onMessage,
        onDone: _onLost,
        onError: (_) => _onLost(),
      );
      ch.sink.add(jsonEncode({'t': 'hello', 'token': token}));
    } catch (e) {
      lastError = 'Server non raggiungibile';
      notifyListeners();
      _scheduleRetry();
    }
  }

  void _scheduleRetry() {
    if (_stopped) return;
    _retry?.cancel();
    _retry = Timer(Duration(seconds: _backoff), _connect);
    _backoff = min(_backoff * 2, 30);
  }

  void _onLost() {
    _teardown();
    _scheduleRetry();
  }

  Future<void> _teardown() async {
    final was = _ready;
    _ready = false;
    _pending = false;
    for (final c in _asks.values) {
      if (!c.isCompleted) c.complete(null);
    }
    _asks.clear();
    await _sub?.cancel();
    _sub = null;
    try {
      await _ch?.sink.close().timeout(const Duration(seconds: 1));
    } catch (_) {}
    _ch = null;
    for (final w in _wires.values.toList()) {
      w._end();
    }
    _wires.clear();
    for (final c in _dials.values) {
      if (!c.isCompleted) c.complete(false);
    }
    _dials.clear();
    for (final c in _posts.values) {
      if (!c.isCompleted) c.complete(false);
    }
    _posts.clear();
    if (was) notifyListeners();
  }

  void _send(Object m) {
    try {
      _ch?.sink.add(m);
    } catch (_) {}
  }

  void _onMessage(dynamic m) {
    if (m is String) {
      final j = (jsonDecode(m) as Map).cast<String, Object?>();
      final cid = j['cid'] as String?;
      switch (j['t']) {
        case 'ready':
          inbox = j['inbox'] as String;
          role = j['role'] as String? ?? 'open';
          _ready = true;
          _pending = false;
          _backoff = 1;
          lastError = null;
          _answer('ready', j);
          notifyListeners();
        case 'pending':
          inbox = j['inbox'] as String;
          role = null;
          _pending = true;
          _backoff = 1;
          lastError = null;
          notifyListeners();
        case 'denied':
          // A la orden que esperaba (entrar con un código o una de administrador).
          for (final k in ['ready', 'invite', 'members', 'revoked']) {
            if (_asks.containsKey(k)) {
              _answer(k, j);
              break;
            }
          }
        case 'admitted' || 'invite' || 'members' || 'revoked':
          _answer(j['t'] as String, j);
        case 'incoming':
          final w = _RelayWire(this, cid!);
          _wires[cid] = w;
          onIncoming?.call(w, j['from'] as String? ?? '');
        case 'open':
          _dials.remove(cid)?.complete(true);
        case 'closed':
          _dials.remove(cid)?.complete(false);
          _wires.remove(cid)?._end();
        case 'posted':
          _posts.remove(j['id'])?.complete(true);
        case 'rejected':
          _posts.remove(j['id'])?.complete(false);
        case 'mail':
          onMail?.call(
            RelayMail(
              j['id'] as String,
              j['from'] as String? ?? '',
              j['data'] as String,
            ),
          );
      }
      return;
    }
    if (m is List<int>) {
      final b = m is Uint8List ? m : Uint8List.fromList(m);
      if (b.length < 9) return;
      final cid = _hex(b.sublist(1, 9));
      final payload = b.sublist(9);
      _wires[cid]?._deliver(b[0] == 1 ? utf8.decode(payload) : payload);
    }
  }

  /// Abre un túnel con el dispositivo del buzón [to]. `null` si no está conectado.
  Future<Wire?> dial(String to) async {
    if (!_ready) return null;
    final cid = _hex(List.generate(8, (_) => _rng.nextInt(256)));
    final w = _RelayWire(this, cid);
    _wires[cid] = w;
    final c = Completer<bool>();
    _dials[cid] = c;
    _send(jsonEncode({'t': 'dial', 'to': to, 'cid': cid}));
    final ok = await c.future.timeout(
      const Duration(seconds: 8),
      onTimeout: () => false,
    );
    if (!ok) {
      _dials.remove(cid);
      _wires.remove(cid);
      return null;
    }
    return w;
  }

  /// Deja [data] (ya sellado) en el buzón [to]. `true` si el servidor lo guardó.
  Future<bool> post(String to, String data) async {
    if (!_ready) return false;
    final id = _hex(List.generate(8, (_) => _rng.nextInt(256)));
    final c = Completer<bool>();
    _posts[id] = c;
    _send(jsonEncode({'t': 'post', 'to': to, 'id': id, 'data': data}));
    return c.future.timeout(
      const Duration(seconds: 20),
      onTimeout: () => false,
    );
  }

  void ack(String id) => _send(jsonEncode({'t': 'ack', 'id': id}));

  // ------------------------------------------------------------ acceso al servidor

  void _answer(String t, Map<String, Object?> j) {
    final c = _asks.remove(t);
    if (c != null && !c.isCompleted) c.complete(j);
  }

  Future<Map<String, Object?>?> _ask(
    String answer,
    Map<String, Object?> message,
  ) async {
    if (_ch == null) return null;
    final c = _asks[answer] ??= Completer<Map<String, Object?>?>();
    _send(jsonEncode(message));
    return c.future.timeout(
      const Duration(seconds: 10),
      onTimeout: () {
        _asks.remove(answer);
        return null;
      },
    );
  }

  /// Entrar como administrador con el código del servidor (`ADMIN_CODE`).
  Future<bool> claim(String code) async =>
      (await _ask('ready', {'t': 'claim', 'code': code}))?['t'] == 'ready';

  /// Entrar con una invitación (de un solo uso).
  Future<bool> redeem(String code) async {
    if (_ready) return true;
    return (await _ask('ready', {'t': 'redeem', 'code': code}))?['t'] ==
        'ready';
  }

  /// Autorizar otro buzón (un dispositivo propio, al enlazarlo).
  Future<bool> admit(String inbox) async {
    if (!_ready || isOpen) return _ready;
    return (await _ask('admitted', {'t': 'admit', 'inbox': inbox}))?['t'] ==
        'admitted';
  }

  /// Una invitación nueva para otra persona: el código, o `null` si no se puede
  /// (solo el administrador invita).
  Future<String?> createInvite() async {
    if (!_ready) return null;
    final r = await _ask('invite', {'t': 'invite'});
    return r?['t'] == 'invite' ? r!['code'] as String? : null;
  }

  /// Quién usa el servidor (solo el administrador).
  Future<List<Map<String, Object?>>?> members() async {
    if (!_ready) return null;
    final r = await _ask('members', {'t': 'members'});
    if (r?['t'] != 'members') return null;
    return [
      for (final m in (r!['list'] as List?) ?? const [])
        (m as Map).cast<String, Object?>(),
    ];
  }

  /// Quitar el acceso a un buzón (y a lo que él autorizó).
  Future<bool> revoke(String inbox) async =>
      (await _ask('revoked', {'t': 'revoke', 'inbox': inbox}))?['t'] ==
      'revoked';

  void _sendFrame(String cid, Object message) {
    final isText = message is String;
    final payload = isText ? utf8.encode(message) : message as List<int>;
    final out = BytesBuilder(copy: false)
      ..addByte(isText ? 1 : 0)
      ..add(_unhex(cid))
      ..add(payload);
    _send(out.toBytes());
  }

  void _closeTunnel(String cid) {
    if (_wires.remove(cid) != null) {
      _send(jsonEncode({'t': 'close', 'cid': cid}));
    }
  }

  static String _hex(List<int> b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  static List<int> _unhex(String s) => [
    for (var i = 0; i < s.length; i += 2)
      int.parse(s.substring(i, i + 2), radix: 16),
  ];

  @override
  void dispose() {
    stop();
    super.dispose();
  }
}

/// Un túnel por el servidor, visto como un [Wire] más.
class _RelayWire implements Wire {
  _RelayWire(this._client, this.cid);

  final RelayClient _client;
  final String cid;
  final _in = StreamController<Object>();

  @override
  Stream<Object> get incoming => _in.stream;

  void _deliver(Object m) {
    if (!_in.isClosed) _in.add(m);
  }

  void _end() {
    if (!_in.isClosed) _in.close();
  }

  @override
  void send(Object message) {
    if (!_in.isClosed) _client._sendFrame(cid, message);
  }

  @override
  Future<void> close() async {
    _client._closeTunnel(cid);
    _end();
  }
}
