// Transporte «Streamable HTTP» de MCP, en su forma más sencilla: cada POST /mcp
// lleva un mensaje JSON-RPC y se contesta con JSON (sin flujo SSE: ninguna
// herramienta tarda ni avisa de nada).
//
// Seguridad: escucha solo en 127.0.0.1 (nada de la red local llega), pide un token
// en `Authorization: Bearer …` y rechaza peticiones con un Origin que no sea local,
// para que una página web abierta en el navegador no pueda hablarle.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'mcp_protocol.dart';

class McpServer {
  McpServer._(this._server);

  static const defaultPort = 47830;
  static bool get supported => true;

  final HttpServer _server;
  int get port => _server.port;

  static Future<McpServer?> start(
    McpProtocol protocol, {
    required String token,
    int port = defaultPort,
  }) async {
    final HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      return null;
    }
    server.listen((req) async {
      try {
        await _handle(req, protocol, token);
      } catch (_) {
        try {
          req.response.statusCode = HttpStatus.internalServerError;
          await req.response.close();
        } catch (_) {}
      }
    });
    return McpServer._(server);
  }

  static bool _localOrigin(String? origin) {
    if (origin == null || origin.isEmpty) return true;
    final host = Uri.tryParse(origin)?.host;
    return host == 'localhost' || host == '127.0.0.1' || host == '[::1]';
  }

  static Future<void> _handle(
    HttpRequest req,
    McpProtocol protocol,
    String token,
  ) async {
    final res = req.response;
    if (req.uri.path != '/mcp') {
      res.statusCode = HttpStatus.notFound;
      return res.close();
    }
    if (!_localOrigin(req.headers.value('origin'))) {
      res.statusCode = HttpStatus.forbidden;
      return res.close();
    }
    final auth = req.headers.value(HttpHeaders.authorizationHeader) ?? '';
    if (auth != 'Bearer $token') {
      res.statusCode = HttpStatus.unauthorized;
      res.headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer');
      return res.close();
    }
    if (req.method == 'DELETE') {
      res.statusCode = HttpStatus.noContent; // no hay sesiones que cerrar
      return res.close();
    }
    if (req.method != 'POST') {
      // Sin flujo de avisos del servidor (GET con SSE).
      res.statusCode = HttpStatus.methodNotAllowed;
      res.headers.set(HttpHeaders.allowHeader, 'POST, DELETE');
      return res.close();
    }
    Object? message;
    try {
      message = jsonDecode(await utf8.decodeStream(req));
    } on FormatException {
      res.statusCode = HttpStatus.badRequest;
      res.headers.contentType = ContentType.json;
      res.write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': null,
          'error': {'code': -32700, 'message': 'Parse error'},
        }),
      );
      return res.close();
    }
    final reply = protocol.handle(message);
    if (reply == null) {
      res.statusCode = HttpStatus.accepted;
      return res.close();
    }
    res.headers.contentType = ContentType.json;
    res.write(jsonEncode(reply));
    return res.close();
  }

  Future<void> stop() => _server.close(force: true);
}
