import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import 'ai/download_notification.dart';
import 'ai/gemini_model.dart';
import 'ai/local_model.dart';
import 'data/backup_service.dart';
import 'data/blob_store.dart';
import 'data/notes.dart';
import 'data/record.dart';
import 'data/store.dart';
import 'mcp/mcp_controller.dart';
import 'notify/ghost_alerts.dart';
import 'notify/notifications.dart';
import 'notify/reminders.dart';
import 'voice/transcriber.dart';
import 'data/vault.dart';
import 'data/web_bundle.dart';
import 'sync/phone_transfer.dart';
import 'updates/release_service.dart';
import 'updates/update_service.dart';
import 'security/device_auth.dart';
import 'sync/secure_channel.dart';
import 'sync/sync_service.dart';

enum Phase {
  loading,

  /// Primer arranque en escritorio / web: hay que crear la contraseña.
  setup,

  /// Hay almacén pero falta desbloquearlo (contraseña, o huella en el móvil).
  locked,
  ready,
  error,
}

/// Estado de arranque de la app y punto de acceso al almacén y a la sincronización.
class AppState extends ChangeNotifier {
  Phase phase = Phase.loading;
  String? error;

  late BlobStore _blobs;
  Store? store;
  SyncService? sync;

  /// El modelo de IA local (opcional; se descarga si el usuario lo acepta).
  final ai = LocalModel();

  /// La IA en línea (Gemini), si hay clave. Cuando la hay, manda sobre la local.
  late final gemini = GeminiModel(() => store);

  /// La IA que interpreta las frases: Gemini si hay clave, si no la local.
  IntentInterpreter get interpreter => gemini.ready ? gemini : ai;

  /// La descarga del modelo, también en la barra de notificaciones.
  late final _aiNotification = DownloadNotification(ai);

  /// Servidor MCP para Claude, en escritorio.
  /// Copias de seguridad automáticas y cifradas.
  final backup = BackupService();

  /// Los avisos de las notas: programados en el sistema y dentro de la app.
  final reminders = ReminderService();

  /// Las notas fantasma que llegan de otro dispositivo.
  final ghostAlerts = GhostAlerts();

  /// Transcripción de audios con TinyASR o Whisper (modelo por dispositivo).
  final transcriber = Transcriber();
  final mcp = McpController(available: !kIsWeb && !isHub);

  /// Parches de código (Shorebird): solo en el APK publicado con `shorebird release`.
  final updates = UpdateService();

  /// Versiones completas: avisa y, si se acepta, descarga e instala.
  ReleaseService releases = ReleaseService();

  /// El móvil (Android / iOS) es el dispositivo principal.
  static bool get isHub =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  static String get platformName =>
      kIsWeb ? 'web' : defaultTargetPlatform.name.toLowerCase();

  static String get defaultDeviceName => kIsWeb
      ? 'Browser'
      : switch (defaultTargetPlatform) {
          TargetPlatform.android || TargetPlatform.iOS => 'Telefono',
          TargetPlatform.macOS => 'Mac',
          TargetPlatform.windows => 'PC Windows',
          TargetPlatform.linux => 'PC Linux',
          _ => 'Dispositivo',
        };

  Future<void> boot() async {
    _aiNotification; // empieza a escuchar antes de que arranque una descarga
    // Pronto, para saber si se abrió la app tocando un aviso.
    unawaited(Notifications.init());
    unawaited(ai.init());
    unawaited(transcriber.init());
    unawaited(backup.init());
    updates.start();
    releases.start();
    try {
      _blobs = await BlobStore.open();
      final mode = await Vault.probe(_blobs);
      if (isHub) {
        if (mode == VaultMode.none) {
          await _open(await Vault.createWithDeviceKey(_blobs));
        } else {
          await _bootWithDevice();
        }
      } else if (mode == VaultMode.device) {
        // Escritorio enlazado sin contraseña: la clave está en el llavero del
        // sistema; además, Touch ID (o lo que tenga) como en el móvil, como
        // mucho una vez cada [DeviceAuth.interval].
        deviceLock = true;
        await _bootWithDevice();
      } else {
        phase = mode == VaultMode.none ? Phase.setup : Phase.locked;
        notifyListeners();
      }
    } catch (e) {
      _fail(e);
    }
  }

  /// Se abre con el bloqueo del sistema (huella, Touch ID, PIN…) y no con una
  /// contraseña propia: el móvil siempre; el escritorio enlazado sin contraseña.
  bool deviceLock = isHub;

  /// Móvil (y escritorio sin contraseña): huella / PIN del sistema para abrir (como mucho una vez cada
  /// [DeviceAuth.interval]). Si el teléfono no tiene ningún
  /// bloqueo configurado se abre igual (los datos siguen cifrados con la clave del
  /// llavero), y en Ajustes se avisa.
  /// Arranque con la clave del dispositivo. Si no hay que pedir la huella (sin
  /// biometría, o desbloqueado hace poco), se abre directo desde el logo: la
  /// pantalla de bloqueo solo aparece cuando de verdad se va a pedir algo.
  Future<void> _bootWithDevice() async {
    if (!await DeviceAuth.available() || await DeviceAuth.recentlyUnlocked()) {
      await _open(await Vault.openWithDeviceKey(_blobs));
      return;
    }
    phase = Phase.locked;
    notifyListeners();
    await unlockWithDevice();
  }

  Future<void> unlockWithDevice() async {
    try {
      if (await DeviceAuth.available()) {
        final ok = await DeviceAuth.unlock('Sblocca le tue note');
        if (!ok) return;
      }
      await _open(await Vault.openWithDeviceKey(_blobs));
    } catch (e) {
      _fail(e);
    }
  }

  /// En escritorio se puede empezar sin contraseña si las notas vienen del
  /// móvil: la clave va al llavero del sistema (Llavero en macOS, DPAPI en
  /// Windows, libsecret en Linux). En la web no hay llavero seguro: siempre
  /// contraseña.
  static bool get canUseDeviceKey => !kIsWeb && !isHub;

  /// Al entrar, abrir directamente el QR para enlazar con el móvil.
  bool pairOnStart = false;

  /// «Ho già pnote sul telefono»: sin contraseña, y directo al QR.
  Future<void> startLinkedToPhone() async {
    phase = Phase.loading;
    notifyListeners();
    try {
      pairOnStart = true;
      deviceLock = true;
      await _open(await Vault.createWithDeviceKey(_blobs));
    } catch (e) {
      pairOnStart = false;
      _fail(e);
    }
  }

  Future<void> createPassword(String password) async {
    deviceLock = isHub;
    phase = Phase.loading;
    notifyListeners();
    try {
      await _open(await Vault.createWithPassword(_blobs, password));
    } catch (e) {
      _fail(e);
    }
  }

  /// Si [password] es la de este dispositivo (sin abrir nada: solo la comprueba).
  Future<bool> checkPassword(String password) async =>
      !deviceLock && await Vault.openWithPassword(_blobs, password) != null;

  /// Devuelve `false` si la contraseña no es la buena.
  Future<bool> unlockWithPassword(String password) async {
    final vault = await Vault.openWithPassword(_blobs, password);
    if (vault == null) return false;
    try {
      await _open(vault);
    } catch (e) {
      _fail(e);
    }
    return true;
  }

  Future<void> lock() async {
    // Bloquear a mano: al volver, huella aunque no haya pasado el plazo.
    await DeviceAuth.forget();
    await mcp.detach();
    backup.detach();
    reminders.detach(); // lo programado en el sistema sigue saliendo
    ghostAlerts.detach();
    await store?.flush();
    await sync?.stop();
    sync?.dispose();
    store?.dispose();
    sync = null;
    store = null;
    phase = Phase.locked;
    notifyListeners();
  }

  /// Borra todo lo de este dispositivo (almacén, identidad y enlaces).
  Future<void> wipe() async {
    await mcp.detach();
    reminders.detach();
    ghostAlerts.detach();
    await reminders.cancelAll();
    await sync?.stop();
    sync = null;
    store = null;
    await Vault.wipe(_blobs);
    if (!kIsWeb) await DeviceAuth.clearPassword();
    phase = Phase.loading;
    notifyListeners();
    await boot();
  }

  Future<void> _open(Vault vault) async {
    final s = await Store.open(vault, newNodeId: newId);
    final identity = await _identity(s);
    s.ensureDefaults();
    final web = isHub ? await WebBundle.load() : null;
    final sv = SyncService(s, identity, isHub: isHub, webAsset: web?.read);
    store = s;
    sync = sv;
    phase = Phase.ready;
    notifyListeners();
    await s.flush();
    unawaited(mcp.attach(s));
    backup.attach(
      s,
      serverUrl: () => relayUrlOf(s),
      relayToken: () => s.meta['relayToken'] as String?,
    );
    reminders.inbox.mine = () => {sv.person.id, s.nodeId};
    reminders.attach(s);
    ghostAlerts.attach(s);
    await sv.useRelay(relayUrlOf(s));
    await sv.start();
  }

  Future<Identity> _identity(Store s) async {
    var raw = (s.meta['identity'] as Map?)?.cast<String, Object?>();
    if (raw == null) {
      final rng = Random.secure();
      raw = {
        'id': s.nodeId,
        'name': defaultDeviceName,
        'platform': platformName,
        'seed': base64Encode(List.generate(32, (_) => rng.nextInt(256))),
      };
      s.meta['identity'] = raw;
    }
    return Identity.fromSeed(
      id: raw['id'] as String,
      name: raw['name'] as String,
      platform: raw['platform'] as String,
      seed: base64Decode(raw['seed'] as String),
    );
  }

  /// Cambia el nombre con el que este dispositivo se presenta a los demás.
  Future<void> rename(String name) async {
    final s = store;
    if (s == null) return;
    final raw = Map<String, Object?>.from(s.meta['identity'] as Map)
      ..['name'] = name;
    s.meta['identity'] = raw;
    await _restartSync(s);
  }

  /// Vuelve a montar la sincronización con lo que haya ahora en el almacén (otro
  /// nombre, otra identidad).
  Future<void> _restartSync(Store s) async {
    await _stopSync();
    await _startSync(s);
  }

  Future<void> _stopSync() async {
    final old = sync;
    await old?.stop();
    old?.dispose(); // deja de escuchar los cambios del almacén
  }

  Future<void> _startSync(Store s) async {
    await s.flush();
    final id = await _identity(s);
    final web = isHub ? await WebBundle.load() : null;
    sync = SyncService(s, id, isHub: isHub, webAsset: web?.read);
    notifyListeners();
    await sync!.useRelay(relayUrlOf(s));
    await sync!.start();
  }

  /// Teléfono nuevo: adopta lo que manda el viejo y pasa a ser el principal.
  Future<void> adoptPhone(TransferPackage p) async {
    final s = store;
    if (s == null) throw const TransferException('Sblocca prima l\'app.');
    // Sin sincronizar mientras tanto: lo recibido no se reenvía a nadie como propio.
    await _stopSync();
    adoptTransfer(s, p);
    await _startSync(s);
  }

  /// Teléfono viejo, ya pasado todo al nuevo: identidad nueva y sin enlaces.
  Future<void> handOverPhone() async {
    final s = store;
    if (s == null) return;
    await _stopSync();
    forgetHandover(s);
    await _startSync(s);
  }

  /// Servidor de reenvío por defecto: ninguno (la app funciona sola; para varios
  /// dispositivos se conecta uno con su QR). Salvo el fijado al compilar
  /// (`--dart-define=RELAY_URL=wss://…/relay`) o, en la web servida por el propio
  /// servidor, el mismo dominio. Quien ya usaba uno lo conserva: `relayUrl` queda
  /// guardado en el almacén.
  static String get defaultRelayUrl {
    const fromBuild = String.fromEnvironment('RELAY_URL');
    if (fromBuild.isNotEmpty) return fromBuild;
    if (kIsWeb && Uri.base.scheme == 'https') {
      return 'wss://${Uri.base.host}${Uri.base.hasPort ? ':${Uri.base.port}' : ''}/relay';
    }
    return '';
  }

  /// El elegido en Ajustes (también vacío = ninguno) o, si nunca se tocó, el de defecto.
  static String relayUrlOf(Store s) => s.meta.containsKey('relayUrl')
      ? s.meta['relayUrl'] as String
      : defaultRelayUrl;

  Future<void> setRelayUrl(String url) async {
    await sync?.useRelay(url);
    await store?.flush();
    notifyListeners();
  }

  void _fail(Object e) {
    error = '$e';
    phase = Phase.error;
    notifyListeners();
  }
}
