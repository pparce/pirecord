import 'dart:convert';

/// El QR que enseña el servidor de reenvío en `https://dominio/connetti`: su dirección
/// (`wss://…/relay`) y, en un servidor solo con invitación, el código de administrador
/// (quien lo lee queda como administrador). Lo genera `relay/lib/src/connect_page.dart`.
class ServerLink {
  const ServerLink(this.relayUrl, {this.adminCode});

  static const _prefix = 'NVS1:';

  final String relayUrl;
  final String? adminCode;

  String get host => Uri.tryParse(relayUrl)?.host ?? relayUrl;

  /// `null` si el texto no es el QR de un servidor.
  static ServerLink? tryParse(String text) {
    if (!text.startsWith(_prefix)) return null;
    try {
      final j = (jsonDecode(
        utf8.decode(base64Url.decode(text.substring(_prefix.length))),
      ) as Map).cast<String, Object?>();
      final url = (j['r'] as String? ?? '').trim();
      final u = Uri.tryParse(url);
      if (u == null ||
          (u.scheme != 'wss' && u.scheme != 'ws') ||
          u.host.isEmpty) {
        return null;
      }
      final code = (j['c'] as String?)?.trim();
      return ServerLink(
        url,
        adminCode: code == null || code.isEmpty ? null : code,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Lo que se escribe a mano como servidor (`note.dominio.it`, `https://note.dominio.it`,
/// `…/connetti` o ya `wss://…/relay`) → `wss://…/relay`. `null` si no es una dirección.
String? normalizeRelayUrl(String input) {
  var t = input.trim();
  if (t.isEmpty) return null;
  if (!t.contains('://')) t = 'https://$t';
  final u = Uri.tryParse(t);
  if (u == null || u.host.isEmpty) return null;
  final scheme = switch (u.scheme) {
    'https' || 'wss' => 'wss',
    'http' || 'ws' => 'ws',
    _ => null,
  };
  if (scheme == null) return null;
  final path =
      (u.path.isEmpty || u.path == '/' || u.path.startsWith('/connetti'))
      ? '/relay'
      : u.path;
  return '$scheme://${u.host}${u.hasPort ? ':${u.port}' : ''}$path';
}
