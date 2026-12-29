/// Reenvío ciego para pnote.
///
/// No sabe nada de notas ni de claves: une dos dispositivos que se buscan y les pasa
/// bytes que ya van cifrados de extremo a extremo, y guarda mensajes cifrados para un
/// dispositivo que no está conectado (buzón). Si alguien se hace con este servidor, no
/// puede leer ni modificar nada: sin las claves de los dispositivos, solo hay ruido.
///
/// Protocolo (WebSocket en `/relay`):
/// - Texto (JSON) para el control:
///   - C→R `{"t":"hello","token":<hex>}`. El buzón de un dispositivo es SHA-256(token): solo
///     quien tiene el token recibe lo que llega a ese buzón. R→C `{"t":"ready","inbox":…}`.
///   - C→R `{"t":"dial","to":<buzón>,"cid":<hex>}` abre un túnel. R→destino
///     `{"t":"incoming","cid","from"}`; R→quien llama `{"t":"open","cid"}` o
///     `{"t":"closed","cid","why":"offline"}`.
///   - `{"t":"close","cid"}` en cualquier sentido cierra el túnel.
///   - C→R `{"t":"post","to","id","data":<base64>}` deja un mensaje en un buzón;
///     R→C `{"t":"posted","id"}`. R→destino `{"t":"mail","id","from","data"}` (al momento
///     si está conectado; si no, al conectar). C→R `{"t":"ack","id"}` lo borra.
/// - Binario para los datos de un túnel: `[tipo 1 B][cid 8 B][carga]` (tipo 0 binario,
///   1 texto). El servidor lo reenvía tal cual al otro extremo.
///
/// Acceso (solo si se arranca con [RelayServer.start] `adminCode`; sin él, abierto):
/// - Un buzón que no está autorizado recibe `{"t":"pending","inbox"}` en vez de `ready`
///   y no puede llamar ni dejar mensajes: espera, conectado, a que lo autoricen.
/// - C→R `{"t":"claim","code":<código de administrador>}`: ese buzón pasa a
///   administrador. `{"t":"redeem","code":<invitación>}`: entra con una invitación (de
///   un solo uso). Si sale bien, R→C `ready`; si no, `{"t":"denied","why"}`.
/// - Miembro: `{"t":"admit","inbox"}` autoriza otro buzón (sus propios dispositivos al
///   enlazarlos). R→C `{"t":"admitted","inbox"}`.
/// - Administrador: `{"t":"invite"}` → `{"t":"invite","code","exp"}`;
///   `{"t":"members"}` → `{"t":"members","list":[{inbox,by,at,owner,online}]}`;
///   `{"t":"revoke","inbox"}` quita ese buzón y todo lo que él autorizó →
///   `{"t":"revoked","inbox"}`.
/// - `ready` lleva `role`: `open` (servidor abierto), `member` u `owner`.
///
/// Copia de seguridad en el servidor (HTTP en `/backup/<id>`, `id` = 64 hex): una sola
/// copia por usuario, que se sobrescribe cada vez, así que no crece. Llega ya cifrada
/// con la contraseña de backup de esa persona: aquí solo hay bytes que no se pueden
/// leer. `id` y la clave de escritura salen de esa contraseña en el dispositivo, así
/// que desde un dispositivo en blanco basta con ella para recuperarla.
/// - `PUT` con `x-backup-key: <64 hex>` guarda (y en un servidor con invitación,
///   además `x-relay-token` de un buzón autorizado). La primera escritura fija la
///   clave: con otra, 403.
/// - `GET` la devuelve (404 si no hay), con `x-backup-at` (ms).
/// - `DELETE` con la misma `x-backup-key` la borra.
///
/// Conectar el móvil (HTTP): `GET /connetti` es una página con un QR (`NVS1:…`) con la
/// dirección de este servidor; el móvil lo lee en Impostazioni › Internet. En un
/// servidor con invitación la página pide el código de administrador y el QR lo lleva:
/// `POST /connetti/qr` `{"code"}` → SVG (401 si no vale; 429 tras muchos fallos).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'src/connect_page.dart';

class RelayLimits {
  const RelayLimits({
    this.maxFrame = 16 * 1024 * 1024,
    this.maxMailMessage = 8 * 1024 * 1024,
    this.maxMailboxBytes = 64 * 1024 * 1024,
    this.mailTtl = const Duration(days: 30),
    this.maxTunnelsPerClient = 64,
    this.maxTotalMailBytes = 2 * 1024 * 1024 * 1024,
    this.maxBackupBytes = 64 * 1024 * 1024,
    this.maxTotalBackupBytes = 2 * 1024 * 1024 * 1024,
  });

  final int maxFrame;
  final int maxMailMessage;
  final int maxMailboxBytes;
  final Duration mailTtl;
  final int maxTunnelsPerClient;

  /// Tope de todos los buzones juntos: que nadie pueda llenar el disco del servidor.
  final int maxTotalMailBytes;

  /// Tamaño máximo de una copia de seguridad, y de todas juntas.
  final int maxBackupBytes;
  final int maxTotalBackupBytes;
}

/// Quién puede usar el servidor: administradores, miembros (con quién los autorizó)
/// e invitaciones pendientes. Se guarda en `access.json` (si hay carpeta de datos).
class _Access {
  _Access(this._file);
  final File? _file;

  final owners = <String>{};

  /// buzón → {by: buzón que lo autorizó (o `admin`), at: ms}.
  final members = <String, Map<String, Object?>>{};

  /// SHA-256 del código → {by, exp}.
  final invites = <String, Map<String, Object?>>{};

  bool isMember(String inbox) =>
      owners.contains(inbox) || members.containsKey(inbox);

  Future<void> load() async {
    final f = _file;
    if (f == null || !await f.exists()) return;
    try {
      final j = (jsonDecode(await f.readAsString()) as Map)
          .cast<String, Object?>();
      owners.addAll(((j['owners'] as List?) ?? const []).cast<String>());
      ((j['members'] as Map?) ?? const {}).forEach(
        (k, v) => members[k as String] = (v as Map).cast<String, Object?>(),
      );
      ((j['invites'] as Map?) ?? const {}).forEach(
        (k, v) => invites[k as String] = (v as Map).cast<String, Object?>(),
      );
    } catch (_) {}
  }

  Future<void>? _saving;

  Future<void> save() {
    final f = _file;
    if (f == null) return Future.value();
    final next = (_saving ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) async {
          final tmp = File('${f.path}.tmp');
          await tmp.writeAsString(
            jsonEncode({
              'owners': owners.toList(),
              'members': members,
              'invites': invites,
            }),
          );
          await tmp.rename(f.path);
        });
    return _saving = next;
  }

  void admit(String inbox, String by) {
    if (isMember(inbox)) return;
    members[inbox] = {'by': by, 'at': DateTime.now().millisecondsSinceEpoch};
  }

  /// Quita [inbox] y, en cascada, a quienes autorizó. Devuelve los buzones quitados.
  Set<String> revoke(String inbox) {
    final out = <String>{};
    void go(String x) {
      if (!out.add(x)) return;
      members.remove(x);
      for (final e in members.entries.toList()) {
        if (e.value['by'] == x) go(e.key);
      }
      invites.removeWhere((_, v) => v['by'] == x);
    }

    go(inbox);
    return out;
  }
}

class RelayServer {
  RelayServer._(
    this._http,
    Directory? dataDir,
    this._webDir,
    this.limits,
    this._adminCode,
    this._publicUrl,
  ) : _dataDir = dataDir,
      _access = _Access(
        dataDir == null ? null : File('${dataDir.path}/access.json'),
      );

  final HttpServer _http;
  final Directory? _dataDir;
  final Directory? _webDir;
  final RelayLimits limits;

  final _clients = <String, _Client>{}; // buzón → conexión activa
  final _tunnels = <String, _Tunnel>{}; // cid → túnel
  final _mail = <String, List<_Mail>>{}; // buzón → mensajes pendientes
  late final _backups = _Backups(
    _dataDir == null ? null : Directory('${_dataDir.path}/backups'),
  );

  /// Consultas de copias que no existen, por IP: frena a quien pruebe contraseñas.
  final _misses = <String, List<DateTime>>{};

  /// Código de administrador. Sin él, el servidor es abierto (cualquiera lo usa).
  final String? _adminCode;
  final _Access _access;

  /// Dirección pública (`https://dominio`), si no se deduce bien de la petición.
  final String? _publicUrl;

  /// Conectados pero sin autorizar: esperan a que alguien los admita.
  final _pending = <String, _Client>{};

  bool get _open => _adminCode == null || _adminCode.isEmpty;

  int get port => _http.port;

  static Future<RelayServer> start({
    int port = 8080,
    String? dataDir,
    String? webDir,
    RelayLimits limits = const RelayLimits(),
    InternetAddress? address,
    String? adminCode,
    String? publicUrl,
  }) async {
    final http = await HttpServer.bind(
      address ?? InternetAddress.anyIPv4,
      port,
    );
    http.autoCompress = true;
    final data = dataDir == null ? null : Directory(dataDir);
    await data?.create(recursive: true);
    final s = RelayServer._(
      http,
      data,
      webDir == null ? null : Directory(webDir),
      limits,
      adminCode,
      publicUrl == null || publicUrl.trim().isEmpty ? null : publicUrl.trim(),
    );
    await s._loadMail();
    await s._access.load();
    await s._backups.load();
    http.listen(s._onRequest);
    return s;
  }

  Future<void> close() async {
    for (final c in [..._clients.values, ..._pending.values]) {
      await c.ws.close();
    }
    await _http.close(force: true);
    // Que acaben los buzones que se estaban guardando (y los que esos cierres
    // hayan puesto en cola), para no dejar un fichero a medias.
    while (_saving.isNotEmpty) {
      await Future.wait(_saving.values.map((f) => f.catchError((Object _) {})));
    }
  }

  // -------------------------------------------------------------------------- HTTP

  Future<void> _onRequest(HttpRequest req) async {
    try {
      final path = req.uri.path;
      if (path == '/relay' && WebSocketTransformer.isUpgradeRequest(req)) {
        final ws = await WebSocketTransformer.upgrade(req);
        ws.pingInterval = const Duration(seconds: 20);
        _onSocket(ws);
        return;
      }
      if (path.startsWith('/backup/')) {
        await _onBackup(req);
        return;
      }
      if (path == '/connetti' || path == '/connetti/') {
        await _onConnectPage(req);
        return;
      }
      if (path == '/connetti/qr') {
        await _onConnectQr(req);
        return;
      }
      if (path == '/health') {
        req.response.write('ok');
        await req.response.close();
        return;
      }
      await _serveWeb(req);
    } catch (_) {
      try {
        req.response.statusCode = HttpStatus.internalServerError;
        await req.response.close();
      } catch (_) {}
    }
  }

  // -------------------------------------------------------------------------- conectar

  /// `wss://dominio/relay` tal como lo ve quien pide la página (detrás de Traefik,
  /// por las cabeceras `x-forwarded-*`), o el de `PUBLIC_URL`.
  String _relayUrlFor(HttpRequest req) {
    Uri? base = _publicUrl == null ? null : Uri.tryParse(_publicUrl);
    if (base == null || base.host.isEmpty) {
      final proto =
          req.headers.value('x-forwarded-proto')?.split(',').first.trim() ??
          'http';
      final host =
          req.headers.value('x-forwarded-host')?.split(',').first.trim() ??
          req.headers.value(HttpHeaders.hostHeader) ??
          'localhost:$port';
      base = Uri.parse('$proto://$host');
    }
    final ws = base.scheme == 'https' ? 'wss' : 'ws';
    return '$ws://${base.host}${base.hasPort ? ':${base.port}' : ''}/relay';
  }

  static void _noCache(HttpResponse res) => res.headers
    ..set('Cache-Control', 'no-store')
    ..set('X-Content-Type-Options', 'nosniff')
    ..set('Referrer-Policy', 'no-referrer')
    ..set('X-Frame-Options', 'DENY');

  Future<void> _onConnectPage(HttpRequest req) async {
    final res = req.response;
    _noCache(res);
    res.headers
      ..contentType = ContentType.html
      ..set(
        'Content-Security-Policy',
        "default-src 'none'; style-src 'unsafe-inline'; script-src 'unsafe-inline'; "
            "connect-src 'self'; img-src 'self' data:; form-action 'none'; base-uri 'none'",
      );
    res.write(
      connectPage(
        relayUrl: _relayUrlFor(req),
        open: _open,
        hasWeb: _webDir != null,
      ),
    );
    await res.close();
  }

  Future<void> _onConnectQr(HttpRequest req) async {
    final res = req.response;
    _noCache(res);
    Future<void> end(int code) async {
      res.statusCode = code;
      await res.close();
    }

    if (req.method != 'POST') return end(HttpStatus.methodNotAllowed);
    final ip = _clientIp(req);
    if (_tooManyMisses(ip)) return end(HttpStatus.tooManyRequests);
    var code = '';
    try {
      final body = await utf8.decoder.bind(req).join();
      if (body.length > 4096)
        return await end(HttpStatus.requestEntityTooLarge);
      code = ((jsonDecode(body) as Map)['code'] as String? ?? '').trim();
    } catch (_) {
      return end(HttpStatus.badRequest);
    }
    String? admin;
    if (!_open) {
      if (code.isEmpty || !_sameCode(code, _adminCode)) {
        _miss(ip);
        return end(HttpStatus.unauthorized);
      }
      admin = code;
    }
    res.headers.contentType = ContentType('image', 'svg+xml', charset: 'utf-8');
    res.write(qrSvg(serverLinkPayload(_relayUrlFor(req), adminCode: admin)));
    await res.close();
  }

  // -------------------------------------------------------------------------- copias

  static final _hex64 = RegExp(r'^[0-9a-f]{64}$');

  Future<void> _onBackup(HttpRequest req) async {
    final res = req.response;
    res.headers.set('Cache-Control', 'no-store');
    Future<void> end(int code, [String body = '']) async {
      res.statusCode = code;
      if (body.isNotEmpty) res.write(body);
      await res.close();
    }

    final id = req.uri.pathSegments.length == 2 ? req.uri.pathSegments[1] : '';
    if (!_hex64.hasMatch(id)) return end(HttpStatus.badRequest, 'id');
    final key = req.headers.value('x-backup-key') ?? '';

    switch (req.method) {
      case 'GET':
        final ip = _clientIp(req);
        if (_tooManyMisses(ip)) return end(HttpStatus.tooManyRequests);
        final b = await _backups.read(id);
        if (b == null) {
          _miss(ip);
          return end(HttpStatus.notFound);
        }
        res.headers
          ..contentType = ContentType.binary
          ..set('x-backup-at', '${b.at}');
        res.add(b.bytes);
        return res.close();

      case 'PUT':
        if (!_hex64.hasMatch(key)) return end(HttpStatus.unauthorized, 'key');
        if (!_open) {
          final token = req.headers.value('x-relay-token') ?? '';
          final inbox = sha256.convert(utf8.encode(token)).toString();
          if (token.isEmpty || !_access.isMember(inbox)) {
            return end(HttpStatus.unauthorized, 'invite');
          }
        }
        if (!_backups.mayWrite(id, key))
          return end(HttpStatus.forbidden, 'taken');
        final declared = req.contentLength;
        if (declared > limits.maxBackupBytes) {
          return end(HttpStatus.requestEntityTooLarge);
        }
        final body = BytesBuilder(copy: false);
        await for (final chunk in req) {
          body.add(chunk);
          if (body.length > limits.maxBackupBytes) {
            return end(HttpStatus.requestEntityTooLarge);
          }
        }
        final bytes = body.takeBytes();
        if (bytes.isEmpty) return end(HttpStatus.badRequest, 'empty');
        if (_backups.totalWithout(id) + bytes.length >
            limits.maxTotalBackupBytes) {
          return end(HttpStatus.insufficientStorage);
        }
        final at = await _backups.write(id, key, bytes);
        res.headers.set('x-backup-at', '$at');
        return end(HttpStatus.noContent);

      case 'DELETE':
        if (!_backups.mayWrite(id, key) || !_backups.has(id)) {
          return end(
            _backups.has(id) ? HttpStatus.forbidden : HttpStatus.notFound,
          );
        }
        await _backups.delete(id);
        return end(HttpStatus.noContent);

      default:
        return end(HttpStatus.methodNotAllowed);
    }
  }

  /// Detrás del proxy (Traefik), la IP de verdad viene en `x-forwarded-for`.
  static String _clientIp(HttpRequest req) =>
      req.headers.value('x-forwarded-for')?.split(',').first.trim() ??
      req.connectionInfo?.remoteAddress.address ??
      '';

  static const _missWindow = Duration(minutes: 10);
  static const _maxMisses = 30;

  bool _tooManyMisses(String ip) {
    final cut = DateTime.now().subtract(_missWindow);
    final list = _misses[ip]?..removeWhere((t) => t.isBefore(cut));
    if (list != null && list.isEmpty) _misses.remove(ip);
    return (list?.length ?? 0) >= _maxMisses;
  }

  void _miss(String ip) => (_misses[ip] ??= []).add(DateTime.now());

  /// Sirve la app web (si hay carpeta). Rutas desconocidas → index.html.
  Future<void> _serveWeb(HttpRequest req) async {
    final res = req.response;
    final web = _webDir;
    if (web == null) {
      // Sin app web, la raíz lleva a la página para conectar el móvil.
      if (req.uri.path == '/') return res.redirect(Uri.parse('/connetti'));
      res
        ..statusCode = HttpStatus.notFound
        ..write('pnote relay');
      return res.close();
    }
    var rel = Uri.decodeComponent(req.uri.path);
    if (rel.contains('..')) {
      res.statusCode = HttpStatus.badRequest;
      return res.close();
    }
    if (rel.endsWith('/')) rel = '${rel}index.html';
    var file = File('${web.path}$rel');
    if (!await file.exists()) file = File('${web.path}/index.html');
    if (!await file.exists()) {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    final name = file.path.split('/').last;
    res.headers
      ..contentType = _contentType(name)
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set(
        'Cache-Control',
        name == 'index.html' ||
                name.endsWith('.json') ||
                name == 'flutter_bootstrap.js'
            ? 'no-cache'
            : 'public, max-age=3600',
      );
    await res.addStream(file.openRead());
    return res.close();
  }

  static ContentType _contentType(String name) {
    final ext = name.split('.').last.toLowerCase();
    return switch (ext) {
      'html' => ContentType.html,
      'js' ||
      'mjs' => ContentType('application', 'javascript', charset: 'utf-8'),
      'json' => ContentType.json,
      'css' => ContentType('text', 'css', charset: 'utf-8'),
      'wasm' => ContentType('application', 'wasm'),
      'png' => ContentType('image', 'png'),
      'svg' => ContentType('image', 'svg+xml'),
      'ico' => ContentType('image', 'x-icon'),
      'ttf' || 'otf' => ContentType('font', ext),
      _ => ContentType.binary,
    };
  }

  // -------------------------------------------------------------------------- conexiones

  void _onSocket(WebSocket ws) {
    final c = _Client(ws);
    // Sin saludo en 10 s, fuera.
    final timer = Timer(const Duration(seconds: 10), () {
      if (c.inbox == null) ws.close();
    });
    ws.listen(
      (m) {
        try {
          if (m is String) {
            if (m.length > 64 * 1024 && !m.startsWith('{"t":"post"')) {
              throw const FormatException('control demasiado grande');
            }
            _onControl(c, (jsonDecode(m) as Map).cast<String, Object?>());
          } else if (m is List<int>) {
            _onData(c, m is Uint8List ? m : Uint8List.fromList(m));
          }
        } catch (_) {
          ws.close(WebSocketStatus.policyViolation);
        }
      },
      onDone: () {
        timer.cancel();
        _drop(c);
      },
      onError: (_) {},
      cancelOnError: true,
    );
  }

  void _onControl(_Client c, Map<String, Object?> m) {
    final t = m['t'];
    if (t == 'hello') {
      final token = m['token'] as String? ?? '';
      if (token.length < 32 || !RegExp(r'^[0-9a-f]+$').hasMatch(token)) {
        throw const FormatException('token');
      }
      if (c.inbox != null) return;
      final inbox = sha256.convert(utf8.encode(token)).toString();
      c.inbox = inbox;
      if (_open || _access.isMember(inbox)) {
        _makeReady(c);
      } else {
        final old = _pending[inbox];
        _pending[inbox] = c;
        if (old != null && !identical(old, c)) old.ws.close();
        c.sendJson({'t': 'pending', 'inbox': inbox});
      }
      return;
    }
    final me = c.inbox;
    if (me == null) throw const FormatException('sin saludo');

    // Lo que puede hacer también quien espera: entrar con un código.
    switch (t) {
      case 'claim':
        final code = m['code'] as String? ?? '';
        if (_open || code.isEmpty || !_sameCode(code, _adminCode)) {
          c.sendJson({'t': 'denied', 'why': 'code'});
          return;
        }
        _access.owners.add(me);
        _access.members.remove(me);
        unawaited(_access.save());
        _promote(c);
        return;
      case 'redeem':
        final code = m['code'] as String? ?? '';
        if (_open || _access.isMember(me)) {
          _promote(c);
          return;
        }
        final key = sha256.convert(utf8.encode(code)).toString();
        final inv = _access.invites[key];
        final now = DateTime.now().millisecondsSinceEpoch;
        if (inv == null || ((inv['exp'] as num?) ?? 0) < now) {
          _access.invites.remove(key);
          c.sendJson({'t': 'denied', 'why': 'invite'});
          return;
        }
        _access.invites.remove(key);
        _access.admit(me, inv['by'] as String? ?? 'admin');
        unawaited(_access.save());
        _promote(c);
        return;
    }
    if (!identical(_clients[me], c)) {
      // Sin autorizar: ni llamar ni dejar mensajes.
      switch (t) {
        case 'dial':
          c.sendJson({'t': 'closed', 'cid': m['cid'], 'why': 'denied'});
        case 'post':
          c.sendJson({'t': 'rejected', 'id': m['id'], 'why': 'denied'});
      }
      return;
    }
    final owner = _access.owners.contains(me);

    switch (t) {
      case 'admit':
        final inbox = m['inbox'] as String? ?? '';
        if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(inbox))
          throw const FormatException('admit');
        if (!_open) {
          _access.admit(inbox, me);
          unawaited(_access.save());
          final waiting = _pending[inbox];
          if (waiting != null) _promote(waiting);
        }
        c.sendJson({'t': 'admitted', 'inbox': inbox});
      case 'invite':
        if (!owner && !_open) {
          c.sendJson({'t': 'denied', 'why': 'owner'});
          return;
        }
        final code = _hex(List.generate(16, (_) => _rng.nextInt(256)));
        final exp = DateTime.now()
            .add(const Duration(days: 14))
            .millisecondsSinceEpoch;
        if (!_open) {
          _access.invites[sha256.convert(utf8.encode(code)).toString()] = {
            'by': me,
            'exp': exp,
          };
          unawaited(_access.save());
        }
        c.sendJson({'t': 'invite', 'code': code, 'exp': exp});
      case 'members':
        if (!owner) {
          c.sendJson({'t': 'denied', 'why': 'owner'});
          return;
        }
        c.sendJson({
          't': 'members',
          'list': [
            for (final o in _access.owners)
              {'inbox': o, 'owner': true, 'online': _clients.containsKey(o)},
            for (final e in _access.members.entries)
              {
                'inbox': e.key,
                'by': e.value['by'],
                'at': e.value['at'],
                'online': _clients.containsKey(e.key),
              },
            for (final p in _pending.keys) {'inbox': p, 'pending': true},
          ],
        });
      case 'revoke':
        final inbox = m['inbox'] as String? ?? '';
        if (!owner || inbox == me) {
          c.sendJson({'t': 'denied', 'why': 'owner'});
          return;
        }
        final gone = _access.revoke(inbox);
        if (_access.owners.remove(inbox)) gone.add(inbox);
        unawaited(_access.save());
        for (final x in gone) {
          _clients.remove(x)?.ws.close();
          _pending.remove(x)?.ws.close();
          if (_mail.remove(x) != null) unawaited(_saveMail(x));
        }
        c.sendJson({'t': 'revoked', 'inbox': inbox});
      case 'dial':
        final to = m['to'] as String? ?? '';
        final cid = m['cid'] as String? ?? '';
        if (!_isCid(cid) || _tunnels.containsKey(cid))
          throw const FormatException('cid');
        if (c.tunnels.length >= limits.maxTunnelsPerClient) {
          c.sendJson({'t': 'closed', 'cid': cid, 'why': 'limit'});
          return;
        }
        final target = _clients[to];
        if (target == null || identical(target, c)) {
          c.sendJson({'t': 'closed', 'cid': cid, 'why': 'offline'});
          return;
        }
        final tunnel = _Tunnel(cid, c, target);
        _tunnels[cid] = tunnel;
        c.tunnels.add(cid);
        target.tunnels.add(cid);
        target.sendJson({'t': 'incoming', 'cid': cid, 'from': me});
        c.sendJson({'t': 'open', 'cid': cid});
      case 'close':
        _closeTunnel(m['cid'] as String? ?? '', from: c);
      case 'post':
        final to = m['to'] as String? ?? '';
        final id = m['id'] as String? ?? '';
        final data = m['data'] as String? ?? '';
        if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(to) || !_isCid(id)) {
          throw const FormatException('post');
        }
        if (data.length > limits.maxMailMessage * 4 ~/ 3 + 4) {
          c.sendJson({'t': 'rejected', 'id': id, 'why': 'too-large'});
          return;
        }
        final total = _mail.values.fold<int>(
          0,
          (a, box) => a + box.fold<int>(0, (b, m) => b + m.data.length),
        );
        if (total + data.length > limits.maxTotalMailBytes) {
          c.sendJson({'t': 'rejected', 'id': id, 'why': 'full'});
          return;
        }
        final mail = _Mail(id, me, data, DateTime.now().millisecondsSinceEpoch);
        final box = _mail.putIfAbsent(to, () => []);
        box.removeWhere((x) => x.id == id);
        box.add(mail);
        _trim(box);
        unawaited(_saveMail(to));
        c.sendJson({'t': 'posted', 'id': id});
        _clients[to]?.sendJson(mail.toWire());
      case 'ack':
        final id = m['id'] as String? ?? '';
        final box = _mail[me];
        if (box != null && box.any((x) => x.id == id)) {
          box.removeWhere((x) => x.id == id);
          unawaited(_saveMail(me));
        }
    }
  }

  void _onData(_Client c, Uint8List frame) {
    if (frame.length < 9 || frame.length > limits.maxFrame) {
      throw const FormatException('trama');
    }
    final cid = _hex(frame.sublist(1, 9));
    final tunnel = _tunnels[cid];
    if (tunnel == null) return; // túnel ya cerrado: se descarta
    final other = tunnel.other(c);
    if (other == null) throw const FormatException('túnel ajeno');
    other.ws.add(frame);
  }

  void _closeTunnel(String cid, {_Client? from}) {
    final tunnel = _tunnels[cid];
    if (tunnel == null) return;
    if (from != null && tunnel.other(from) == null) return;
    _tunnels.remove(cid);
    tunnel.a.tunnels.remove(cid);
    tunnel.b.tunnels.remove(cid);
    for (final end in [tunnel.a, tunnel.b]) {
      if (!identical(end, from))
        end.sendJson({'t': 'closed', 'cid': cid, 'why': 'closed'});
    }
  }

  void _drop(_Client c) {
    for (final cid in c.tunnels.toList()) {
      _closeTunnel(cid, from: c);
    }
    final inbox = c.inbox;
    if (inbox != null && identical(_clients[inbox], c)) _clients.remove(inbox);
    if (inbox != null && identical(_pending[inbox], c)) _pending.remove(inbox);
  }

  String get _role => _open ? 'open' : 'member';

  void _makeReady(_Client c) {
    final inbox = c.inbox!;
    // La conexión nueva de un buzón sustituye a la anterior (p. ej. al reconectar).
    final old = _clients[inbox];
    _clients[inbox] = c;
    if (old != null && !identical(old, c)) old.ws.close();
    c.sendJson({
      't': 'ready',
      'inbox': inbox,
      'role': _access.owners.contains(inbox) ? 'owner' : _role,
    });
    _deliverMail(inbox);
  }

  /// De «en espera» (o ya dentro) a autorizado, sin reconectar.
  void _promote(_Client c) {
    final inbox = c.inbox!;
    if (identical(_pending[inbox], c)) _pending.remove(inbox);
    _makeReady(c);
  }

  /// Comparación en tiempo constante (que el tiempo de respuesta no dé pistas).
  static bool _sameCode(String a, String? b) {
    if (b == null) return false;
    final x = sha256.convert(utf8.encode(a)).bytes;
    final y = sha256.convert(utf8.encode(b)).bytes;
    var d = 0;
    for (var i = 0; i < x.length; i++) {
      d |= x[i] ^ y[i];
    }
    return d == 0;
  }

  static final _rng = Random.secure();

  static bool _isCid(String s) => RegExp(r'^[0-9a-f]{16}$').hasMatch(s);

  static String _hex(List<int> b) =>
      b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();

  // -------------------------------------------------------------------------- buzón

  void _deliverMail(String inbox) {
    final box = _mail[inbox];
    if (box == null) return;
    _trim(box);
    for (final m in box) {
      _clients[inbox]?.sendJson(m.toWire());
    }
  }

  /// Quita lo caducado y, si el buzón pasa del límite, lo más antiguo.
  void _trim(List<_Mail> box) {
    final cutoff =
        DateTime.now().millisecondsSinceEpoch - limits.mailTtl.inMilliseconds;
    box.removeWhere((m) => m.at < cutoff);
    var total = box.fold<int>(0, (a, m) => a + m.data.length);
    while (total > limits.maxMailboxBytes && box.isNotEmpty) {
      total -= box.removeAt(0).data.length;
    }
  }

  /// Guardados en curso por buzón: se encadenan para que dos seguidos no se
  /// pisen el fichero temporal.
  final _saving = <String, Future<void>>{};

  Future<void> _saveMail(String inbox) {
    final next = (_saving[inbox] ?? Future<void>.value())
        .catchError((Object _) {})
        .then((_) => _writeMail(inbox));
    _saving[inbox] = next;
    return next.whenComplete(() {
      if (identical(_saving[inbox], next)) _saving.remove(inbox);
    });
  }

  Future<void> _writeMail(String inbox) async {
    final dir = _dataDir;
    if (dir == null) return;
    final f = File('${dir.path}/$inbox.json');
    final box = _mail[inbox] ?? const [];
    if (box.isEmpty) {
      if (await f.exists()) await f.delete();
      return;
    }
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode([for (final m in box) m.toJson()]));
    await tmp.rename(f.path);
  }

  Future<void> _loadMail() async {
    final dir = _dataDir;
    if (dir == null) return;
    await for (final e in dir.list()) {
      if (e is! File || !e.path.endsWith('.json')) continue;
      final inbox = e.uri.pathSegments.last.replaceAll('.json', '');
      try {
        final list = jsonDecode(await e.readAsString()) as List;
        _mail[inbox] = [
          for (final j in list)
            _Mail.fromJson((j as Map).cast<String, Object?>()),
        ];
      } catch (_) {}
    }
  }
}

class _Client {
  _Client(this.ws);
  final WebSocket ws;
  String? inbox;
  final tunnels = <String>{};

  void sendJson(Map<String, Object?> m) {
    try {
      ws.add(jsonEncode(m));
    } catch (_) {}
  }
}

class _Tunnel {
  _Tunnel(this.cid, this.a, this.b);
  final String cid;
  final _Client a;
  final _Client b;

  _Client? other(_Client c) =>
      identical(c, a) ? b : (identical(c, b) ? a : null);
}

class _Mail {
  _Mail(this.id, this.from, this.data, this.at);
  final String id;
  final String from;
  final String data;
  final int at;

  Map<String, Object?> toWire() => {
    't': 'mail',
    'id': id,
    'from': from,
    'data': data,
  };
  Map<String, Object?> toJson() => {
    'id': id,
    'from': from,
    'data': data,
    'at': at,
  };
  static _Mail fromJson(Map<String, Object?> j) => _Mail(
    j['id'] as String,
    j['from'] as String,
    j['data'] as String,
    (j['at'] as num).toInt(),
  );
}

/// Las copias de seguridad: `<id>.bak` (los bytes cifrados) y `<id>.key` (SHA-256 de su
/// clave de escritura). Sin carpeta de datos, en memoria.
class _Backups {
  _Backups(this._dir);
  final Directory? _dir;

  final _keys = <String, String>{}; // id → SHA-256 de la clave de escritura
  final _sizes = <String, int>{};
  final _mem = <String, ({Uint8List bytes, int at})>{};

  static String _hash(String key) =>
      sha256.convert(utf8.encode(key)).toString();

  bool has(String id) => _keys.containsKey(id);

  /// Libre, o de quien tiene esta clave.
  bool mayWrite(String id, String key) {
    final k = _keys[id];
    return k == null || k == _hash(key);
  }

  int totalWithout(String id) =>
      _sizes.entries.where((e) => e.key != id).fold(0, (a, e) => a + e.value);

  Future<void> load() async {
    final dir = _dir;
    if (dir == null) return;
    await dir.create(recursive: true);
    await for (final e in dir.list()) {
      if (e is! File || !e.path.endsWith('.key')) continue;
      final id = e.uri.pathSegments.last.replaceAll('.key', '');
      final bak = File('${dir.path}/$id.bak');
      if (!await bak.exists()) continue;
      _keys[id] = (await e.readAsString()).trim();
      _sizes[id] = await bak.length();
    }
  }

  Future<({Uint8List bytes, int at})?> read(String id) async {
    if (!has(id)) return null;
    final dir = _dir;
    if (dir == null) return _mem[id];
    final f = File('${dir.path}/$id.bak');
    if (!await f.exists()) return null;
    return (
      bytes: await f.readAsBytes(),
      at: (await f.lastModified()).millisecondsSinceEpoch,
    );
  }

  /// Guarda (sustituyendo la anterior: nunca hay más de una). Devuelve la hora.
  Future<int> write(String id, String key, Uint8List bytes) async {
    final at = DateTime.now().millisecondsSinceEpoch;
    final dir = _dir;
    if (dir == null) {
      _mem[id] = (bytes: bytes, at: at);
    } else {
      final tmp = File('${dir.path}/$id.bak.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename('${dir.path}/$id.bak');
      if (!has(id)) await File('${dir.path}/$id.key').writeAsString(_hash(key));
    }
    _keys[id] = _hash(key);
    _sizes[id] = bytes.length;
    return at;
  }

  Future<void> delete(String id) async {
    _keys.remove(id);
    _sizes.remove(id);
    _mem.remove(id);
    final dir = _dir;
    if (dir == null) return;
    for (final ext in ['bak', 'key']) {
      final f = File('${dir.path}/$id.$ext');
      if (await f.exists()) await f.delete();
    }
  }
}
