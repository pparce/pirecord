import 'dart:io';

const _appId = 'app.pnote.pnote';

/// Lo que trae el paquete de Linux; lo demás que haya en su carpeta son datos.
const _bundle = {'pirecord', 'lib', 'data'};

/// Deja los datos en `~/.local/share/app.pnote.pnote`. Llamar antes de abrir nada.
///
/// `path_provider` usa `~/.local/share/<ejecutable>` si existe y la otra no, y esa es
/// justo la carpeta donde se instala la app: los datos quedaban dentro, y actualizar
/// (que cambia la carpeta entera) los borraba. Con la otra creada, usa siempre esa.
Future<void> prepareLinuxDataDir() async {
  if (!Platform.isLinux) return;
  final env = Platform.environment;
  final xdg = env['XDG_DATA_HOME'] ?? '';
  final home = env['HOME'] ?? '';
  if (xdg.isEmpty && home.isEmpty) return;
  await moveDataOut(Directory(xdg.isNotEmpty ? xdg : '$home/.local/share'));
}

/// Saca de `<dataHome>/pirecord` lo que no sea de la app. Si se corta a medias, la
/// próxima vez sigue. Lo que ya esté en el destino manda: lo otro va a `anterior`.
Future<void> moveDataOut(Directory dataHome) async {
  final to = Directory('${dataHome.path}/$_appId');
  await to.create(recursive: true);
  for (final e in await strayData(Directory('${dataHome.path}/pirecord'))) {
    final name = _name(e);
    var target = '${to.path}/$name';
    if (await _exists(target)) {
      final aside = await Directory('${to.path}/anterior')
          .create(recursive: true);
      target = '${aside.path}/$name';
      for (var i = 2; await _exists(target); i++) {
        target = '${aside.path}/$name.$i';
      }
    }
    await e.rename(target);
  }
}

/// Lo que hay en la carpeta de la app y no es del paquete.
Future<List<FileSystemEntity>> strayData(Directory app) async => [
  if (await app.exists())
    await for (final e in app.list(followLinks: false))
      if (!_bundle.contains(_name(e))) e,
];

String _name(FileSystemEntity e) => e.path.split('/').last;

Future<bool> _exists(String path) async =>
    await FileSystemEntity.type(path, followLinks: false) !=
    FileSystemEntityType.notFound;
