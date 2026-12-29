import 'dart:async';

import 'package:pnote/sync/secure_channel.dart';

/// Un par de transportes conectados entre sí, en memoria.
class MemWire implements Wire {
  MemWire._(this._in, this._out);

  final StreamController<Object> _in;
  final StreamController<Object> _out;

  /// Lo que se ha mandado por este extremo (para comprobar que no va nada en claro).
  final sent = <Object>[];

  /// Conexión muerta sin que nadie se entere (p. ej. al suspender el
  /// ordenador): lo que se manda se pierde, pero sigue pareciendo abierta.
  bool dead = false;

  static (MemWire, MemWire) pair() {
    final a = StreamController<Object>();
    final b = StreamController<Object>();
    return (MemWire._(a, b), MemWire._(b, a));
  }

  @override
  Stream<Object> get incoming => _in.stream;

  @override
  void send(Object message) {
    sent.add(message);
    if (!dead && !_out.isClosed) _out.add(message);
  }

  @override
  Future<void> close() async {
    if (!_out.isClosed) await _out.close();
  }
}
