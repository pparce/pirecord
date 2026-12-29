// Publica los instaladores en el repositorio público de descargas, de donde las apps
// miran si hay versión nueva. Se usa desde tool/publicar.sh.
//
//   dart run tool/descargas.dart clave                     crea la clave de firma (una vez)
//   dart run tool/descargas.dart preparar <build> <carpeta> firma y escribe latest.json y appcast.xml
//   dart run tool/descargas.dart publicar <build> <carpeta> lo mismo y crea la release
//
// En <carpeta>, los instaladores nuevos con su nombre de siempre. Los de las plataformas
// que falten se copian de la release anterior, con su versión: la última siempre los
// tiene todos y los enlaces del README valen.
//
// La clave privada está en ~/.config/pirecord/firma-descargas.key y no sale de ahí. Haz
// una copia: sin ella, las apps instaladas no aceptan más actualizaciones.
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:pnote/updates/release_manifest.dart';

const repo = 'pparce/pirecord-releases';
const files = {
  'android': 'pirecord.apk',
  'macos': 'pirecord-macos.dmg',
  'windows': 'pirecord-windows-setup.exe',
  'linux': 'pirecord-linux-x64.tar.gz',
};

File get keyFile {
  final env = Platform.environment;
  final home = env['HOME'] ?? env['USERPROFILE']; // Windows
  return File('$home/.config/pirecord/firma-descargas.key');
}

Never fail(String m) {
  stderr.writeln(m);
  exit(1);
}

Future<SimpleKeyPair> loadKey() async {
  if (!keyFile.existsSync()) {
    fail('Falta ${keyFile.path} (dart run tool/descargas.dart clave).');
  }
  return Ed25519().newKeyPairFromSeed(
    base64Decode(keyFile.readAsStringSync().trim()),
  );
}

Future<String> publicKeyOf(SimpleKeyPair k) async =>
    base64Encode((await k.extractPublicKey()).bytes);

Future<void> createKey() async {
  if (!keyFile.existsSync()) {
    final k = await Ed25519().newKeyPair();
    keyFile.parent.createSync(recursive: true);
    keyFile.createSync(exclusive: true);
    final r = Process.runSync('chmod', ['600', keyFile.path]);
    if (r.exitCode != 0) fail('No se pudo proteger ${keyFile.path}');
    keyFile.writeAsStringSync(base64Encode(await k.extractPrivateKeyBytes()));
  }
  stdout.writeln(await publicKeyOf(await loadKey()));
}

ProcessResult gh(List<String> args) => Process.runSync('gh', args);

Future<void> prepare(int build, Directory dir, {required bool publish}) async {
  final key = await loadKey();
  final pub = await publicKeyOf(key);
  for (final f in [
    'lib/updates/release_service.dart',
    'macos/Runner/Info.plist',
  ]) {
    if (!File(f).readAsStringSync().contains(pub)) {
      fail('La clave pública de $f no es la de ${keyFile.path}.');
    }
  }
  final version = RegExp(
    r'^version:\s*([^+\s]+)',
    multiLine: true,
  ).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1)!;
  final tag = 'v$version-b$build';
  Uri url(String name) =>
      Uri.parse('https://github.com/$repo/releases/download/$tag/$name');

  // Lo que ya había publicado.
  var before = const ReleaseManifest({});
  if (publish) {
    final list = gh(['release', 'list', '-R', repo, '--json', 'tagName']);
    if (list.exitCode != 0) fail('No se pudo leer $repo: ${list.stderr}');
    if ((jsonDecode(list.stdout as String) as List).isNotEmpty) {
      final r = gh([
        'release', 'download', '-R', repo, '-p', 'latest.json', '-O', '-', //
      ]);
      if (r.exitCode != 0) fail('Sin latest.json anterior: ${r.stderr}');
      before = await ReleaseManifest.verify(r.stdout as String, pub);
    }
  }

  final assets = <String, ReleaseAsset>{};
  var fresh = 0;
  for (final MapEntry(key: platform, value: name) in files.entries) {
    final f = File('${dir.path}/$name');
    final old = before.assets[platform];
    final isNew = f.existsSync();
    if (!isNew) {
      if (old == null) continue;
      stdout.writeln('$platform: se mantiene la ${old.build}');
      final r = gh([
        'release', 'download', '-R', repo, '-p', name, '-D', dir.path, //
      ]);
      if (r.exitCode != 0) fail('No se pudo copiar $name: ${r.stderr}');
    } else {
      fresh++;
      if (old != null && old.build >= build) {
        fail('$platform ya está en la ${old.build}: usa un número mayor.');
      }
    }
    final bytes = f.readAsBytesSync();
    final sum = (await Sha256().hash(bytes)).bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    if (!isNew && sum != old!.sha256) fail('$name no es el que se firmó.');
    assets[platform] = ReleaseAsset(
      version: isNew ? version : old!.version,
      build: isNew ? build : old!.build,
      url: url(name),
      size: bytes.length,
      sha256: sum,
    );
  }
  if (fresh == 0) fail('No hay instaladores nuevos en ${dir.path}.');

  final manifest = File('${dir.path}/latest.json')
    ..writeAsStringSync(await ReleaseManifest(assets).sign(key));
  final upload = [
    manifest.path,
    for (final p in assets.keys) '${dir.path}/${files[p]}',
  ];
  final mac = assets['macos'];
  if (mac != null) {
    // Sparkle: firma Ed25519 de los bytes del DMG, con la misma clave.
    final dmg = File('${dir.path}/${files['macos']}').readAsBytesSync();
    final sig = base64Encode((await Ed25519().sign(dmg, keyPair: key)).bytes);
    final cast = File('${dir.path}/appcast.xml')
      ..writeAsStringSync('''
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>Pirecord</title>
    <item>
      <title>Pirecord ${mac.version} (${mac.build})</title>
      <sparkle:version>${mac.build}</sparkle:version>
      <sparkle:shortVersionString>${mac.version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="${mac.url}" length="${mac.size}" type="application/octet-stream" sparkle:edSignature="$sig"/>
    </item>
  </channel>
</rss>
''');
    upload.add(cast.path);
  }
  if (!publish) {
    stdout.writeln('Preparado en ${dir.path}');
    return;
  }
  final r = gh([
    'release', 'create', tag, ...upload, '-R', repo, '--latest', //
    '--title', 'Pirecord $version (build $build)', '--notes', '',
  ]);
  if (r.exitCode != 0) fail('No se pudo publicar: ${r.stderr}');
  stdout.writeln((r.stdout as String).trim());
}

Future<void> main(List<String> args) async {
  switch (args) {
    case ['clave']:
      await createKey();
    case [('preparar' || 'publicar') && final what, final b, final dir]
        when int.tryParse(b) != null && Directory(dir).existsSync():
      await prepare(int.parse(b), Directory(dir), publish: what == 'publicar');
    default:
      fail('Uso: descargas.dart clave | preparar|publicar <build> <carpeta>');
  }
}
