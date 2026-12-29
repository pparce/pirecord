import 'dart:math';

/// Un registro del almacén: un mapa de campos en el que cada campo lleva el sello
/// HLC de su última escritura. Es un CRDT "último en escribir gana" por campo:
/// fusionar dos copias es quedarse, campo a campo, con el sello mayor. La fusión es
/// conmutativa, asociativa e idempotente, así que da igual el orden en que lleguen
/// los cambios o si llegan repetidos.
class Rec {
  Rec(this.id, [Map<String, Field>? fields]) : fields = fields ?? {};

  final String id;
  final Map<String, Field> fields;

  /// Posición en el registro de cambios de *este* dispositivo (no viaja: cada
  /// dispositivo numera lo que tiene).
  int seq = 0;

  Object? operator [](String key) => fields[key]?.value;

  String get type => this['type'] as String? ?? '';
  bool get deleted => this['deleted'] == true;

  /// El sello más reciente de cualquier campo: sirve como "modificado por última vez".
  String get lastHlc => fields.values
      .map((f) => f.hlc)
      .fold('', (a, b) => a.compareTo(b) >= 0 ? a : b);

  int get updatedMillis {
    final h = lastHlc;
    if (h.isEmpty) return 0;
    return int.tryParse(h.split(':').first) ?? 0;
  }

  /// Fusiona [other] en este registro. Devuelve `true` si algo cambió.
  bool merge(Rec other) {
    var changed = false;
    other.fields.forEach((key, theirs) {
      final mine = fields[key];
      if (mine == null || theirs.hlc.compareTo(mine.hlc) > 0) {
        fields[key] = theirs;
        changed = true;
      }
    });
    return changed;
  }

  Map<String, Object?> toJson({bool withSeq = false}) => {
    'id': id,
    if (withSeq) 's': seq,
    'f': {
      for (final e in fields.entries) e.key: [e.value.value, e.value.hlc],
    },
  };

  static Rec fromJson(Map<String, Object?> json) {
    final raw = (json['f'] as Map).cast<String, Object?>();
    final rec = Rec(json['id'] as String, {
      for (final e in raw.entries)
        e.key: Field((e.value as List)[0], (e.value as List)[1] as String),
    });
    rec.seq = (json['s'] as num?)?.toInt() ?? 0;
    return rec;
  }

  Rec copy() => Rec(id, Map.of(fields))..seq = seq;
}

class Field {
  const Field(this.value, this.hlc);

  /// Cualquier valor JSON (texto, número, booleano, lista o mapa).
  final Object? value;
  final String hlc;
}

final _rng = Random.secure();

/// Identificador aleatorio de 128 bits en hexadecimal (sin coordinación entre
/// dispositivos). Byte a byte: en la web los enteros de más de 32 bits no valen para
/// operaciones de bits.
String newId() {
  final b = StringBuffer();
  for (var i = 0; i < 16; i++) {
    b.write(_rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
  }
  return b.toString();
}

/// Clave de orden entre dos posiciones (índice fraccionario muy simple): permite
/// insertar bloques sin renumerar a los demás, y dos inserciones concurrentes en el
/// mismo hueco quedan en un orden estable porque se desempatan por id.
String orderBetween(String? before, String? after) {
  const digits = '0123456789abcdefghijklmnopqrstuvwxyz';
  final a = before ?? '';
  final b = after ?? '';
  final out = StringBuffer();
  var i = 0;
  while (true) {
    final ca = i < a.length ? digits.indexOf(a[i]) : 0;
    final cb = i < b.length ? digits.indexOf(b[i]) : digits.length;
    if (cb - ca > 1) {
      out.write(digits[(ca + cb) ~/ 2]);
      return out.toString();
    }
    out.write(digits[ca]);
    i++;
  }
}
