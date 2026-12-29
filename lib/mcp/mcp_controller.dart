import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/store.dart';
import 'mcp_protocol.dart';
import 'mcp_server.dart';
import 'mcp_tools.dart';

/// El servidor MCP de este dispositivo: si está activado, cuándo corre y con qué
/// token. Solo en escritorio, y solo mientras las notas están abiertas (con la app
/// bloqueada no hay servidor, porque no hay datos descifrados que dar).
class McpController extends ChangeNotifier {
  McpController({required this.available});

  /// Escritorio (no web ni móvil).
  final bool available;

  static const _kEnabled = 'mcp.enabled';
  static const _kToken = 'mcp.token';

  bool enabled = false;
  String token = '';
  String? error;
  McpServer? _server;
  Store? _store;
  bool _loaded = false;

  bool get running => _server != null;
  int get port => _server?.port ?? McpServer.defaultPort;
  String get url => 'http://127.0.0.1:$port/mcp';

  /// Para Claude Code (terminal).
  String get claudeCodeCommand =>
      'claude mcp add --transport http pnote $url '
      '--header "Authorization: Bearer $token"';

  /// Para Claude Desktop (claude_desktop_config.json): solo habla stdio, así que
  /// pasa por el puente mcp-remote.
  String get claudeDesktopConfig => const JsonEncoder.withIndent('  ').convert({
    'mcpServers': {
      'pnote': {
        'command': 'npx',
        'args': [
          '-y',
          'mcp-remote',
          url,
          '--header',
          'Authorization:Bearer $token',
        ],
      },
    },
  });

  static String _newToken() {
    final rng = Random.secure();
    return base64UrlEncode(List.generate(24, (_) => rng.nextInt(256)))
        .replaceAll('=', '');
  }

  Future<void> _load() async {
    if (_loaded) return;
    final p = await SharedPreferences.getInstance();
    enabled = p.getBool(_kEnabled) ?? false;
    token = p.getString(_kToken) ?? '';
    if (token.isEmpty) {
      token = _newToken();
      await p.setString(_kToken, token);
    }
    _loaded = true;
  }

  /// Las notas están abiertas: si está activado, arranca.
  Future<void> attach(Store store) async {
    if (!available) return;
    _store = store;
    await _load();
    if (enabled) await _start();
    notifyListeners();
  }

  /// Las notas se cierran (bloqueo o borrado).
  Future<void> detach() async {
    _store = null;
    await _stop();
    notifyListeners();
  }

  Future<void> setEnabled(bool on) async {
    await _load();
    enabled = on;
    await (await SharedPreferences.getInstance()).setBool(_kEnabled, on);
    if (on) {
      await _start();
    } else {
      await _stop();
    }
    notifyListeners();
  }

  /// Un token nuevo: los clientes configurados con el anterior dejan de entrar.
  Future<void> regenerateToken() async {
    await _load();
    token = _newToken();
    await (await SharedPreferences.getInstance()).setString(_kToken, token);
    if (running) {
      await _stop();
      await _start();
    }
    notifyListeners();
  }

  Future<void> _start() async {
    final store = _store;
    if (store == null || running) return;
    _server = await McpServer.start(McpProtocol(McpTools(store)), token: token);
    error = _server == null
        ? 'La porta ${McpServer.defaultPort} è occupata: chiudi l\'altra app '
              'che la usa e riprova.'
        : null;
  }

  Future<void> _stop() async {
    final s = _server;
    _server = null;
    await s?.stop();
  }
}
