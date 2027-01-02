import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pnote/data/linux_data_dir_io.dart';
import 'package:pnote/updates/release_installer.dart';
import 'package:pnote/updates/release_manifest.dart';
import 'package:pnote/updates/release_service.dart';

class _FakeInstaller implements ReleaseInstaller {
  _FakeInstaller(this.dir);
  final Directory dir;
  List<int>? installed;
  @override
  bool get downloadsItself => false;
  @override
  String get fileName => 'app.bin';
  @override
  Future<Directory> downloadDir() async => Directory('${dir.path}/dl');
  @override
  Future<void> install(File? file) async =>
      installed = await file!.readAsBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final good = List.generate(5000, (i) => i % 251);
  late Directory tmp;
  late SimpleKeyPair key;
  late String pub;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('pnote_release');
    key = await Ed25519().newKeyPair();
    pub = base64Encode((await key.extractPublicKey()).bytes);
  });
  tearDown(() => tmp.delete(recursive: true));

  Future<String> manifest(
    int build, {
    SimpleKeyPair? by,
    String url = 'https://x.test/app.bin',
  }) async {
    final sum = (await Sha256().hash(good)).bytes
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    return ReleaseManifest({
      'linux': ReleaseAsset(
        version: '1.0.0',
        build: build,
        url: Uri.parse(url),
        size: good.length,
        sha256: sum,
      ),
    }).sign(by ?? key);
  }

  (ReleaseService, _FakeInstaller, List<Uri>) service(
    String feed, {
    List<int>? body,
    int? current = 10,
  }) {
    final asked = <Uri>[];
    final i = _FakeInstaller(tmp);
    final s = ReleaseService(
      installer: i,
      enabled: true,
      platform: 'linux',
      publicKey: pub,
      currentBuild: () async => current,
      client: MockClient((r) async {
        asked.add(r.url);
        return r.url == ReleaseService.feed
            ? http.Response(feed, 200)
            : http.Response.bytes(body ?? good, 200);
      }),
    );
    return (s, i, asked);
  }

  test('versión nueva: avisa sin descargar, y al aceptar la instala', () async {
    final (s, i, asked) = service(await manifest(11));
    await s.check();
    expect(s.status, ReleaseStatus.available);
    expect(s.showBanner, isTrue);
    expect(asked, [ReleaseService.feed], reason: 'nada sin permiso');
    await s.install();
    expect(i.installed, good);
    expect(s.progress, 1);
  });

  test('la misma versión, una anterior o sin saber cuál corre: nada', () async {
    for (final (published, mine) in [(10, 10), (9, 10), (11, null)]) {
      final (s, _, _) = service(await manifest(published), current: mine);
      await s.check();
      expect(s.status, ReleaseStatus.idle);
      expect(s.showBanner, isFalse);
    }
  });

  test('firmado con otra clave o retocado: se rechaza', () async {
    final other = await Ed25519().newKeyPair();
    final (s, _, _) = service(await manifest(11, by: other));
    await s.check();
    expect(s.status, ReleaseStatus.checkFailed);
    expect(s.showBanner, isFalse);

    final j = jsonDecode(await manifest(11)) as Map;
    j['payload'] = base64Encode(
      utf8.encode(
        utf8
            .decode(base64Decode(j['payload'] as String))
            .replaceAll('11', '99'),
      ),
    );
    final (s2, _, _) = service(jsonEncode(j));
    await s2.check();
    expect(s2.status, ReleaseStatus.checkFailed);
  });

  test('un fichero que no es el firmado no se instala ni se queda', () async {
    for (final bad in [
      [...good]..[7] = 0,
      good.sublist(1),
      [...good, 1],
    ]) {
      final (s, i, _) = service(await manifest(11), body: bad);
      await s.check();
      await s.install();
      expect(s.status, ReleaseStatus.installFailed);
      expect(s.showBanner, isTrue, reason: 'se puede reintentar');
      expect(i.installed, isNull);
      expect(Directory('${tmp.path}/dl').listSync(), isEmpty);
    }
  });

  test('sin https no se ofrece', () async {
    final (s, _, _) = service(await manifest(11, url: 'http://x.test/a'));
    await s.check();
    expect(s.showBanner, isFalse);
  });

  group('Linux', () {
    Future<File> pack(String name) async {
      final d = Directory('${tmp.path}/src/pirecord')
        ..createSync(recursive: true);
      File('${d.path}/$name').writeAsStringSync('nuevo');
      final out = File('${tmp.path}/p.tar.gz');
      final r = await Process.run('tar', [
        '-czf', out.path, '-C', '${tmp.path}/src', 'pirecord', //
      ]);
      expect(r.exitCode, 0);
      return out;
    }

    late File exe;
    setUp(() {
      exe = File('${tmp.path}/app/pirecord')
        ..createSync(recursive: true)
        ..writeAsStringSync('viejo');
    });

    test('sustituye la carpeta de la app', () async {
      final f = await pack('pirecord');
      await LinuxInstaller(executable: exe.path, relaunch: false).install(f);
      expect(exe.readAsStringSync(), 'nuevo');
    });

    test(
      'con datos dentro de la carpeta no actualiza: no se pierden',
      () async {
        final vault = File('${tmp.path}/app/pnote/vault.bin')
          ..createSync(recursive: true)
          ..writeAsStringSync('notas');
        final f = await pack('pirecord');
        await expectLater(
          LinuxInstaller(executable: exe.path, relaunch: false).install(f),
          throwsA(isA<FileSystemException>()),
        );
        expect(vault.readAsStringSync(), 'notas');
        expect(exe.readAsStringSync(), 'viejo');
      },
    );

    test('al arrancar, los datos salen de la carpeta de la app', () async {
      void put(String path, String text) => File('${tmp.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      String read(String path) => File('${tmp.path}/$path').readAsStringSync();
      for (final f in ['pirecord/pirecord', 'pirecord/lib/a.so']) {
        put(f, 'app');
      }
      put('pirecord/pnote/vault.bin', 'notas');
      put('pirecord/shared_preferences.json', '{}');
      await moveDataOut(tmp);
      expect(read('app.pnote.pnote/pnote/vault.bin'), 'notas');
      expect(read('app.pnote.pnote/shared_preferences.json'), '{}');
      expect(read('pirecord/lib/a.so'), 'app');
      expect(await strayData(Directory('${tmp.path}/pirecord')), isEmpty);

      // Lo que ya estaba en su sitio manda, y lo otro no se borra.
      put('pirecord/pnote/vault.bin', 'otras');
      await moveDataOut(tmp);
      expect(read('app.pnote.pnote/pnote/vault.bin'), 'notas');
      expect(read('app.pnote.pnote/anterior/pnote/vault.bin'), 'otras');
    });

    test('un paquete que no es la app deja la que había', () async {
      final f = await pack('otra');
      await expectLater(
        LinuxInstaller(executable: exe.path, relaunch: false).install(f),
        throwsA(isA<FileSystemException>()),
      );
      expect(exe.readAsStringSync(), 'viejo');
      expect(Directory('${tmp.path}/app.new').existsSync(), isFalse);
    });
  });
}
