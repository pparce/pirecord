import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:web_socket_channel/io.dart';

import 'secure_channel.dart';
import 'wire.dart';

class LanServer {
  LanServer._(this._server);

  /// Puerto fijo (con unos de reserva) para que la dirección del móvil no cambie
  /// entre arranques y los dispositivos enlazados lo encuentren sin descubrimiento.
  static const basePort = 47820;

  final HttpServer _server;

  int get port => _server.port;

  static Future<LanServer?> start({
    required void Function(Wire wire) onConnection,
    Future<Uint8List?> Function(String path)? webAsset,
  }) async {
    HttpServer? server;
    for (var p = basePort; p < basePort + 6 && server == null; p++) {
      try {
        server = await HttpServer.bind(
          InternetAddress.anyIPv4,
          p,
          shared: false,
        );
      } on SocketException {
        // Puerto ocupado: probar el siguiente.
      }
    }
    if (server == null) return null;
    final s = LanServer._(server);
    server.listen((req) async {
      try {
        if (req.uri.path == '/ws' &&
            WebSocketTransformer.isUpgradeRequest(req)) {
          final ws = await WebSocketTransformer.upgrade(req);
          ws.pingInterval = const Duration(seconds: 15);
          onConnection(ChannelWire(IOWebSocketChannel(ws)));
          return;
        }
        await _serveAsset(req, webAsset);
      } catch (_) {
        try {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
        } catch (_) {}
      }
    });
    return s;
  }

  static Future<void> _serveAsset(
    HttpRequest req,
    Future<Uint8List?> Function(String path)? webAsset,
  ) async {
    final res = req.response;
    // Lo que sirve el móvil es la app web, que no contiene datos: los datos solo
    // viajan por el WebSocket cifrado, y solo a dispositivos aprobados.
    res.headers
      ..set('X-Content-Type-Options', 'nosniff')
      ..set('Referrer-Policy', 'no-referrer')
      ..set('Cache-Control', 'no-cache');
    var path = req.uri.path;
    if (path.isEmpty || path.endsWith('/')) path = '${path}index.html';
    if (path.contains('..')) {
      res.statusCode = HttpStatus.badRequest;
      return res.close();
    }
    final bytes =
        await webAsset?.call(path.substring(1)) ??
        await webAsset?.call('index.html');
    if (bytes == null) {
      res
        ..statusCode = HttpStatus.notFound
        ..headers.contentType = ContentType.html
        ..write(
          '<!doctype html><meta charset="utf-8"><body style="background:#000;color:#eee;'
          'font-family:system-ui;padding:32px"><h1>Pirecord</h1><p>Questa build del telefono '
          'non include la versione web. Generala con <code>tool/web_al_telefono.sh</code>.</p>',
        );
      return res.close();
    }
    res.headers
      ..contentType = _contentType(path)
      // El paquete web guarda cada fichero ya comprimido (tool/empaquetar_web.dart).
      ..set(HttpHeaders.contentEncodingHeader, 'gzip');
    res.add(bytes);
    return res.close();
  }

  static ContentType _contentType(String path) {
    final ext = path.split('.').last.toLowerCase();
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

  /// Direcciones IPv4 privadas de este equipo con el puerto: lo que va en el QR y lo
  /// que se cuenta al otro lado para que pueda volver a conectar.
  Future<List<String>> addresses() async {
    final out = <String>[];
    try {
      for (final iface in await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      )) {
        for (final a in iface.addresses) {
          if (_isPrivate(a.address)) out.add('${a.address}:$port');
        }
      }
    } catch (_) {}
    return out;
  }

  static bool _isPrivate(String ip) {
    final p = ip.split('.').map(int.parse).toList();
    return p[0] == 10 ||
        (p[0] == 172 && p[1] >= 16 && p[1] <= 31) ||
        (p[0] == 192 && p[1] == 168) ||
        (p[0] == 100 && p[1] >= 64 && p[1] <= 127); // CGNAT / Tailscale
  }

  Future<void> close() => _server.close(force: true);
}
