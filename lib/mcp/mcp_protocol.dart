// El protocolo MCP (JSON-RPC 2.0) sin transporte: recibe un mensaje ya decodificado
// y devuelve la respuesta (o `null` si es una notificación). El servidor HTTP
// (mcp_server_io.dart) solo pone y quita el sobre.

import 'dart:convert';

import 'mcp_tools.dart';

/// Versiones del protocolo que se entienden; se contesta con la que pida el
/// cliente si está aquí, o con la más nueva.
const mcpProtocolVersions = ['2025-06-18', '2025-03-26', '2024-11-05'];

class McpProtocol {
  McpProtocol(this.tools, {this.version = '1.0.0'});
  final McpTools tools;
  final String version;

  /// Un mensaje o un lote (lista). Devuelve lo que hay que contestar, o `null`.
  Object? handle(Object? message) {
    if (message is List) {
      final out = [for (final m in message) ?handleOne(m)];
      return out.isEmpty ? null : out;
    }
    return handleOne(message);
  }

  Map<String, Object?>? handleOne(Object? message) {
    if (message is! Map) return _error(null, -32600, 'Invalid request');
    final id = message['id'];
    final method = message['method'];
    // Respuestas o notificaciones del cliente: nada que contestar.
    if (method is! String) return null;
    final isNotification = !message.containsKey('id');
    final params = (message['params'] as Map?)?.cast<String, Object?>() ?? {};
    try {
      final result = switch (method) {
        'initialize' => _initialize(params),
        'ping' => const <String, Object?>{},
        'tools/list' => {'tools': tools.list},
        'tools/call' => _call(params),
        'resources/list' => {'resources': const []},
        'prompts/list' => {'prompts': const []},
        _ when method.startsWith('notifications/') => null,
        _ => throw _MethodNotFound(method),
      };
      if (isNotification) return null;
      return {'jsonrpc': '2.0', 'id': id, 'result': result ?? const {}};
    } on _MethodNotFound catch (e) {
      return isNotification
          ? null
          : _error(id, -32601, 'Method not found: ${e.method}');
    } catch (e) {
      return isNotification ? null : _error(id, -32603, '$e');
    }
  }

  Map<String, Object?> _initialize(Map<String, Object?> p) {
    final asked = p['protocolVersion'];
    return {
      'protocolVersion': mcpProtocolVersions.contains(asked)
          ? asked
          : mcpProtocolVersions.first,
      'capabilities': {
        'tools': {'listChanged': false},
      },
      'serverInfo': {'name': 'pnote', 'title': 'pnote', 'version': version},
      'instructions': mcpInstructions,
    };
  }

  /// Los fallos de una herramienta van dentro del resultado (isError), para que
  /// el modelo los lea y corrija; los de protocolo, como error JSON-RPC.
  Map<String, Object?> _call(Map<String, Object?> p) {
    final name = p['name'];
    if (name is! String) throw ArgumentError('"name" is required');
    final args = (p['arguments'] as Map?)?.cast<String, Object?>() ?? {};
    try {
      final out = tools.call(name, args);
      return {
        'content': [
          {'type': 'text', 'text': jsonEncode(out)},
        ],
        if (out is Map<String, Object?>) 'structuredContent': out,
      };
    } on McpToolError catch (e) {
      return {
        'isError': true,
        'content': [
          {'type': 'text', 'text': e.message},
        ],
      };
    }
  }

  Map<String, Object?> _error(Object? id, int code, String message) => {
    'jsonrpc': '2.0',
    'id': id,
    'error': {'code': code, 'message': message},
  };
}

class _MethodNotFound implements Exception {
  _MethodNotFound(this.method);
  final String method;
}
