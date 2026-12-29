import 'dart:io';

import 'package:pnote_relay/relay.dart';

/// PORT (8080), DATA_DIR (buzones; sin él, solo en memoria), WEB_DIR (app web a
/// servir), ADMIN_CODE (con él, solo entra quien tenga invitación; sin él, abierto) y
/// PUBLIC_URL (`https://dominio`, para el QR de `/connetti` si no se deduce del proxy).
Future<void> main() async {
  final env = Platform.environment;
  final server = await RelayServer.start(
    port: int.tryParse(env['PORT'] ?? '') ?? 8080,
    dataDir: env['DATA_DIR'],
    webDir: env['WEB_DIR'],
    adminCode: env['ADMIN_CODE'],
    publicUrl: env['PUBLIC_URL'],
  );
  final open = (env['ADMIN_CODE'] ?? '').isEmpty;
  stdout.writeln(
    'pnote relay en :${server.port} (${open ? 'abierto' : 'solo con invitación'})',
  );
  stdout.writeln('Para conectar el móvil: abre /connetti en el navegador.');
  ProcessSignal.sigterm.watch().listen((_) async {
    await server.close();
    exit(0);
  });
}
