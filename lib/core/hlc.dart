/// Reloj lógico híbrido (HLC): marca cada escritura con un sello que se puede
/// comparar entre dispositivos aunque sus relojes no vayan a la par.
///
/// El sello se guarda como texto (`milis:contador:nodo`) con anchos fijos, de modo
/// que comparar dos sellos es comparar dos cadenas. El nodo desempata dos escrituras
/// en el mismo milisegundo y con el mismo contador.
class Hlc implements Comparable<Hlc> {
  const Hlc(this.millis, this.counter, this.node);

  final int millis;
  final int counter;
  final String node;

  static const zero = Hlc(0, 0, '');

  static Hlc parse(String s) {
    final parts = s.split(':');
    return Hlc(
      int.parse(parts[0]),
      int.parse(parts[1], radix: 36),
      parts.sublist(2).join(':'),
    );
  }

  String pack() =>
      '${millis.toString().padLeft(15, '0')}:'
      '${counter.toRadixString(36).padLeft(4, '0')}:$node';

  @override
  int compareTo(Hlc other) => pack().compareTo(other.pack());

  @override
  String toString() => pack();
}

/// Genera sellos crecientes para este dispositivo y absorbe los que llegan de fuera,
/// para que una escritura local posterior a una remota siempre gane.
class HlcClock {
  HlcClock(this.node, {int Function()? wallClock})
    : _wall = wallClock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final String node;
  final int Function() _wall;
  int _millis = 0;
  int _counter = 0;

  String now() {
    final wall = _wall();
    if (wall > _millis) {
      _millis = wall;
      _counter = 0;
    } else {
      _counter++;
    }
    return Hlc(_millis, _counter, node).pack();
  }

  void receive(String packed) {
    final remote = Hlc.parse(packed);
    final wall = _wall();
    final top = [wall, _millis, remote.millis].reduce((a, b) => a > b ? a : b);
    if (top == _millis && top == remote.millis) {
      _counter = (_counter > remote.counter ? _counter : remote.counter) + 1;
    } else if (top == _millis) {
      _counter++;
    } else if (top == remote.millis) {
      _counter = remote.counter + 1;
    } else {
      _counter = 0;
    }
    _millis = top;
  }
}
