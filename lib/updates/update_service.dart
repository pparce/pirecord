import 'dart:async';

import 'package:flutter/widgets.dart';

import 'app_restarter.dart';
import 'code_push.dart';

/// En qué está la actualización de esta instalación.
enum UpdateStatus {
  /// Esta build no recibe parches (depuración, `flutter build`, web, Linux).
  unavailable,

  /// Al día: corre el último código publicado.
  upToDate,

  /// Preguntando al servidor.
  checking,

  /// Bajando el parche.
  downloading,

  /// Descargado: entra al volver a abrir la app.
  ready,

  /// No se pudo comprobar ni descargar; se reintenta al volver a la app.
  failed,
}

/// Mantiene la app con el último código publicado: al arrancar y al volver a ella
/// mira si hay parche, lo baja solo y lo deja listo. Nunca reinicia por su cuenta (se
/// perdería lo que estés haciendo): el parche entra en el siguiente arranque, y lo
/// cuenta el aviso «Aggiornamento pronto», con «Riavvia» en Android, Windows y macOS.
///
/// La comprobación no bloquea el arranque: va en un microtask.
class UpdateService extends ChangeNotifier {
  UpdateService({CodePushService? codePush, AppRestarter? restarter})
    : codePush = codePush ?? ShorebirdCodePushService(),
      restarter = restarter ?? const ProcessAppRestarter();

  final CodePushService codePush;
  final AppRestarter restarter;

  /// Volver a la app cada dos por tres no tiene que castigar al servidor de parches.
  static const minInterval = Duration(minutes: 30);

  UpdateStatus status = UpdateStatus.unavailable;

  /// El parche que corre ahora (`null`: el código del APK, sin parches).
  int? patch;

  /// Aplicar la vuelve a abrir sola: «Riavvia» en vez de «Chiudi e aggiorna».
  bool relaunches = false;

  /// El aviso se quitó con la X: no vuelve en esta sesión.
  bool dismissed = false;

  DateTime? _lastCheck;
  AppLifecycleListener? _life;

  bool get available => codePush.isAvailable;

  /// Si hay que enseñar el aviso de «listo».
  bool get showBanner => status == UpdateStatus.ready && !dismissed;

  void start() {
    if (!available) return;
    // Al volver a la app: cuando suele haber un parche sin haberla cerrado nunca.
    _life ??= AppLifecycleListener(onShow: check);
    unawaited(restarter.relaunches().then((v) => relaunches = v));
    Future<void>.microtask(check);
  }

  /// Mira si hay parche y, si lo hay, lo baja. [force] (el botón de Ajustes) se
  /// salta la espera entre comprobaciones.
  Future<void> check({bool force = false}) async {
    if (!available) {
      _set(UpdateStatus.unavailable);
      return;
    }
    switch (status) {
      case UpdateStatus.checking ||
          UpdateStatus.downloading ||
          UpdateStatus.ready:
        return; // ya hay uno en camino o esperando al reinicio
      case UpdateStatus.unavailable ||
          UpdateStatus.upToDate ||
          UpdateStatus.failed:
        break;
    }
    final now = DateTime.now();
    final last = _lastCheck;
    if (!force && last != null && now.difference(last) < minInterval) return;
    _lastCheck = now;

    patch = await codePush.installedPatch();
    _set(UpdateStatus.checking);
    switch (await codePush.check()) {
      case PatchStatus.unavailable:
        _set(UpdateStatus.unavailable);
      case PatchStatus.upToDate:
        _set(UpdateStatus.upToDate);
      case PatchStatus.failed:
        _set(UpdateStatus.failed);
      case PatchStatus.restartRequired:
        _set(UpdateStatus.ready);
      case PatchStatus.outdated:
        _set(UpdateStatus.downloading);
        final ok = await codePush.download();
        _set(ok ? UpdateStatus.ready : UpdateStatus.failed);
    }
  }

  void dismiss() {
    dismissed = true;
    notifyListeners();
  }

  Future<void> restart() => restarter.restart();

  void _set(UpdateStatus s) {
    status = s;
    notifyListeners();
  }

  @override
  void dispose() {
    _life?.dispose();
    super.dispose();
  }
}
