import 'mcp_protocol.dart';

class McpServer {
  McpServer._();

  static const defaultPort = 47830;
  static bool get supported => false;

  int get port => 0;

  static Future<McpServer?> start(
    McpProtocol protocol, {
    required String token,
    int port = defaultPort,
  }) async => null;

  Future<void> stop() async {}
}
