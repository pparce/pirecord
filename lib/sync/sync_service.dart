import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/record.dart';
import '../data/store.dart';
import 'lan_server.dart';
import 'mailbox.dart';
import 'pairing.dart';
import 'relay_client.dart';
import 'secure_channel.dart';
import 'share_service.dart';
import 'wire.dart';

/// Un dispositivo enlazado con este.
class Peer {
  Peer({
    required this.id,
    required this.name,
    required this.platform,
    required this.publicKey,
    this.addrs = const [],
    this.lastSeen = 0,
    this.inbox,
  });

  final String id;
  String name;
  final String platform;
  final String publicKey; // base64, fijada al enlazar
  List<String> addrs;
  int lastSeen;

  /// Su buzón en el servidor de reenvío (para encontrarlo por internet).
  String? inbox;

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'platform': platform,
    'pk': publicKey,
    'addrs': addrs,
    'seen': lastSeen,
    'inbox': ?inbox,
  };

  static Peer fromJson(Map<String, Object?> j) => Peer(
    id: j['id'] as String,
    name: j['name'] as String? ?? '',
    platform: j['platform'] as String? ?? '',
    publicKey: j['pk'] as String,
    addrs: ((j['addrs'] as List?) ?? const []).cast<String>(),
    lastSeen: (j['seen'] as num?)?.toInt() ?? 0,
    inbox: j['inbox'] as String?,
  );
}

/// Sincronización entre dispositivos: directa en la red local y, por internet, a
/// través de un servidor de reenvío que solo ve bytes cifrados.
///
/// Topología en estrella: el móvil es el **principal** (hub). Abre un servidor en la
/// red local; el escritorio y la web son **satélites** que solo hablan con él. Un
/// cambio hecho en un satélite va al móvil, y el móvil lo reenvía a los demás
/// satélites conectados. Si el móvil no está, el satélite sigue trabajando en local
/// y entrega lo pendiente al reconectar.
///
/// Todo viaja dentro de una [SecureSession] (cifrado de extremo a extremo, claves
/// fijadas al enlazar). Un dispositivo nuevo solo entra si el móvil escanea su QR y
/// alguien lo aprueba en el móvil con huella / PIN.
///
/// Por internet: cada dispositivo mantiene una conexión con el servidor de reenvío
/// ([RelayClient]) y se encuentran por su buzón. Primero se prueba la red local; si no,
/// un túnel por el servidor, y la [SecureSession] va por dentro igual. Si el otro no
/// está conectado, los cambios se le dejan en su buzón en sobres sellados ([Mailbox])
/// y los recoge al conectarse: no hace falta que los dos estén abiertos a la vez.
/// Por qué no se ha podido enlazar un dispositivo ya aprobado.
enum PairingProblem {
  /// Solo red local, y no contesta (casi siempre, su cortafuegos u otra Wi-Fi).
  lanBlocked,

  /// Su QR es de un servidor distinto del de este teléfono.
  otherServer,

  /// Este teléfono no llega al servidor de reenvío.
  serverDown,

  /// El servidor funciona, pero el otro dispositivo no está conectado a él.
  deviceOffline,

  /// Contesta, pero no acepta (el código ya no es el que enseña).
  refused,
}

class PairingFailure implements Exception {
  const PairingFailure(this.problem);
  final PairingProblem problem;
  @override
  String toString() => 'PairingFailure: ${problem.name}';
}

class SyncService extends ChangeNotifier {
  SyncService(
    this.store,
    this.identity, {
    required this.isHub,
    this.webAsset,
    this.dial = ChannelWire.connect,
    this.listen = true,
  });

  final Store store;
  final Identity identity;
  final bool isHub;

  /// Notas compartidas con otras personas (solo en el móvil).
  late final ShareService? share = isHub
      ? ShareService(store, identity, () => _relay)
      : null;
  final Future<Uint8List?> Function(String path)? webAsset;

  /// Cómo se abre una conexión a `ip:puerto` (en los tests, un transporte en memoria).
  final Future<Wire?> Function(String address) dial;

  /// Si abre el servidor en la red local (en los tests, no).
  final bool listen;

  @visibleForTesting
  void acceptWire(Wire wire) => _onIncoming(wire);

  /// Direcciones que anuncia este dispositivo cuando no abre servidor (tests).
  @visibleForTesting
  List<String> testAddrs = const [];

  Future<List<String>> _currentAddrs() async =>
      listen ? (await _server?.addresses() ?? const []) : testAddrs;

  LanServer? _server;
  Timer? _reconnect;
  StreamSubscription<Change>? _changesSub;
  final _links = <String, _Link>{};
  final _connecting = <String>{};

  // Hub: enlaces aprobados en el móvil, a la espera de que el dispositivo conecte.
  final _approved = <String, Completer<List<int>>>{}; // clave pública → secreto
  final _pairedNow =
      <String, Completer<Peer>>{}; // id de dispositivo → resultado

  // Satélite: oferta de enlace que se está mostrando en el QR.
  PairingOffer? _offer;
  Completer<Peer>? _offerDone;

  List<String> _myAddrs = const [];
  String? lastError;

  RelayClient? _relay;
  RelayClient? get relay => _relay;
  bool _started = false;
  Timer? _mailTimer;
  bool _mailing = false;

  List<String> get myAddresses => _myAddrs;
  PairingOffer? get activeOffer => _offer;

  // ---------------------------------------------------------------- dispositivos

  List<Peer> get peers => [
    for (final p in ((store.meta['peers'] as Map?) ?? const {}).values)
      Peer.fromJson((p as Map).cast<String, Object?>()),
  ]..sort((a, b) => a.name.compareTo(b.name));

  Peer? peer(String id) {
    final raw = (store.meta['peers'] as Map?)?[id];
    return raw == null
        ? null
        : Peer.fromJson((raw as Map).cast<String, Object?>());
  }

  /// En un satélite, el móvil con el que está enlazado.
  Peer? get hub => isHub ? null : (peers.isEmpty ? null : peers.first);

  /// La persona de este dispositivo (la de su principal: el móvil), para firmar
  /// lo que escribe, como los comentarios. Sin enlazar, este mismo.
  ({String id, String name}) get person {
    final h = hub;
    return h == null
        ? (id: identity.id, name: identity.name)
        : (id: h.id, name: h.name);
  }

  bool isOnline(String peerId) => _links[peerId]?.ready ?? false;

  void _savePeer(Peer p) {
    final map = Map<String, Object?>.from(
      (store.meta['peers'] as Map?) ?? const {},
    );
    if (!isHub) map.clear(); // un satélite solo tiene un principal
    map[p.id] = p.toJson();
    store.meta['peers'] = map;
    store.scheduleSave();
    notifyListeners();
  }

  void _removePeer(String id) {
    final map = Map<String, Object?>.from(
      (store.meta['peers'] as Map?) ?? const {},
    )..remove(id);
    store.meta['peers'] = map;
    final cursors = Map<String, Object?>.from(
      (store.meta['cursors'] as Map?) ?? const {},
    )..remove(id);
    store.meta['cursors'] = cursors;
    store.scheduleSave();
    notifyListeners();
  }

  int _cursor(String peerId) =>
      ((store.meta['cursors'] as Map?)?[peerId] as num?)?.toInt() ?? 0;

  void _setCursor(String peerId, int value) {
    final cursors = Map<String, Object?>.from(
      (store.meta['cursors'] as Map?) ?? const {},
    );
    if (((cursors[peerId] as num?)?.toInt() ?? 0) >= value) return;
    cursors[peerId] = value;
    store.meta['cursors'] = cursors;
  }

  // ---------------------------------------------------------------- estado

  /// Hasta qué secuencia nuestra ha confirmado tener ese dispositivo.
  int acked(String peerId) =>
      ((store.meta['acked'] as Map?)?[peerId] as num?)?.toInt() ?? 0;

  /// Lo que ya hemos dejado en su buzón (o mandado en vivo), confirmado o no.
  int mailedTo(String peerId) => _mailed(peerId);

  void _setAcked(String peerId, int value) {
    if (value > store.seq) value = store.seq;
    final m = Map<String, Object?>.from(
      (store.meta['acked'] as Map?) ?? const {},
    );
    if (((m[peerId] as num?)?.toInt() ?? 0) >= value) return;
    m[peerId] = value;
    store.meta['acked'] = m;
    if (!isHub && peerId == hub?.id) _prunePending();
    store.scheduleSave();
    notifyListeners();
  }

  /// En un satélite: registros cambiados aquí que el móvil aún no ha confirmado
  /// (id → secuencia del último cambio).
  Map<String, int> get _pending => {
    for (final e in ((store.meta['pending'] as Map?) ?? const {}).entries)
      e.key as String: (e.value as num).toInt(),
  };

  void _markPending(Rec r) {
    final m = _pending..[r.id] = r.seq;
    store.meta['pending'] = m;
    _pendingObjs = null;
  }

  void _prunePending() {
    final h = hub;
    if (h == null) return;
    final upto = acked(h.id);
    final m = _pending..removeWhere((_, seq) => seq <= upto);
    store.meta['pending'] = m;
    _pendingObjs = null;
  }

  Set<String>? _pendingObjs;

  /// Notas con cambios hechos aquí que el móvil aún no tiene confirmados (por el
  /// propio objeto o por alguno de sus bloques). Vacío en el móvil.
  Set<String> get pendingObjects {
    if (isHub) return const {};
    return _pendingObjs ??= {
      for (final id in _pending.keys)
        switch (store.get(id)) {
          final r? when r['type'] == 'block' => r['parent'] as String? ?? id,
          _ => id,
        },
    };
  }

  /// Cambios hechos aquí pendientes de confirmar por el móvil.
  int get pendingCount => isHub ? 0 : _pending.length;

  /// De esos, cuántos ni siquiera han salido (ni en vivo ni al buzón).
  int get unsentCount {
    final h = hub;
    if (isHub || h == null) return 0;
    final sent = _mailed(h.id);
    return _pending.values.where((seq) => seq > sent).length;
  }

  /// Último contacto con el móvil (milisegundos), o `null` si nunca.
  int? get lastHubContact {
    final h = hub;
    if (h == null || h.lastSeen == 0) return null;
    return h.lastSeen;
  }

  /// Fuerza un intento de conexión y de vaciar el buzón.
  /// «Sincronizza ora». Vuelve a pedir lo nuevo por cada enlace abierto; un
  /// enlace que no contesta en [_probe] (p. ej. tras suspender el ordenador, la
  /// conexión parece abierta pero está muerta) se cierra y se vuelve a conectar,
  /// por la red local o por el servidor. Devuelve si al final el móvil (en un
  /// satélite) o algún dispositivo (en el móvil) está conectado.
  ///
  /// Corre en el servicio, no en quien la pide: se puede cerrar la hoja y seguir
  /// usando la app. Pedirla otra vez mientras va devuelve la misma ([syncing]).
  Future<bool> syncNow() => _syncing ??= _syncNow().whenComplete(() {
    _syncing = null;
    notifyListeners();
  });

  Future<bool>? _syncing;

  /// Si hay un «Sincronizza ora» en marcha.
  bool get syncing => _syncing != null;

  Future<bool> _syncNow() async {
    final asked = DateTime.now();
    final probing = <_Link>[];
    for (final l in _links.values.toList()) {
      if (l.session.isClosed) {
        _drop(l);
      } else if (l.ready) {
        probing.add(l);
        unawaited(l.session.send({'t': 'sync', 'since': _cursor(l.peerId)}));
      }
    }
    _relay?.wake(force: true);
    _tryConnectAll();
    _scheduleMail(immediate: true);
    notifyListeners();
    // Los que no contestan, fuera, y a reconectar.
    final deadline = asked.add(_probe);
    while (DateTime.now().isBefore(deadline) &&
        probing.any((l) => l.heard.isBefore(asked))) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    for (final l in probing) {
      if (l.heard.isBefore(asked)) _drop(l);
    }
    _tryConnectAll();
    // Un rato para que la reconexión llegue a buen puerto.
    final until = DateTime.now().add(const Duration(seconds: 6));
    while (DateTime.now().isBefore(until) && !_anyOnline) {
      await Future<void>.delayed(const Duration(milliseconds: 250));
    }
    _scheduleMail(immediate: true);
    notifyListeners();
    return _anyOnline;
  }

  static const _probe = Duration(seconds: 4);

  bool get _anyOnline {
    final h = hub;
    if (!isHub) return h != null && isOnline(h.id);
    return peers.any((p) => isOnline(p.id));
  }

  /// Cierra un enlace que ya no sirve (el siguiente intento abre otro).
  void _drop(_Link l) {
    if (identical(_links[l.peerId], l)) _links.remove(l.peerId);
    unawaited(l.sub?.cancel());
    unawaited(l.session.close());
  }

  // ---------------------------------------------------------------- arranque

  Future<void> start() async {
    if (listen) {
      _server ??= await LanServer.start(
        onConnection: _onIncoming,
        webAsset: webAsset,
      );
    }
    _myAddrs = await _currentAddrs();
    _started = true;
    _relay?.start();
    _changesSub ??= store.changes.listen(_onLocalChange);
    share?.start();
    _reconnect ??= Timer.periodic(
      const Duration(seconds: 5),
      (_) => _tryConnectAll(),
    );
    _tryConnectAll();
    notifyListeners();
  }

  /// Al volver a primer plano: las direcciones pueden haber cambiado.
  Future<void> resume() async {
    if (_reconnect == null) return start();
    if (isHub && listen) {
      // iOS / Android pueden cerrar el servidor local en segundo plano: se reabre. Lo
      // demás se queda: los enlaces muertos se cierran solos y se reconectan, y cortar
      // la conexión con el servidor de reenvío rompería un enlace por QR a medias.
      await _server?.close();
      _server = await LanServer.start(
        onConnection: _onIncoming,
        webAsset: webAsset,
      );
    }
    _relay?.wake();
    _myAddrs = await _currentAddrs();
    _tryConnectAll();
    notifyListeners();
  }

  Future<void> stop() async {
    _started = false;
    _reconnect?.cancel();
    _reconnect = null;
    _mailTimer?.cancel();
    await _relay?.stop();
    for (final l in _links.values.toList()) {
      await l.session.close();
    }
    _links.clear();
    await _server?.close();
    _server = null;
    notifyListeners();
  }

  @override
  void dispose() {
    _changesSub?.cancel();
    stop();
    _relay?.removeListener(_onRelayChanged);
    super.dispose();
  }

  // ---------------------------------------------------------------- servidor de reenvío

  /// Usa el servidor de reenvío de [url] (`wss://…/relay`), o ninguno si es `null` o
  /// vacío. El token del buzón se crea una vez y se guarda cifrado con lo demás.
  Future<void> useRelay(String? url) async {
    final clean = url?.trim() ?? '';
    store.meta['relayUrl'] = clean;
    store.scheduleSave();
    if (_relay?.url == clean) return;
    final old = _relay;
    old?.removeListener(_onRelayChanged);
    await old?.stop();
    _relay = null;
    if (clean.isNotEmpty) {
      final token =
          store.meta['relayToken'] as String? ?? RelayClient.newToken();
      store.meta['relayToken'] = token;
      final r = RelayClient(url: clean, token: token)
        ..onIncoming = ((wire, _) => _onIncoming(wire))
        ..onMail = _onMail;
      r.addListener(_onRelayChanged);
      _relay = r;
      if (_started) r.start();
    }
    notifyListeners();
  }

  bool _relayWasConnected = false;

  void _onRelayChanged() {
    final now = _relay?.connected ?? false;
    if (now && !_relayWasConnected) {
      _tryConnectAll();
      _scheduleMail(immediate: true);
      if (isHub) unawaited(_admitPeers());
      share?.schedule(immediate: true);
    }
    _relayWasConnected = now;
    notifyListeners();
  }

  /// En un servidor solo con invitación, el móvil autoriza a sus dispositivos
  /// enlazados (al enlazarlos, y por si se activó el control después).
  Future<void> _admitPeers() async {
    final r = _relay;
    if (r == null || r.isOpen) return;
    for (final p in peers) {
      final inbox = p.inbox;
      if (inbox != null) await r.admit(inbox);
    }
  }

  /// Entrar como administrador del servidor con su código.
  Future<bool> claimRelay(String code) async {
    final r = _relay;
    if (r == null) return false;
    // Recién elegido el servidor (desde su QR): esperar a que conteste al saludo.
    final end = DateTime.now().add(const Duration(seconds: 10));
    while (!r.connected && !r.pending && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    if (r.isOwner) return true;
    final ok = await r.claim(code);
    if (ok) await _admitPeers();
    notifyListeners();
    return ok;
  }

  Future<bool> _relayReady({Duration wait = const Duration(seconds: 8)}) async {
    final r = _relay;
    if (r == null) return false;
    final end = DateTime.now().add(wait);
    while (!r.connected && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    return r.connected;
  }

  /// Direcciones donde probar a un dispositivo enlazado. En la web, la primera es el
  /// propio origen de la página (el móvil sirve la app web).
  List<String> _candidates(Peer p) => [
    if (kIsWeb && !isHub && _webOrigin != null) _webOrigin!,
    ...p.addrs,
  ];

  static String? get _webOrigin {
    if (!kIsWeb) return null;
    final u = Uri.base;
    if (u.scheme != 'http' || u.host.isEmpty) return null;
    return '${u.host}:${u.hasPort ? u.port : 80}';
  }

  void _tryConnectAll() {
    for (final p in peers) {
      if (!_links.containsKey(p.id) && !_connecting.contains(p.id)) {
        unawaited(_connectTo(p));
      }
    }
  }

  Future<void> _connectTo(Peer p) async {
    _connecting.add(p.id);
    try {
      for (final addr in _candidates(p).toSet()) {
        if (_links.containsKey(p.id)) return;
        final wire = await dial(addr);
        if (wire == null) continue;
        try {
          final s = await SecureSession.initiate(
            wire,
            identity,
            mode: 'resume',
            expectedPeerKey: base64Decode(p.publicKey),
            finExtra: _finInfo(),
          );
          if (s.peer.id != p.id) {
            await s.close();
            continue;
          }
          _adopt(s, p);
          return;
        } on HandshakeRejected catch (e) {
          lastError = e.reason;
        } catch (_) {}
      }
      // Por internet, a través del servidor de reenvío.
      final inbox = p.inbox;
      final r = _relay;
      if (inbox != null &&
          r != null &&
          r.connected &&
          !_links.containsKey(p.id)) {
        final wire = await r.dial(inbox);
        if (wire != null) {
          try {
            final s = await SecureSession.initiate(
              wire,
              identity,
              mode: 'resume',
              expectedPeerKey: base64Decode(p.publicKey),
              finExtra: _finInfo(),
            );
            if (s.peer.id == p.id) {
              _adopt(s, p);
            } else {
              await s.close();
            }
          } on HandshakeRejected catch (e) {
            lastError = e.reason;
          } catch (_) {}
        }
      }
    } finally {
      _connecting.remove(p.id);
    }
  }

  Map<String, Object?> _finInfo() => {
    'name': identity.name,
    'addrs': _myAddrs,
    'hub': isHub,
    if (_relay?.inbox != null) 'inbox': _relay!.inbox,
    if (_relay != null) 'relay': _relay!.url,
  };

  // ---------------------------------------------------------------- conexiones entrantes

  void _onIncoming(Wire wire) {
    unawaited(() async {
      try {
        final s = await SecureSession.respond(
          wire,
          identity,
          decide: _decide,
          finExtra: _finInfo(),
        );
        if (s.peer.mode == 'pair') {
          _completePairing(s);
        } else {
          final p = peer(s.peer.id);
          if (p == null || p.publicKey != s.peer.staticKeyB64) {
            await s.close();
            return;
          }
          _adopt(s, p);
        }
      } on HandshakeRejected catch (e) {
        lastError = e.reason;
      } catch (_) {}
    }());
  }

  Future<({bool accept, List<int>? pairSecret})> _decide(Hello h) async {
    if (h.mode == 'resume') {
      final p = peer(h.id);
      final ok = p != null && p.publicKey == h.staticKeyB64;
      return (accept: ok, pairSecret: null);
    }
    if (h.mode != 'pair') return (accept: false, pairSecret: null);

    if (isHub) {
      // El dispositivo nuevo se ha conectado; solo seguimos si en el móvil se ha
      // escaneado su QR y se ha aprobado con huella / PIN (o se hace en 3 minutos).
      final c = _approved.putIfAbsent(h.staticKeyB64, Completer<List<int>>.new);
      try {
        final secret = await c.future.timeout(const Duration(minutes: 3));
        return (accept: true, pairSecret: secret);
      } on TimeoutException {
        _approved.remove(h.staticKeyB64);
        return (accept: false, pairSecret: null);
      }
    }

    // Satélite: solo se acepta un enlace mientras se muestra el QR, y solo del móvil.
    final offer = _offer;
    final fromHub = h.platform == 'android' || h.platform == 'ios';
    if (offer == null || !fromHub) return (accept: false, pairSecret: null);
    return (accept: true, pairSecret: offer.secret);
  }

  // ---------------------------------------------------------------- enlazar (móvil)

  /// Aprobado en el móvil (tras escanear el QR y autenticarse): completa el enlace con
  /// el dispositivo de la oferta. Devuelve el dispositivo enlazado o lanza si no llega.
  /// Si no se consigue en [timeout], lanza un [PairingFailure] con el motivo.
  Future<Peer> approve(PairingOffer offer, {Duration? timeout}) async {
    assert(isHub);
    // Solo por la red local se sabe enseguida; por internet, el otro puede estar
    // aún conectándose al servidor.
    final limit =
        timeout ?? Duration(seconds: offer.inbox == null ? 25 : 45);
    final until = DateTime.now().add(limit);
    var lanReached = false, relayReady = false, relayReached = false;
    final done = _pairedNow.putIfAbsent(offer.deviceId, Completer<Peer>.new);
    final approved = _approved.putIfAbsent(
      offer.publicKey,
      Completer<List<int>>.new,
    );
    if (!approved.isCompleted) approved.complete(offer.secret);

    // Si el móvil aún no usa servidor de reenvío, adopta el del dispositivo nuevo.
    if (_relay == null && offer.relay != null) await useRelay(offer.relay);

    Future<void> pairOver(Wire wire) async {
      try {
        final s = await SecureSession.initiate(
          wire,
          identity,
          mode: 'pair',
          expectedPeerKey: base64Decode(offer.publicKey),
          pairSecret: offer.secret,
          finExtra: _finInfo(),
        );
        _completePairing(s, offerName: offer.name);
      } catch (_) {}
    }

    // Por internet: túnel al buzón del dispositivo nuevo.
    if (offer.inbox != null) {
      // Se reintenta mientras dure la aprobación: el otro puede estar aún
      // conectándose al servidor, o haberse cortado la red un momento.
      unawaited(() async {
        while (!done.isCompleted && DateTime.now().isBefore(until)) {
          if (await _relayReady()) {
            relayReady = true;
            // Que el servidor lo deje entrar (si es solo con invitación).
            await _relay!.admit(offer.inbox!);
            final wire = await _relay!.dial(offer.inbox!);
            if (wire != null) {
              relayReached = true;
              await pairOver(wire);
            }
          }
          if (done.isCompleted) return;
          await Future<void>.delayed(const Duration(seconds: 2));
        }
      }());
    }

    // Si el dispositivo escucha (escritorio), el móvil también llama él: lo que
    // llegue antes gana; el otro intento se descarta.
    // A todas sus direcciones a la vez (puede tener varias redes: Docker, VPN…) y
    // repitiendo: la Wi-Fi puede tardar en contestar.
    unawaited(() async {
      while (offer.addrs.isNotEmpty &&
          !done.isCompleted &&
          DateTime.now().isBefore(until)) {
        final wires = [
          for (final w in await Future.wait(offer.addrs.map(dial))) ?w,
        ];
        for (final w in wires.skip(1)) {
          unawaited(w.close());
        }
        if (wires.isNotEmpty) {
          lanReached = true;
          if (done.isCompleted) {
            unawaited(wires.first.close());
            return;
          }
          await pairOver(wires.first);
        }
        if (done.isCompleted) return;
        await Future<void>.delayed(const Duration(seconds: 2));
      }
    }());

    try {
      return await done.future.timeout(limit);
    } on TimeoutException {
      throw PairingFailure(
        lanReached || relayReached
            ? PairingProblem.refused
            : offer.inbox == null
            ? PairingProblem.lanBlocked
            : offer.relay != null && offer.relay != _relay?.url
            ? PairingProblem.otherServer
            : !relayReady
            ? PairingProblem.serverDown
            : PairingProblem.deviceOffline,
      );
    } finally {
      _pairedNow.remove(offer.deviceId);
      _approved.remove(offer.publicKey);
    }
  }

  void _completePairing(SecureSession s, {String? offerName}) {
    final fin = s.peerFin;
    final p = Peer(
      id: s.peer.id,
      name: (fin['name'] as String?) ?? offerName ?? s.peer.name,
      platform: s.peer.platform,
      publicKey: s.peer.staticKeyB64,
      addrs: ((fin['addrs'] as List?) ?? const []).cast<String>(),
      lastSeen: DateTime.now().millisecondsSinceEpoch,
      inbox: fin['inbox'] as String?,
    );
    if (isHub) {
      final waiting = _pairedNow[p.id];
      if (waiting == null || waiting.isCompleted) {
        // La segunda de dos conexiones cruzadas del mismo enlace: la regla de
        // _adopt decide cuál se queda (igual en los dos lados). Cualquier otra cosa
        // no se aprobó en el móvil y se descarta.
        if (peer(p.id)?.publicKey == p.publicKey) {
          _adopt(s, p);
        } else {
          s.close();
        }
        return;
      }
      _savePeer(p);
      waiting.complete(p);
    } else {
      final done = _offerDone;
      if (_offer == null) {
        if (hub?.id == p.id && hub?.publicKey == p.publicKey) {
          _adopt(s, p);
        } else {
          s.close();
        }
        return;
      }
      _offer = null;
      _offerDone = null;
      // Al cambiar de móvil, lo recibido del anterior no cuenta como recibido de este.
      store.meta['cursors'] = <String, Object?>{};
      _savePeer(p);
      done?.complete(p);
    }
    _adopt(s, p);
  }

  // ---------------------------------------------------------------- enlazar (satélite)

  /// Empieza a mostrar un QR de enlace. Mientras tanto, si se conoce la dirección del
  /// móvil (la web servida por él, o escrita a mano), se le llama para esperar ahí
  /// la aprobación.
  Future<PairingOffer> startPairing({String? hubAddress}) async {
    assert(!isHub);
    _myAddrs = await _currentAddrs();
    // Con servidor de reenvío, el QR lleva el buzón: el móvil nos encuentra por internet.
    // El buzón va siempre (no depende de estar ya conectados: el móvil puede escanear
    // cuando la conexión acabe de llegar).
    if (_relay != null) await _relayReady(wait: const Duration(seconds: 5));
    final r = _relay;
    final inbox = r == null ? null : await r.ownInbox();
    _offer = PairingOffer(
      deviceId: identity.id,
      name: identity.name,
      platform: identity.platform,
      publicKey: identity.publicKeyB64,
      secret: PairingOffer.newSecret(),
      addrs: _myAddrs,
      inbox: inbox,
      relay: r?.url,
    );
    _offerDone = Completer<Peer>();
    notifyListeners();
    final target = hubAddress ?? _webOrigin;
    if (target != null) unawaited(_dialHubForPairing(target));
    return _offer!;
  }

  Future<Peer>? get pairingResult => _offerDone?.future;

  Future<void> dialHub(String address) => _dialHubForPairing(address);

  Future<void> _dialHubForPairing(String address) async {
    final offer = _offer;
    if (offer == null) return;
    final wire = await dial(address);
    if (wire == null) {
      lastError = 'Telefono non raggiungibile su $address';
      notifyListeners();
      return;
    }
    try {
      final s = await SecureSession.initiate(
        wire,
        identity,
        mode: 'pair',
        pairSecret: offer.secret,
        finExtra: _finInfo(),
        helloTimeout: const Duration(minutes: 3),
      );
      if (s.peer.platform != 'android' && s.peer.platform != 'ios') {
        await s.close();
        return;
      }
      _completePairing(s);
    } catch (_) {}
  }

  void cancelPairing() {
    _offer = null;
    _offerDone = null;
    notifyListeners();
  }

  /// Satélite: dejar de estar enlazado con el móvil (los datos locales se quedan).
  /// Móvil: revocar un dispositivo; deja de poder conectar.
  Future<void> unlink(String peerId) async {
    final l = _links.remove(peerId);
    if (l != null) {
      if (isHub) await l.session.send({'t': 'revoked'});
      await l.session.close();
    }
    _removePeer(peerId);
  }

  // ---------------------------------------------------------------- sesión en marcha

  void _adopt(SecureSession s, Peer p) {
    final existing = _links[p.id];
    if (existing != null && !existing.session.isClosed) {
      // Dos conexiones a la vez con el mismo dispositivo (cada uno llamó al otro):
      // ambos lados conservan la que abrió el de id menor. Si las dos las abrió
      // el mismo, gana la nueva: vuelve a llamar porque la vieja ya no le sirve
      // (p. ej. se quedó muerta al suspender el ordenador).
      final newOpener = s.isInitiator ? identity.id : p.id;
      final oldOpener = existing.session.isInitiator ? identity.id : p.id;
      if (newOpener != oldOpener && newOpener.compareTo(oldOpener) > 0) {
        s.close();
        return;
      }
      existing.session.close();
    }
    final link = _Link(s, p.id);
    _links[p.id] = link;

    final fin = s.peerFin;
    final addrs = ((fin['addrs'] as List?) ?? const []).cast<String>();
    if (addrs.isNotEmpty) p.addrs = addrs;
    if (fin['name'] is String) p.name = fin['name'] as String;
    if (fin['inbox'] is String) p.inbox = fin['inbox'] as String;
    p.lastSeen = DateTime.now().millisecondsSinceEpoch;
    _savePeer(p);
    // El satélite usa el mismo servidor de reenvío que su móvil.
    final hubRelay = fin['relay'];
    if (!isHub &&
        hubRelay is String &&
        hubRelay.isNotEmpty &&
        hubRelay != _relay?.url) {
      unawaited(useRelay(hubRelay));
    }

    link.sub = s.messages.listen(
      (m) => _onMessage(link, m),
      onDone: () {
        if (identical(_links[p.id], link)) _links.remove(p.id);
        notifyListeners();
      },
    );
    s.send({'t': 'sync', 'since': _cursor(p.id)});
    notifyListeners();
  }

  void _onMessage(_Link link, Map<String, Object?> m) {
    link.heard = DateTime.now();
    switch (m['t']) {
      case 'sync':
        final since = (m['since'] as num?)?.toInt() ?? 0;
        // Si el otro lado cree tener más de lo que hemos numerado nunca (p. ej. se
        // restableció este dispositivo), se le manda todo.
        final from = since > store.seq ? 0 : since;
        if (since <= store.seq) _setAcked(link.peerId, since);
        _sendBatch(link, store.since(from));
        _setMailed(link.peerId, store.seq);
        link.live = true;
        link.ready = true;
        notifyListeners();
      case 'recs':
        final recs = (m['recs'] as List?) ?? const [];
        for (final r in recs) {
          store.applyRemote(
            Rec.fromJson((r as Map).cast<String, Object?>()),
            link.peerId,
          );
        }
        final upto = (m['upto'] as num?)?.toInt();
        if (upto != null) {
          _setCursor(link.peerId, upto);
          // Confirmación: «ya tengo lo tuyo hasta aquí».
          link.session.send({'t': 'ack', 'upto': upto});
        }
        store.scheduleSave();
      case 'ack':
        final upto = (m['upto'] as num?)?.toInt();
        if (upto != null) _setAcked(link.peerId, upto);
      case 'revoked':
        _removePeer(link.peerId);
        link.session.close();
    }
  }

  /// Envía registros en tandas de ~256 KB, cada una con la secuencia hasta la que llega.
  void _sendBatch(_Link link, List<Rec> recs) {
    var batch = <Map<String, Object?>>[];
    var size = 0;
    var upto = 0;
    void flush() {
      link.session.send({'t': 'recs', 'recs': batch, 'upto': upto});
      batch = [];
      size = 0;
    }

    for (final r in recs) {
      final j = r.toJson();
      batch.add(j);
      upto = max(upto, r.seq);
      size += _approxSize(r);
      if (size > 256 * 1024) flush();
    }
    if (batch.isNotEmpty || recs.isEmpty) {
      upto = max(upto, store.seq);
      flush();
    }
  }

  static int _approxSize(Rec r) {
    var n = 64;
    for (final f in r.fields.values) {
      final v = f.value;
      n += 40 + (v is String ? v.length : 16);
    }
    return n;
  }

  void _onLocalChange(Change c) {
    if (!isHub && c.origin == null) {
      _markPending(c.rec);
      notifyListeners();
    }
    for (final link in _links.values) {
      if (!link.live || link.peerId == c.origin) continue;
      // Un satélite solo manda lo suyo al móvil; el móvil reenvía también lo que le
      // llega de un satélite a los demás.
      if (!isHub && c.origin != null) continue;
      link.session.send({
        't': 'recs',
        'recs': [c.rec.toJson()],
        'upto': c.rec.seq,
      });
      _setMailed(link.peerId, c.rec.seq);
    }
    // A quien no esté conectado ahora, por el buzón.
    if (isHub || c.origin == null) _scheduleMail();
  }

  // ---------------------------------------------------------------- buzón

  int _mailed(String peerId) =>
      ((store.meta['mailed'] as Map?)?[peerId] as num?)?.toInt() ?? 0;

  /// Hasta qué secuencia nuestra ya tiene (o tiene en su buzón) ese dispositivo.
  void _setMailed(String peerId, int value) {
    final m = Map<String, Object?>.from(
      (store.meta['mailed'] as Map?) ?? const {},
    );
    if (((m[peerId] as num?)?.toInt() ?? 0) >= value) return;
    m[peerId] = value;
    store.meta['mailed'] = m;
  }

  void _scheduleMail({bool immediate = false}) {
    if (_relay == null) return;
    _mailTimer?.cancel();
    _mailTimer = Timer(
      immediate ? Duration.zero : const Duration(seconds: 2),
      () => unawaited(flushMail()),
    );
  }

  /// Deja en el buzón de cada dispositivo desconectado lo que aún no tiene.
  Future<void> flushMail() async {
    final r = _relay;
    if (r == null || !r.connected || _mailing) return;
    _mailing = true;
    try {
      final targets = isHub ? peers : [?hub];
      for (final p in targets) {
        final inbox = p.inbox;
        if (inbox == null || (_links[p.id]?.live ?? false)) continue;
        final pending = store.since(_mailed(p.id));
        var i = 0;
        while (i < pending.length) {
          final chunk = <Rec>[];
          var size = 0;
          while (i < pending.length &&
              (chunk.isEmpty || size < 2 * 1024 * 1024)) {
            chunk.add(pending[i]);
            size += _approxSize(pending[i]);
            i++;
          }
          final sealed = await Mailbox.seal(
            identity,
            p.id,
            base64Decode(p.publicKey),
            {
              't': 'recs',
              'recs': [for (final x in chunk) x.toJson()],
              'upto': chunk.last.seq,
            },
          );
          if (!await r.post(inbox, sealed)) return;
          _setMailed(p.id, chunk.last.seq);
          store.scheduleSave();
          notifyListeners();
        }
      }
    } finally {
      _mailing = false;
    }
  }

  Future<void> _onMail(RelayMail mail) async {
    final sender = Mailbox.senderOf(mail.data);
    final p = sender == null ? null : peer(sender);
    if (p == null && share != null) {
      try {
        await share!.onMail(mail.data);
      } catch (e) {
        debugPrint('Condivisione: $e');
      }
      _relay?.ack(mail.id);
      return;
    }
    if (p != null) {
      final msg = await Mailbox.open(
        identity,
        base64Decode(p.publicKey),
        mail.data,
      );
      if (msg != null && msg['t'] == 'recs') {
        for (final x in (msg['recs'] as List?) ?? const []) {
          store.applyRemote(
            Rec.fromJson((x as Map).cast<String, Object?>()),
            p.id,
          );
        }
        store.scheduleSave();
        // Confirmación por el buzón: el satélite sabrá que el móvil lo tiene
        // aunque no lleguen a coincidir abiertos.
        final upto = (msg['upto'] as num?)?.toInt();
        final inbox = p.inbox;
        final r = _relay;
        if (upto != null && inbox != null && r != null && r.connected) {
          final sealed = await Mailbox.seal(
            identity,
            p.id,
            base64Decode(p.publicKey),
            {'t': 'ack', 'upto': upto},
          );
          await r.post(inbox, sealed);
        }
      } else if (msg != null && msg['t'] == 'ack') {
        final upto = (msg['upto'] as num?)?.toInt();
        if (upto != null) _setAcked(p.id, upto);
      }
    }
    // Lo que no es de un dispositivo enlazado, o no se puede abrir, se descarta.
    _relay?.ack(mail.id);
  }
}

class _Link {
  _Link(this.session, this.peerId);
  final SecureSession session;
  final String peerId;
  StreamSubscription<Map<String, Object?>>? sub;

  /// Ya ha pedido lo nuestro: a partir de aquí se le mandan los cambios en vivo.
  bool live = false;

  /// Cuándo llegó el último mensaje por este enlace.
  DateTime heard = DateTime.now();
  bool ready = false;
}
