import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';

/// Compila rust/ con rustc como librería dinámica para la plataforma de destino.
void main(List<String> args) => build(args, (input, output) async {
  if (!input.config.buildCodeAssets) return; // web
  final code = input.config.code;
  final target = _target(code);
  final rust = Directory.fromUri(input.packageRoot.resolve('rust/'));
  final dir = rust.path.endsWith(Platform.pathSeparator)
      ? rust.path.substring(0, rust.path.length - 1)
      : rust.path;

  await _run(_tool('rustup'), ['target', 'add', target], dir);

  // Con rustc y no con cargo, que mete la ruta de la carpeta en el binario: tiene que
  // salir idéntico desde cualquiera, o Shorebird no deja publicar parches. No tiene
  // dependencias; las opciones son las de [profile.release] de Cargo.toml.
  final name = code.targetOS.dylibFileName('tinyasr');
  final file = input.outputDirectory.resolve(name);
  final flags = [
    '--crate-name=tinyasr', '--crate-type=cdylib', '--edition=2024', //
    '--target=$target', '--cap-lints=allow',
    '--cfg=feature="std"', '--cfg=feature="c-api"',
    '-Copt-level=3', '-Clto=thin', '-Ccodegen-units=1', '-Cpanic=abort',
    '-Cstrip=symbols', '--remap-path-prefix=$dir=tinyasr',
  ];
  final env = <String, String>{};
  switch (code.targetOS) {
    case OS.android:
      final clang = code.cCompiler?.compiler;
      if (clang == null) throw StateError('tinyasr: falta el NDK de Android');
      final triple = target.replaceFirst('armv7-', 'armv7a-');
      flags.addAll([
        '-Clinker=${clang.toFilePath()}',
        '-Clink-arg=--target=$triple${code.android.targetNdkApi}',
        '-Clink-arg=-Wl,-soname,$name',
        // Páginas de 16 KB (Android 15).
        '-Clink-arg=-Wl,-z,max-page-size=16384',
      ]);
    case OS.macOS || OS.iOS:
      final mac = code.targetOS == OS.macOS;
      env[mac ? 'MACOSX_DEPLOYMENT_TARGET' : 'IPHONEOS_DEPLOYMENT_TARGET'] =
          '${mac ? code.macOS.targetVersion : code.iOS.targetVersion}.0';
      flags.addAll([
        '-Clink-arg=-Wl,-install_name,@rpath/$name',
        '-Clink-arg=-Wl,-headerpad_max_install_names',
        // Sin tabla de depuración: lleva rutas temporales, que cambian el LC_UUID.
        '-Clink-arg=-Wl,-S',
      ]);
    default:
  }
  await _run(
    _tool('rustc'),
    [...flags, '-o', file.toFilePath(), 'src/lib.rs'],
    dir,
    env,
  );

  output.assets.code.add(
    CodeAsset(
      package: input.packageName,
      name: 'tinyasr.dart',
      linkMode: DynamicLoadingBundled(),
      file: file,
    ),
  );
  output.dependencies.addAll([
    for (final f in rust.listSync(recursive: true))
      if (f is File) f.uri,
  ]);
});

String _target(CodeConfig c) => switch ((c.targetOS, c.targetArchitecture)) {
  (OS.android, Architecture.arm64) => 'aarch64-linux-android',
  (OS.android, Architecture.arm) => 'armv7-linux-androideabi',
  (OS.android, Architecture.x64) => 'x86_64-linux-android',
  (OS.macOS, Architecture.arm64) => 'aarch64-apple-darwin',
  (OS.macOS, Architecture.x64) => 'x86_64-apple-darwin',
  (OS.iOS, Architecture.arm64) =>
    c.iOS.targetSdk == IOSSdk.iPhoneSimulator
        ? 'aarch64-apple-ios-sim'
        : 'aarch64-apple-ios',
  (OS.iOS, Architecture.x64) => 'x86_64-apple-ios',
  (OS.linux, Architecture.x64) => 'x86_64-unknown-linux-gnu',
  (OS.linux, Architecture.arm64) => 'aarch64-unknown-linux-gnu',
  (OS.windows, Architecture.x64) => 'x86_64-pc-windows-msvc',
  (OS.windows, Architecture.arm64) => 'aarch64-pc-windows-msvc',
  final t => throw UnsupportedError('tinyasr: plataforma no prevista: $t'),
};

/// rustup instala en ~/.cargo/bin, que puede no estar en el PATH.
String _tool(String name) {
  final home =
      Platform.environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  final f = File('$home/.cargo/bin/$name${Platform.isWindows ? '.exe' : ''}');
  return f.existsSync() ? f.path : name;
}

Future<void> _run(
  String exe,
  List<String> args,
  String dir, [
  Map<String, String>? env,
]) async {
  final ProcessResult r;
  try {
    r = await Process.run(exe, args, workingDirectory: dir, environment: env);
  } on ProcessException {
    throw StateError(
      'tinyasr: falta Rust. Instálalo con rustup (https://rustup.rs) y repite.',
    );
  }
  if (r.exitCode != 0) {
    throw StateError('tinyasr: $exe ${args.join(' ')}\n${r.stdout}${r.stderr}');
  }
}
