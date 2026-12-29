import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'backup.dart';
import 'backup_dir.dart';
import 'exchange.dart';
import 'server_backup.dart';
import 'store.dart';

/// Una copia de la carpeta de copias.
class BackupEntry {
  const BackupEntry(this.name, this.at, this.size);
  final String name;
  final DateTime at;
  final int size;
}

/// Copias de seguridad automáticas: cada [every] (mientras la app está abierta y
/// las notas desbloqueadas, que es cuando hay datos que copiar) se guarda una
/// copia cifrada en la carpeta de la app y se conservan las [keep] últimas.
///
/// Fuera de la app: en Android, además, cada copia diaria y una copia «viva»
/// (rehecha [liveDelay] después de cada cambio) van a `Documents/Pirecord`, que
/// sobrevive a desinstalar la app: al reinstalar se restauran con la contraseña
/// del backup. La carpeta de la app entra también en la copia de seguridad del
/// sistema en Google Drive, y cualquier copia se puede guardar a mano donde se
/// quiera (Drive, Archivos, un USB…) con el selector del sistema.
///
/// En tu servidor (opcional): una sola copia cifrada que se sobrescribe, como mucho
/// cada [serverEvery] mientras haya cambios. Se recupera desde cualquier dispositivo
/// con la contraseña del backup (ver server_backup.dart).
class BackupService extends ChangeNotifier {
  BackupService();

  static const keep = 10;

  /// Cuánto se espera tras el último cambio para rehacer la copia viva.
  static const liveDelay = Duration(seconds: 10);
  static const _livePrefix = 'pirecord-ultima-';

  /// Cada cuánto, en días: 0 = nunca.
  static const choices = [1, 7, 0];
  static String label(int days) => switch (days) {
    0 => 'Mai',
    1 => 'Ogni giorno',
    7 => 'Ogni settimana',
    _ => 'Ogni $days giorni',
  };

  static const _storage = FlutterSecureStorage(
    mOptions: MacOsOptions(usesDataProtectionKeychain: false),
  );
  static const _keyKey = 'backup.key';
  static const _everyKey = 'backup.every';
  static const _slotKey = 'backup.server';
  static const _serverAtKey = 'backup.serverAt';

  /// Como mucho una subida al servidor cada tanto (la copia se sobrescribe: no
  /// ocupa más, solo ahorra datos móviles y batería).
  static const serverEvery = Duration(hours: 1);

  BackupDir? _dir;
  BackupDir? _out;
  StreamSubscription<Object?>? _changes;
  Timer? _liveTimer;
  AppLifecycleListener? _life;

  /// Cuándo se escribió la última copia fuera de la app (en esta sesión).
  DateTime? outsideAt;

  /// Por qué no se pudo escribir fuera de la app, si falló.
  String? outsideError;

  /// Dónde están las copias de fuera de la app (`null` si aquí no hay).
  String? get outsidePath => _out?.path;
  BackupKey? _key;
  int _everyDays = 1;
  List<BackupEntry> _entries = const [];
  Store? _store;
  Timer? _timer;
  bool _loaded = false;
  bool busy = false;
  String? error;

  // Copia en el servidor.
  ServerSlot? _slot;
  DateTime? serverAt;
  String? serverError;
  bool serverBusy = false;
  bool _serverDirty = false;
  Timer? _serverTimer;
  String Function()? _serverUrl;
  String? Function()? _relayToken;

  /// Si se sube la copia al servidor.
  bool get serverOn => _slot != null;

  /// Si en esta plataforma se hacen copias (no en la web).
  bool get supported => _dir != null;
  bool get loaded => _loaded;
  bool get hasPassword => _key != null;
  int get everyDays => _everyDays;
  bool get enabled => hasPassword && _everyDays > 0;
  List<BackupEntry> get entries => _entries;
  DateTime? get last => _entries.isEmpty ? null : _entries.first.at;

  Future<void> init() async {
    try {
      _dir = await BackupDir.open();
      _out = await BackupDir.outside();
      final raw = await _storage.read(key: _keyKey);
      _key = raw == null
          ? null
          : BackupKey.fromJson(
              (jsonDecode(raw) as Map).cast<String, Object?>(),
            );
      _everyDays = int.tryParse(await _storage.read(key: _everyKey) ?? '') ?? 1;
      final slot = await _storage.read(key: _slotKey);
      _slot = slot == null
          ? null
          : ServerSlot.fromJson(
              (jsonDecode(slot) as Map).cast<String, Object?>(),
            );
      final at = int.tryParse(await _storage.read(key: _serverAtKey) ?? '');
      serverAt = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
      await _refresh();
    } catch (e) {
      debugPrint('Backup: $e');
    }
    _loaded = true;
    notifyListeners();
  }

  /// Empieza a vigilar el almacén abierto: una copia al rato de abrir si toca, y
  /// luego comprueba cada media hora.
  /// [serverUrl]: el servidor de reenvío elegido (`wss://…/relay`); la copia va a
  /// ese mismo servidor. [relayToken]: el token de este dispositivo allí, para los
  /// servidores que solo aceptan dispositivos invitados.
  void attach(
    Store store, {
    String Function()? serverUrl,
    String? Function()? relayToken,
  }) {
    _store = store;
    _serverUrl = serverUrl;
    _relayToken = relayToken;
    if (!supported) return;
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(minutes: 30), (_) {
      maybeRun();
      _maybeUpload();
    });
    Timer(const Duration(seconds: 20), maybeRun);
    _changes?.cancel();
    _changes = store.changes.listen((_) {
      _scheduleLive();
      _scheduleServer();
    });
    // Al irse a segundo plano (donde Android puede cerrarla), lo pendiente ya.
    _life?.dispose();
    _life = AppLifecycleListener(onHide: _flushLive);
    _scheduleLive(); // al abrir: que fuera de la app esté lo de ahora
    _scheduleServer(); // y en el servidor, si hace rato de la última
  }

  void detach() {
    _timer?.cancel();
    _timer = null;
    _serverTimer?.cancel();
    _serverTimer = null;
    _changes?.cancel();
    _changes = null;
    _life?.dispose();
    _life = null;
    _flushLive(); // antes de soltar el almacén
    _liveTimer = null;
    _store = null;
  }

  void _flushLive() {
    if (_liveTimer?.isActive ?? false) {
      _liveTimer!.cancel();
      unawaited(writeOutside());
    }
    if (_serverTimer?.isActive ?? false) {
      _serverTimer!.cancel();
      unawaited(_maybeUpload());
    }
  }

  // ---------------------------------------------------------------- servidor

  void _scheduleServer() {
    if (!serverOn || !hasPassword) return;
    _serverDirty = true;
    _serverTimer?.cancel();
    _serverTimer = Timer(liveDelay, _maybeUpload);
  }

  /// Sube si hay cambios sin subir y ya ha pasado [serverEvery] desde la última; si
  /// no ha pasado, lo deja programado para entonces.
  Future<void> _maybeUpload() async {
    if (!serverOn || !_serverDirty || serverBusy) return;
    final at = serverAt;
    if (at != null) {
      final wait = serverEvery - DateTime.now().difference(at);
      if (wait > Duration.zero) {
        _serverTimer?.cancel();
        _serverTimer = Timer(wait, _maybeUpload);
        return;
      }
    }
    await uploadToServer();
  }

  ServerBackupClient? _client() {
    final url = _serverUrl?.call() ?? '';
    final base = backupBase(url);
    return base == null ? null : ServerBackupClient(base);
  }

  /// Sube ya la copia al servidor (sustituye la que hubiera). Devuelve si salió bien.
  Future<bool> uploadToServer() async {
    final store = _store;
    final key = _key;
    final slot = _slot;
    if (store == null || key == null || slot == null || serverBusy) {
      return false;
    }
    final client = _client();
    if (client == null) {
      serverError = 'Nessun server: scegline uno in Impostazioni › Internet.';
      notifyListeners();
      return false;
    }
    serverBusy = true;
    notifyListeners();
    _serverDirty = false;
    try {
      final bytes = await sealBackup(exportPnote(store), key);
      final at = await client.upload(
        slot,
        bytes,
        relayToken: _relayToken?.call(),
      );
      serverAt = at;
      serverError = null;
      await _storage.write(
        key: _serverAtKey,
        value: '${at.millisecondsSinceEpoch}',
      );
      return true;
    } catch (e) {
      _serverDirty = true; // se reintenta en la próxima vuelta
      serverError = '$e';
      return false;
    } finally {
      serverBusy = false;
      notifyListeners();
    }
  }

  /// Activa la copia en el servidor. [password] es la del backup (si aún no hay,
  /// la estrena). Lanza [ServerBackupException] si no es la del backup.
  Future<bool> enableServer(String password) async {
    final key = _key;
    if (key != null) {
      final again = await BackupKey.derive(
        password,
        salt: key.salt,
        iterations: key.iterations,
      );
      if (!_same(again.bytes, key.bytes)) {
        throw const ServerBackupException('Non è la password del backup.');
      }
    } else {
      await setPassword(password);
      if (_everyDays == 0) await setEvery(1);
    }
    await _useSlot(await ServerSlot.derive(password));
    _serverDirty = true;
    final ok = await uploadToServer();
    if (!ok && (serverError ?? '').contains('altra persona')) {
      await _useSlot(null); // ese hueco es de otro: no se queda activado
    }
    return ok;
  }

  /// Deja de subir copias. Con [deleteRemote], borra también la del servidor.
  Future<void> disableServer({bool deleteRemote = false}) async {
    final slot = _slot;
    if (deleteRemote && slot != null) {
      await _client()?.delete(slot);
    }
    await _useSlot(null);
  }

  Future<void> _useSlot(ServerSlot? slot) async {
    _slot = slot;
    _serverTimer?.cancel();
    if (slot == null) {
      await _storage.delete(key: _slotKey);
      await _storage.delete(key: _serverAtKey);
      serverAt = null;
      serverError = null;
    } else {
      await _storage.write(key: _slotKey, value: jsonEncode(slot.toJson()));
    }
    notifyListeners();
  }

  /// Baja la copia del servidor con la contraseña del backup (en un dispositivo en
  /// blanco). `null` si no hay ninguna con esa contraseña.
  static Future<({Uint8List bytes, DateTime at})?> downloadFromServer(
    String relayUrl,
    String password,
  ) async {
    final base = backupBase(relayUrl);
    if (base == null) {
      throw const ServerBackupException('Nessun server configurato.');
    }
    return ServerBackupClient(base).download(await ServerSlot.derive(password));
  }

  static bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var d = 0;
    for (var i = 0; i < a.length; i++) {
      d |= a[i] ^ b[i];
    }
    return d == 0;
  }

  void _scheduleLive() {
    if (_out == null || !hasPassword) return;
    _liveTimer?.cancel();
    _liveTimer = Timer(liveDelay, writeOutside);
  }

  /// Rehace la copia viva fuera de la app y borra la anterior (solo las de esta
  /// instalación: las de otra no se ven, y se quedan como estaban).
  Future<void> writeOutside() async {
    final store = _store;
    final key = _key;
    final out = _out;
    if (store == null || key == null || out == null) return;
    try {
      final now = DateTime.now();
      final bytes = await sealBackup(exportPnote(store), key, at: now);
      final name = '$_livePrefix${_stamp(now)}.$backupExtension';
      await out.write(name, bytes);
      for (final old in await out.list()) {
        if (old.startsWith(_livePrefix) && old != name) {
          await _quietDelete(out, old);
        }
      }
      outsideAt = now;
      outsideError = null;
    } catch (e) {
      outsideError = '$e';
      debugPrint('Copia fuera de la app no hecha: $e');
    }
    notifyListeners();
  }

  /// Copia diaria también fuera de la app, quedan las [keep] últimas.
  Future<void> _mirror(String name, Uint8List bytes) async {
    final out = _out;
    if (out == null) return;
    try {
      await out.write(name, bytes);
      final daily = [
        for (final n in await out.list())
          if (n.startsWith('pirecord-') && !n.startsWith(_livePrefix)) n,
      ]; // del más nuevo al más viejo
      for (final n in daily.skip(keep)) {
        await _quietDelete(out, n);
      }
      outsideAt = DateTime.now();
      outsideError = null;
    } catch (e) {
      outsideError = '$e';
    }
  }

  static Future<void> _quietDelete(BackupDir dir, String name) async {
    try {
      await dir.delete(name);
    } catch (_) {}
  }

  /// Pone (o cambia) la contraseña de las copias. Las copias anteriores siguen
  /// abriéndose con su contraseña de entonces.
  Future<void> setPassword(String password) async {
    final key = await BackupKey.derive(password);
    await _storage.write(key: _keyKey, value: jsonEncode(key.toJson()));
    _key = key;
    notifyListeners();
    _scheduleLive();
    // La copia del servidor cambia de hueco con la contraseña: la nueva sube, la
    // vieja se borra.
    final old = _slot;
    if (old != null) {
      await _useSlot(await ServerSlot.derive(password));
      _serverDirty = true;
      if (await uploadToServer()) {
        try {
          await _client()?.delete(old);
        } catch (_) {}
      }
    }
  }

  Future<void> setEvery(int days) async {
    _everyDays = days;
    await _storage.write(key: _everyKey, value: '$days');
    notifyListeners();
    unawaited(maybeRun());
  }

  /// Hace una copia si está activado y ya toca.
  Future<void> maybeRun() async {
    if (!enabled || _store == null || busy) return;
    final l = last;
    final now = DateTime.now();
    // Con margen de una hora: «cada día» no se retrasa un día por minutos.
    if (l != null &&
        !l.isAfter(now) &&
        now.difference(l) <
            Duration(days: _everyDays) - const Duration(hours: 1)) {
      return;
    }
    await runNow();
  }

  /// Hace una copia ya. Devuelve la nueva, o `null` si no se pudo.
  Future<BackupEntry?> runNow() async {
    final store = _store;
    final key = _key;
    final dir = _dir;
    if (store == null || key == null || dir == null || busy) return null;
    busy = true;
    error = null;
    notifyListeners();
    try {
      final now = DateTime.now();
      final bytes = await sealBackup(exportPnote(store), key, at: now);
      final name = 'pirecord-${_stamp(now)}.$backupExtension';
      await dir.write(name, bytes);
      await _mirror(name, bytes);
      await _refresh();
      // Las más viejas fuera, quedan las [keep] últimas.
      for (final e in _entries.skip(keep)) {
        await dir.delete(e.name);
      }
      await _refresh();
      return _entries.firstWhere((e) => e.name == name);
    } catch (e) {
      error = '$e';
      debugPrint('Backup no hecho: $e');
      return null;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<Uint8List> read(BackupEntry e) => _dir!.read(e.name);

  /// Abre una copia: primero con la clave de este dispositivo (copias hechas
  /// aquí, sin pedir nada); si no, con [password].
  Future<Map<String, Object?>?> open(Uint8List raw, {String? password}) async {
    final key = _key;
    if (password == null) {
      if (key == null) return null;
      final h = backupHeader(raw);
      if (h['salt'] != base64Encode(key.salt)) return null; // otra contraseña
      try {
        return await openBackupWithKey(raw, key);
      } on BackupException {
        return null;
      }
    }
    return openBackup(raw, password);
  }

  Future<void> _refresh() async {
    final dir = _dir;
    if (dir == null) return;
    final list = <BackupEntry>[];
    for (final name in await dir.list()) {
      final at = _parseStamp(name);
      if (at == null) continue;
      list.add(BackupEntry(name, at, await dir.size(name)));
    }
    list.sort((a, b) => b.at.compareTo(a.at));
    _entries = list;
  }

  static String _two(int n) => n.toString().padLeft(2, '0');
  static String _stamp(DateTime t) =>
      '${t.year}${_two(t.month)}${_two(t.day)}-'
      '${_two(t.hour)}${_two(t.minute)}${_two(t.second)}';

  static DateTime? _parseStamp(String name) {
    final m = RegExp(
      r'(?:pirecord|precord|pnote)-(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)\.',
    ).firstMatch(name);
    if (m == null) return null;
    final p = [for (var i = 1; i <= 6; i++) int.parse(m[i]!)];
    return DateTime(p[0], p[1], p[2], p[3], p[4], p[5]);
  }

  @override
  void dispose() {
    detach();
    super.dispose();
  }
}
