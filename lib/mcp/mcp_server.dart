/// Servidor MCP local para Claude (u otro cliente MCP). Solo en escritorio; en la
/// web no existe.
library;

export 'mcp_server_stub.dart' if (dart.library.io) 'mcp_server_io.dart';
