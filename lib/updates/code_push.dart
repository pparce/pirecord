import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart' as shorebird;

/// En qué está esta instalación respecto a los parches publicados.
enum PatchStatus {
  /// Tiene el último parche (o el original, si no hay ninguno).
  upToDate,

  /// Hay un parche nuevo por descargar.
  outdated,

  /// Ya hay uno descargado: entra al volver a abrir la app.
  restartRequired,

  /// Esta instalación no recibe parches: depuración, `flutter build` en vez de
  /// `shorebird release`, web o Linux.
  unavailable,

  /// No se pudo comprobar (sin red, servidor caído): se reintenta más tarde.
  failed,
}

/// Las actualizaciones de código sobre la marcha (Shorebird). Todo lo que depende del
/// motor de parches pasa por aquí, para que [UpdateService] y los tests no toquen
/// `shorebird_code_push`.
///
/// Un parche solo lleva código Dart: cambiar lo nativo, añadir un plugin o subir la
/// versión de Flutter exige una release nueva (`shorebird release`; ver el README).
abstract interface class CodePushService {
  /// Si esta instalación puede recibir parches. Si no, lo demás no hace nada.
  bool get isAvailable;

  /// El parche que corre ahora, o `null` si va el original.
  Future<int?> installedPatch();

  /// Pregunta al servidor si hay algo nuevo. No descarga nada.
  Future<PatchStatus> check();

  /// Baja el parche y lo deja listo para el próximo arranque. Devuelve si salió bien.
  Future<bool> download();
}

/// [CodePushService] sobre Shorebird. `isAvailable` es falso en depuración y en las
/// builds de `flutter build`: en el día a día del desarrollo no hace nada. Los parches
/// se piden a la vía estable.
final class ShorebirdCodePushService implements CodePushService {
  ShorebirdCodePushService({shorebird.ShorebirdUpdater? updater})
    : _updater = updater ?? shorebird.ShorebirdUpdater();

  final shorebird.ShorebirdUpdater _updater;

  @override
  bool get isAvailable => _updater.isAvailable;

  @override
  Future<int?> installedPatch() async {
    if (!isAvailable) return null;
    try {
      return (await _updater.readCurrentPatch())?.number;
    } catch (e) {
      debugPrint('No se pudo leer el parche instalado ($e)');
      return null;
    }
  }

  @override
  Future<PatchStatus> check() async {
    if (!isAvailable) return PatchStatus.unavailable;
    try {
      return switch (await _updater.checkForUpdate()) {
        shorebird.UpdateStatus.upToDate => PatchStatus.upToDate,
        shorebird.UpdateStatus.outdated => PatchStatus.outdated,
        shorebird.UpdateStatus.restartRequired => PatchStatus.restartRequired,
        shorebird.UpdateStatus.unavailable => PatchStatus.unavailable,
      };
    } catch (e) {
      debugPrint('No se pudo comprobar si hay actualización ($e)');
      return PatchStatus.failed;
    }
  }

  @override
  Future<bool> download() async {
    if (!isAvailable) return false;
    try {
      await _updater.update();
      return true;
    } catch (e) {
      debugPrint('No se pudo descargar el parche ($e)');
      return false;
    }
  }
}
