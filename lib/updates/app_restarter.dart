import 'dart:io' show Platform, Process, ProcessStartMode, exit;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Cerrar la app para que entre el parche descargado.
///
/// Un parche se carga al arrancar el proceso: «aplicar ahora» es por fuerza «cerrar
/// ahora». Android, Windows y macOS lo hacen; en iOS cerrar la app por código es
/// motivo de rechazo, así que allí [canRestart] es falso y el aviso solo lo cuenta.
abstract interface class AppRestarter {
  /// Si en esta plataforma se puede ofrecer el botón.
  bool get canRestart;

  /// Si [restart] la vuelve a abrir sola (Android con el reinicio nativo) o solo la
  /// cierra.
  Future<bool> relaunches();

  /// Cierra la app (y, si [relaunches], la vuelve a abrir). No vuelve.
  Future<void> restart();
}

/// En Android: el canal `app.pnote/restart` de `MainActivity` abre una tarea nueva de
/// la app y termina el proceso. Sin él (un APK anterior que recibe esto por parche),
/// se cierra con `SystemNavigator.pop` y `exit(0)`. Matar el proceso no es opcional:
/// si sigue vivo, Android reanuda el mismo motor y el parche no entra.
///
/// En Windows y macOS: lanza una copia nueva, desligada de esta, y termina el proceso.
/// En macOS va por `open` tras una espera breve, para que el sistema no la confunda con
/// la que se está cerrando y la abra como app (Dock, menú), no como un binario suelto.
final class ProcessAppRestarter implements AppRestarter {
  const ProcessAppRestarter();

  static const _channel = MethodChannel('app.pnote/restart');

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static bool get _desktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS);

  @override
  bool get canRestart => _android || _desktop;

  @override
  Future<bool> relaunches() async {
    if (_desktop) return true;
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('supported') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> restart() async {
    if (!canRestart) return;
    if (_desktop) {
      try {
        await _relaunchDesktop();
      } catch (e) {
        debugPrint('No se pudo volver a abrir la app ($e)');
      }
      exit(0);
    }
    if (await relaunches()) {
      try {
        await _channel.invokeMethod<void>('restart');
        return;
      } on PlatformException {
        // Si el sistema no deja relanzar, al menos se cierra.
      }
    }
    await SystemNavigator.pop();
    exit(0);
  }

  static Future<void> _relaunchDesktop() async {
    final exe = Platform.resolvedExecutable;
    if (Platform.isMacOS) {
      // …/Pirecord.app/Contents/MacOS/Pirecord → …/Pirecord.app
      final i = exe.lastIndexOf('.app/');
      final bundle = i < 0 ? exe : exe.substring(0, i + 4);
      await Process.start('/bin/sh', [
        '-c',
        'sleep 1; open -n "\$0"',
        bundle,
      ], mode: ProcessStartMode.detached);
    } else {
      await Process.start(exe, const [], mode: ProcessStartMode.detached);
    }
  }
}
