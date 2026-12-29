import 'dart:async';

import 'package:web_socket_channel/web_socket_channel.dart';

import 'secure_channel.dart';

/// Un WebSocket como [Wire].
class ChannelWire implements Wire {
  ChannelWire(this._channel)
    : incoming = _channel.stream.map((m) => m as Object);

  final WebSocketChannel _channel;

  @override
  final Stream<Object> incoming;

  @override
  void send(Object message) => _channel.sink.add(message);

  @override
  Future<void> close() async {
    try {
      await _channel.sink.close().timeout(const Duration(seconds: 2));
    } catch (_) {}
  }

  /// Abre un WebSocket a `ws://ip:puerto/ws`. Devuelve `null` si no responde.
  static Future<ChannelWire?> connect(String address) async {
    try {
      final channel = WebSocketChannel.connect(Uri.parse('ws://$address/ws'));
      await channel.ready.timeout(const Duration(seconds: 4));
      return ChannelWire(channel);
    } catch (_) {
      return null;
    }
  }
}
