import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';

import 'release_installer.dart';
import 'release_manifest.dart';

enum ReleaseStatus {
  /// Al día, o aún sin comprobar.
  idle,
  checking,

  /// Hay una versión nueva: espera a que la persona diga que sí.
  available,
  downloading,

  /// Abriendo el instalador.
  installing,

  /// No se pudo comprobar.
  checkFailed,

  /// No se pudo descargar o instalar: se puede reintentar.
  installFailed,
}

/// Versiones completas (instaladores), para lo que un parche de Shorebird no lleva y
/// para Linux. Mira solo si hay una nueva; descargar e instalar, solo con [install],
/// que es el «sí» de la persona.
class ReleaseService extends ChangeNotifier {
  ReleaseService({
    ReleaseInstaller? installer,
    http.Client? client,
    Future<int?> Function()? currentBuild,
    this.publicKey = defaultPublicKey,
    String? platform,
    bool? enabled,
  }) : _client = client,
       _currentBuild = currentBuild ?? _installedBuild,
       platform = platform ?? defaultTargetPlatform.name.toLowerCase(),
       installer =
           installer ?? (kIsWeb ? null : ReleaseInstaller.forPlatform()),
       _enabled = enabled ?? (!kIsWeb && kReleaseMode);

  static const defaultPublicKey =
      'lqIYtG3jCZNvGw+k5MqjAIbzjfE6PS+5EZ14vF7+fDM=';
  static final feed = Uri.parse(
    'https://github.com/pparce/pirecord-releases/releases/latest/download/latest.json',
  );
  static const minInterval = Duration(hours: 6);

  final ReleaseInstaller? installer;
  final String publicKey;
  final String platform;
  final bool _enabled;
  final http.Client? _client;
  final Future<int?> Function() _currentBuild;

  ReleaseStatus status = ReleaseStatus.idle;
  ReleaseAsset? release;

  /// Compilación instalada (`null` hasta la primera comprobación).
  int? build;

  /// De 0 a 1, mientras descarga.
  double progress = 0;
  bool dismissed = false;

  DateTime? _lastCheck;
  AppLifecycleListener? _life;
  Timer? _timer;

  bool get available => _enabled && installer != null;

  bool get busy =>
      status == ReleaseStatus.checking ||
      status == ReleaseStatus.downloading ||
      status == ReleaseStatus.installing;

  bool get showBanner =>
      release != null && !dismissed && status != ReleaseStatus.checking;

  static Future<int?> _installedBuild() async =>
      int.tryParse((await PackageInfo.fromPlatform()).buildNumber);

  void start() {
    if (!available) return;
    _life ??= AppLifecycleListener(onShow: check);
    // En escritorio la app pasa días abierta.
    _timer ??= Timer.periodic(minInterval, (_) => check());
    Future<void>.microtask(check);
  }

  Future<void> check({bool force = false}) async {
    if (!available || busy) return;
    final now = DateTime.now();
    final last = _lastCheck;
    if (!force && last != null && now.difference(last) < minInterval) return;
    _lastCheck = now;
    _set(ReleaseStatus.checking);
    final client = _client ?? http.Client();
    try {
      build = await _currentBuild();
      final res = await client.get(feed).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}', uri: feed);
      }
      final m = await ReleaseManifest.verify(res.body, publicKey);
      final found = m.assets[platform];
      final mine = build;
      release = found != null && mine != null && found.build > mine
          ? found
          : null;
      _set(release == null ? ReleaseStatus.idle : ReleaseStatus.available);
    } catch (e) {
      debugPrint('No se pudo comprobar si hay versión nueva ($e)');
      _set(
        release == null ? ReleaseStatus.checkFailed : ReleaseStatus.available,
      );
    } finally {
      if (_client == null) client.close();
    }
  }

  /// Descarga la versión nueva, la comprueba y la instala.
  Future<void> install() async {
    final r = release, i = installer;
    if (r == null || i == null || busy) return;
    dismissed = false;
    try {
      File? file;
      if (!i.downloadsItself) {
        progress = 0;
        _set(ReleaseStatus.downloading);
        file = await _download(r, i);
      }
      _set(ReleaseStatus.installing);
      await i.install(file);
      // Si vuelve (Android, macOS), lo decide el sistema: se puede repetir.
      _set(ReleaseStatus.available);
    } catch (e) {
      debugPrint('No se pudo instalar la versión nueva ($e)');
      _set(ReleaseStatus.installFailed);
    }
  }

  Future<File> _download(ReleaseAsset r, ReleaseInstaller i) async {
    final dir = await i.downloadDir();
    if (await dir.exists()) await dir.delete(recursive: true);
    await dir.create(recursive: true);
    final part = File('${dir.path}/${i.fileName}.part');
    final client = _client ?? http.Client();
    final out = part.openWrite();
    try {
      final res = await client
          .send(http.Request('GET', r.url))
          .timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        throw HttpException('HTTP ${res.statusCode}', uri: r.url);
      }
      final hash = Sha256().toSync().newHashSink();
      var got = 0;
      await out.addStream(
        res.stream.timeout(const Duration(seconds: 60)).map((chunk) {
          got += chunk.length;
          if (got > r.size) throw const FormatException('Tamaño inesperado');
          hash.add(chunk);
          final p = got / r.size;
          if (p - progress >= 0.01 || got == r.size) {
            progress = p;
            notifyListeners();
          }
          return chunk;
        }),
      );
      await out.close();
      hash.close();
      final sum = hash
          .hashSync()
          .bytes
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      if (got != r.size || sum != r.sha256) {
        throw const FormatException('El fichero no es el publicado');
      }
      return await part.rename('${dir.path}/${i.fileName}');
    } catch (_) {
      try {
        await out.close();
      } catch (_) {}
      if (await part.exists()) await part.delete();
      rethrow;
    } finally {
      if (_client == null) client.close();
    }
  }

  void dismiss() {
    dismissed = true;
    notifyListeners();
  }

  void _set(ReleaseStatus s) {
    status = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _life?.dispose();
    _timer?.cancel();
    super.dispose();
  }
}
