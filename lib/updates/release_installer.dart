import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../data/linux_data_dir_io.dart' show strayData;

/// Instala una versión completa encima de la que corre. Cada sistema a su manera.
abstract interface class ReleaseInstaller {
  /// La descarga la hace el propio sistema de actualización (Sparkle, en macOS): se
  /// llama a [install] sin fichero.
  bool get downloadsItself;

  /// Nombre del fichero descargado.
  String get fileName;

  /// Carpeta donde se descarga.
  Future<Directory> downloadDir();

  /// Instala [file]. En escritorio cierra la app y la vuelve a abrir (no vuelve); en
  /// Android el sistema pide confirmación. Lanza si no se puede.
  Future<void> install(File? file);

  static ReleaseInstaller? forPlatform() {
    if (Platform.isWindows) return WindowsInstaller();
    if (Platform.isLinux) return LinuxInstaller();
    if (Platform.isMacOS) return const MacInstaller();
    if (Platform.isAndroid) return const AndroidInstaller();
    return null;
  }
}

Future<Directory> _tempDir() async =>
    Directory('${(await getTemporaryDirectory()).path}/updates');

/// Inno Setup en silencio: instala encima (AppId fijo, sin administrador) y, al acabar,
/// abre la versión nueva (ver `[Run]` en `pirecord.iss`).
class WindowsInstaller implements ReleaseInstaller {
  @override
  bool get downloadsItself => false;
  @override
  String get fileName => 'pirecord-windows-setup.exe';
  @override
  Future<Directory> downloadDir() => _tempDir();

  @override
  Future<void> install(File? file) async {
    await Process.start(file!.path, const [
      '/SILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/CLOSEAPPLICATIONS',
    ], mode: ProcessStartMode.detached);
    exit(0);
  }
}

/// Sustituye la carpeta de la app por la del paquete. Se descomprime al lado y se cambia
/// con dos renombrados: si algo falla, sigue la de antes.
class LinuxInstaller implements ReleaseInstaller {
  LinuxInstaller({String? executable, this.relaunch = true})
    : executable = executable ?? Platform.resolvedExecutable;

  final String executable;
  final bool relaunch;

  @override
  bool get downloadsItself => false;
  @override
  String get fileName => 'pirecord-linux-x64.tar.gz';
  @override
  Future<Directory> downloadDir() => _tempDir();

  @override
  Future<void> install(File? file) async {
    final exe = File(executable);
    final dir = exe.parent;
    final name = exe.uri.pathSegments.last;
    final next = Directory('${dir.path}.new');
    final old = Directory('${dir.path}.old');
    // La carpeta se sustituye entera: con datos dentro (main los saca al arrancar),
    // mejor no actualizar que perderlos.
    final stray = await strayData(dir);
    if (stray.isNotEmpty) {
      throw FileSystemException('Hay datos en la carpeta de la app', dir.path);
    }
    if (await next.exists()) await next.delete(recursive: true);
    if (await old.exists()) await old.delete(recursive: true);
    await next.create();
    final r = await Process.run('tar', [
      '-xzf',
      file!.path,
      '-C',
      next.path,
      '--strip-components=1',
    ]);
    if (r.exitCode != 0 || !await File('${next.path}/$name').exists()) {
      await next.delete(recursive: true);
      throw FileSystemException('Paquete no válido: ${r.stderr}', file.path);
    }
    final path = dir.path;
    await dir.rename(old.path);
    try {
      await next.rename(path);
    } catch (_) {
      await old.rename(path);
      rethrow;
    }
    if (!relaunch) return;
    await Process.start('/bin/sh', [
      '-c',
      'sleep 1; "\$0" & rm -rf "\$1"',
      executable,
      old.path,
    ], mode: ProcessStartMode.detached);
    exit(0);
  }
}

/// Sparkle (nativo, `Updater.swift`): la app va en sandbox y no puede sustituirse a sí
/// misma. Él descarga, comprueba la firma, instala y vuelve a abrir.
class MacInstaller implements ReleaseInstaller {
  const MacInstaller();
  static const _channel = MethodChannel('app.pnote/updater');

  @override
  bool get downloadsItself => true;
  @override
  String get fileName => 'pirecord-macos.dmg';
  @override
  Future<Directory> downloadDir() => _tempDir();
  @override
  Future<void> install(File? file) => _channel.invokeMethod<void>('update');
}

/// El instalador de Android: pide confirmar (y, la primera vez, permitir instalar desde
/// esta app). Solo acepta un APK firmado con la misma clave.
class AndroidInstaller implements ReleaseInstaller {
  const AndroidInstaller();
  static const _channel = MethodChannel('app.pnote/updater');

  @override
  bool get downloadsItself => false;
  @override
  String get fileName => 'pirecord.apk';

  /// La que comparte `UpdateFileProvider` (`res/xml/update_paths.xml`).
  @override
  Future<Directory> downloadDir() => _tempDir();
  @override
  Future<void> install(File? file) =>
      _channel.invokeMethod<void>('install', {'path': file!.path});
}
