import 'dart:convert';
import 'dart:typed_data';

import 'record.dart';
import 'store.dart';

/// Una nota fantasma: un texto, una imagen o un fichero que se pasa a los demás
/// dispositivos enlazados y desaparece de todos en cuanto se copia en uno.
///
/// Es un registro aparte (`type: ghost`), no una nota: no sale en Home entre las
/// notas, ni en la búsqueda, ni en los espacios, ni se comparte con otras personas.
class Ghost {
  const Ghost(this.rec);
  final Rec rec;

  String get id => rec.id;
  String get what => rec['what'] as String? ?? 'text';
  bool get isText => what == 'text';
  bool get isImage => what == 'image';
  String get text => rec['text'] as String? ?? '';
  String get name => rec['name'] as String? ?? '';

  /// Id y nombre del dispositivo que la mandó.
  String get from => rec['from'] as String? ?? '';
  String get device => rec['device'] as String? ?? '';
  int get at => (rec['at'] as num?)?.toInt() ?? 0;

  Uint8List get bytes => base64Decode(rec['data'] as String? ?? '');
}

/// El correo del servidor admite mensajes de 8 MB, ya cifrados y en base64.
const maxGhostBytes = 5 * 1024 * 1024;

extension Ghosts on Store {
  /// Las que están esperando, de la más nueva a la más vieja.
  List<Ghost> get ghosts =>
      ofType('ghost').map(Ghost.new).toList()
        ..sort((a, b) => b.at.compareTo(a.at));

  Ghost? ghost(String id) => switch (get(id)) {
    final r? when r.type == 'ghost' && !r.deleted => Ghost(r),
    _ => null,
  };

  String sendGhostText(String text, {required String device}) =>
      _send({'what': 'text', 'text': text}, device);

  String sendGhostFile(
    Uint8List bytes, {
    required String name,
    required String device,
    bool image = false,
  }) {
    if (bytes.length > maxGhostBytes) {
      throw ArgumentError.value(bytes.length, 'bytes', 'demasiado grande');
    }
    return _send({
      'what': image ? 'image' : 'file',
      'name': name,
      'data': base64Encode(bytes),
    }, device);
  }

  String _send(Map<String, Object?> content, String device) {
    final id = newId();
    put(id, {
      'type': 'ghost',
      ...content,
      'from': nodeId,
      'device': device,
      'at': DateTime.now().millisecondsSinceEpoch,
    });
    return id;
  }

  /// Ya copiada (o descartada): desaparece de todos los dispositivos. También su
  /// contenido, que en un registro borrado se quedaría guardado.
  void removeGhost(String id) {
    if (ghost(id) == null) return;
    put(id, {'deleted': true, 'text': null, 'data': null, 'name': null});
  }
}
