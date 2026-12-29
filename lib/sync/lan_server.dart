/// Servidor en la red local: recibe conexiones WebSocket de los otros dispositivos y,
/// en el móvil, sirve además la versión web de la app. No existe en la web.
library;

export 'lan_server_stub.dart' if (dart.library.io) 'lan_server_io.dart';
