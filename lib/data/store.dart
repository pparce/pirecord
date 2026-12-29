import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/hlc.dart';
import 'record.dart';
import 'vault.dart';

/// Un cambio aplicado al almacén. [origin] es el id del dispositivo del que llegó
/// (`null` si se hizo aquí), para no devolvérselo al mismo que lo mandó.
class Change {
  const Change(this.rec, this.origin);
  final Rec rec;
  final String? origin;
}

/// Almacén local de registros (CRDT LWW por campo) con registro de cambios.
///
/// Cada cambio, local o recibido, recibe un número de secuencia creciente en este
/// dispositivo. Sincronizar con otro es pedirle "todo lo tuyo con secuencia mayor
/// que N", donde N es lo último que ya nos llegó de él.
class Store extends ChangeNotifier {
  Store._(this._vault, this.nodeId, this.meta, this._recs, this._seq)
    : clock = HlcClock(nodeId);

  final Vault? _vault;
  final String nodeId;
  final HlcClock clock;

  /// Datos de este dispositivo que no son notas (identidad, dispositivos enlazados,
  /// cursores de sincronización). Viajan cifrados en el mismo almacén, nunca por red.
  final Map<String, Object?> meta;

  final Map<String, Rec> _recs;
  int _seq;
  final _changes = StreamController<Change>.broadcast(sync: true);
  Timer? _saveTimer;

  int get seq => _seq;
  Stream<Change> get changes => _changes.stream;
  Vault? get vault => _vault;

  static Future<Store> open(
    Vault vault, {
    required String Function() newNodeId,
  }) async {
    final data = await vault.load() ?? const {};
    final meta = (data['meta'] as Map?)?.cast<String, Object?>() ?? {};
    final node = meta['node'] as String? ?? newNodeId();
    meta['node'] = node;
    final recs = <String, Rec>{};
    for (final r in (data['recs'] as List?) ?? const []) {
      final rec = Rec.fromJson((r as Map).cast<String, Object?>());
      recs[rec.id] = rec;
    }
    final store = Store._(
      vault,
      node,
      meta,
      recs,
      (data['seq'] as num?)?.toInt() ?? 0,
    );
    for (final r in recs.values) {
      for (final f in r.fields.values) {
        store.clock.receive(f.hlc);
      }
    }
    return store;
  }

  /// Almacén solo en memoria (tests).
  @visibleForTesting
  static Store memory(String node) =>
      Store._(null, node, {'node': node}, {}, 0);

  Rec? get(String id) => _recs[id];

  Iterable<Rec> get all => _recs.values.where((r) => !r.deleted);

  Iterable<Rec> ofType(String type) => all.where((r) => r.type == type);

  /// Escribe campos en un registro (lo crea si no existe). Cada campo lleva un
  /// sello HLC nuevo.
  Rec put(String id, Map<String, Object?> values) {
    final patch = Rec(id, {
      for (final e in values.entries) e.key: Field(e.value, clock.now()),
    });
    final rec = _recs.putIfAbsent(id, () => Rec(id));
    rec.merge(patch);
    _bump(rec, null);
    return rec;
  }

  void delete(String id) => put(id, {'deleted': true});

  /// Aplica un registro recibido de otro dispositivo. Devuelve `true` si cambió algo.
  bool applyRemote(Rec incoming, String fromPeer) {
    for (final f in incoming.fields.values) {
      clock.receive(f.hlc);
    }
    final rec = _recs.putIfAbsent(incoming.id, () => Rec(incoming.id));
    if (!rec.merge(incoming)) return false;
    _bump(rec, fromPeer);
    return true;
  }

  /// Registros con secuencia mayor que [since], en orden de secuencia.
  List<Rec> since(int since) {
    final list = _recs.values.where((r) => r.seq > since).toList()
      ..sort((a, b) => a.seq.compareTo(b.seq));
    return list;
  }

  /// Tras recibir todo de otro teléfono: numera de nuevo cada registro por encima de
  /// [floor] (la última secuencia del teléfono anterior). Los dispositivos enlazados
  /// piden «lo tuyo con secuencia mayor que N», con N de la numeración del teléfono
  /// anterior: así lo reciben todo una vez (se funde sin duplicar) y nada se les pierde.
  void renumberAbove(int floor) {
    if (_seq < floor) _seq = floor;
    final list = _recs.values.toList()..sort((a, b) => a.seq.compareTo(b.seq));
    for (final r in list) {
      r.seq = ++_seq;
    }
    notifyListeners();
    scheduleSave();
  }

  void _bump(Rec rec, String? origin) {
    rec.seq = ++_seq;
    _changes.add(Change(rec, origin));
    notifyListeners();
    scheduleSave();
  }

  void scheduleSave() {
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 400), flush);
  }

  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    final v = _vault;
    if (v == null) return;
    try {
      await _save(v);
      saveError = null;
    } catch (e) {
      // En la web, localStorage tiene cuota (unos 5 MB): con muchas imágenes se llena.
      saveError = '$e';
      debugPrint('No se pudo guardar el almacén: $e');
      notifyListeners();
    }
  }

  /// Último error al guardar a disco (`null` si el último guardado fue bien).
  String? saveError;

  Future<void> _save(Vault v) async {
    await v.save({
      'v': 1,
      'seq': _seq,
      'meta': meta,
      'recs': [for (final r in _recs.values) r.toJson(withSeq: true)],
    });
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    _changes.close();
    super.dispose();
  }
}
