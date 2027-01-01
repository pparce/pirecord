// Importar de Notion: el ZIP de «Esporta › Markdown e CSV» (o un .md suelto).
//
// Cada página es una nota: el texto sin marcas, las casillas como checklist, las
// tablas como tabla, las imágenes incluidas en el ZIP y el código como campo para
// copiar. Una base de datos (CSV) es una nota con su tabla; sus páginas entran si
// tienen contenido. Una subpágina queda enlazada («Collegato») a la de arriba.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:image/image.dart' as img;

import 'notes.dart';
import 'store.dart';

class NotionFormatException implements Exception {
  const NotionFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Una página leída, aún sin guardar.
class NotionPage {
  NotionPage(this.title, this.kind, this.blocks, {this.parent});
  final String title;
  final String kind;

  /// Datos de cada bloque, con su `kind`.
  final List<Map<String, Object?>> blocks;

  /// La página de arriba (índice en la lista), si la hay.
  final int? parent;
}

class NotionExport {
  const NotionExport(this.pages, {this.missing = 0, this.cutRows = 0});
  final List<NotionPage> pages;

  /// Imágenes y archivos que no se han podido traer.
  final int missing;

  /// Filas de bases de datos que no caben en su tabla (ver [notionMaxRows]).
  final int cutRows;
}

/// Filas de una base de datos que entran en la tabla de la nota.
const notionMaxRows = 200;
const _maxBytes = 800 * 1024 * 1024;

final _id = RegExp(r'[ _-]?[0-9a-f]{32}(?=$|_all$)');
String _clean(String name) => name.replaceFirst(_id, '').trim();
String _base(String path) => path.split('/').last;
String _dir(String path) =>
    path.contains('/') ? path.substring(0, path.lastIndexOf('/')) : '';
String _noExt(String path) {
  final i = path.lastIndexOf('.');
  return i > path.lastIndexOf('/') ? path.substring(0, i) : path;
}

/// La ruta sin extensión ni ids: Notion los pone en los archivos y, según la
/// versión, no en las carpetas.
String _key(String path) => path.split('/').map(_clean).join('/');

/// Lee la exportación. Trabaja solo con [bytes]: se puede llamar en un isolate.
NotionExport parseNotion(Uint8List bytes, {String name = ''}) {
  final files = <String, Uint8List>{};
  if (name.toLowerCase().endsWith('.md')) {
    files[name] = bytes;
  } else {
    var total = 0;
    void unzip(Uint8List zip, int depth) {
      final Archive a;
      try {
        a = ZipDecoder().decodeBytes(zip);
      } catch (_) {
        throw const NotionFormatException('Non è un file ZIP di Notion.');
      }
      for (final f in a.files) {
        if (!f.isFile || f.name.startsWith('__MACOSX/')) continue;
        total += f.size;
        if (total > _maxBytes) {
          throw const NotionFormatException('Il file è troppo grande.');
        }
        final data = f.readBytes();
        if (data == null) continue;
        // Las exportaciones grandes van en varios ZIP dentro del ZIP.
        if (f.name.toLowerCase().endsWith('.zip') && depth < 2) {
          unzip(data, depth + 1);
        } else {
          files[f.name] = data;
        }
      }
    }

    unzip(bytes, 0);
  }

  bool ext(String p, String e) => p.toLowerCase().endsWith(e);
  final csvs = files.keys.where((p) => ext(p, '.csv')).toSet();
  final sources = [
    for (final p in files.keys)
      if (ext(p, '.md'))
        p
      else if (csvs.contains(p))
        // «X.csv» es la vista y «X_all.csv» todo: basta con la entera.
        if (_noExt(p).endsWith('_all') ||
            !csvs.contains('${_noExt(p)}_all.csv'))
          p,
  ]..sort();
  if (sources.isEmpty) {
    throw NotionFormatException(
      files.keys.any((p) => ext(p, '.html'))
          ? 'Questa esportazione è in HTML: in Notion scegli «Markdown e CSV».'
          : 'Non ci sono pagine di Notion in questo file.',
    );
  }

  String keyOf(String p) {
    final n = _noExt(p);
    return _key(
      ext(p, '.csv') && n.endsWith('_all') ? n.substring(0, n.length - 4) : n,
    );
  }

  final reader = _Reader(files);
  // Primero lo de arriba, para que cada subpágina encuentre la suya.
  sources.sort((a, b) {
    final d = '/'.allMatches(a).length.compareTo('/'.allMatches(b).length);
    return d != 0 ? d : a.compareTo(b);
  });
  final pages = <NotionPage>[];
  final byKey = <String, int>{};
  final cutTables = <int>{};
  var cut = 0;
  for (final p in sources) {
    final text = utf8
        .decode(files[p]!, allowMalformed: true)
        .replaceFirst('\uFEFF', '')
        .replaceAll('\r\n', '\n');
    final parent = byKey[_key(_dir(p))];
    final fallback = _base(keyOf(p));
    if (ext(p, '.csv')) {
      final rows = parseCsv(text);
      if (rows.isEmpty) continue;
      final over = rows.length - 1 - notionMaxRows;
      if (over > 0) {
        cut += over;
        cutTables.add(pages.length);
      }
      byKey[keyOf(p)] = pages.length;
      pages.add(
        NotionPage(fallback, Kind.tabella, [
          {
            'kind': BlockKind.table,
            'rows': over > 0 ? rows.sublist(0, notionMaxRows + 1) : rows,
          },
          if (over > 0)
            {
              'kind': BlockKind.text,
              'text':
                  'Prime $notionMaxRows righe di ${rows.length - 1}: le altre '
                  'sono nel file di Notion.',
            },
        ], parent: parent),
      );
      continue;
    }
    final lines = text.split('\n');
    var title = fallback;
    final h = lines.indexWhere((l) => l.trim().isNotEmpty);
    if (h >= 0 && lines[h].startsWith('# ')) {
      title = _inline(lines[h].substring(2)).trim();
      lines.removeRange(0, h + 1);
    }
    // Una fila de una base de datos sin contenido propio ya está en la tabla.
    if (parent != null &&
        pages[parent].kind == Kind.tabella &&
        !cutTables.contains(parent) &&
        lines.every(
          (l) => l.trim().isEmpty || RegExp(r'^[^:#|>\-]{1,60}: ').hasMatch(l),
        )) {
      continue;
    }
    byKey[keyOf(p)] = pages.length;
    pages.add(
      NotionPage(
        title,
        Kind.nota,
        reader.blocks(lines, _dir(p)),
        parent: parent,
      ),
    );
  }
  return NotionExport(pages, missing: reader.missing, cutRows: cut);
}

/// Guarda lo leído. Con más de una página, todas en una carpeta [folder].
/// Devuelve los ids creados (notas y carpeta).
List<String> importNotion(
  Store store,
  NotionExport data, {
  String? space,
  String folder = 'Notion',
}) {
  final dir = data.pages.length > 1
      ? store.createObj(Kind.cartella, title: folder, space: space).id
      : null;
  final ids = List<String>.filled(data.pages.length, '');
  // Las nuevas van arriba del todo: del final al principio quedan en su orden.
  for (var i = data.pages.length - 1; i >= 0; i--) {
    final p = data.pages[i];
    final o = store.createObj(
      p.kind,
      title: p.title,
      space: space,
      extra: {'folder': ?dir},
    );
    ids[i] = o.id;
    for (final b in p.blocks) {
      store.addBlock(o.id, b['kind'] as String, data: {...b}..remove('kind'));
    }
  }
  for (var i = 0; i < ids.length; i++) {
    final parent = data.pages[i].parent;
    if (parent != null) store.updateObj(ids[i], {'link': ids[parent]});
  }
  return [?dir, ...ids];
}

class _Reader {
  _Reader(this.files);
  final Map<String, Uint8List> files;
  int missing = 0;

  List<Map<String, Object?>> blocks(List<String> lines, String dir) {
    final out = <Map<String, Object?>>[];
    final para = <String>[];
    void flush() {
      final t = para.join('\n').trim();
      para.clear();
      if (t.isNotEmpty) {
        out.add({
          'kind': BlockKind.text,
          'text': t.replaceAll(RegExp(r'\n{3,}'), '\n\n'),
        });
      }
    }

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i], t = line.trim();
      final fence = RegExp(r'^(`{3,}|~{3,})\s*(.*)$').firstMatch(t);
      if (fence != null) {
        flush();
        final code = <String>[];
        final indent = line.length - line.trimLeft().length;
        for (i++; i < lines.length; i++) {
          if (lines[i].trim() == fence[1]) break;
          final l = lines[i];
          // Dentro de una lista, el código va sangrado con ella.
          final lead = l.length - l.trimLeft().length;
          code.add(l.substring(lead < indent ? lead : indent));
        }
        out.add({
          'kind': BlockKind.copy,
          'label': fence[2]!.trim(),
          'text': code.join('\n'),
        });
        continue;
      }
      final check = _check.firstMatch(line);
      if (check != null) {
        flush();
        final items = <Map<String, Object?>>[];
        for (; i < lines.length; i++) {
          final m = _check.firstMatch(lines[i]);
          if (m == null) {
            // Notion deja líneas vacías entre elementos.
            if (lines[i].trim().isEmpty &&
                i + 1 < lines.length &&
                _check.hasMatch(lines[i + 1])) {
              continue;
            }
            break;
          }
          items.add(CheckItem(_inline(m[2]!), done: m[1] != ' ').toJson());
        }
        i--;
        out.add({'kind': BlockKind.checklist, 'items': items});
        continue;
      }
      if (t.startsWith('|') &&
          i + 1 < lines.length &&
          RegExp(r'^\|[\s:|-]+$').hasMatch(lines[i + 1].trim())) {
        flush();
        final rows = [_cells(t)];
        for (i += 2; i < lines.length; i++) {
          if (!lines[i].trim().startsWith('|')) break;
          rows.add(_cells(lines[i].trim()));
        }
        i--;
        out.add({'kind': BlockKind.table, 'rows': _square(rows)});
        continue;
      }
      final image = RegExp(r'^!\[(.*?)\]\((.+)\)$').firstMatch(t);
      if (image != null) {
        final data = _image(image[2]!, dir);
        if (data != null) {
          flush();
          out.add({'kind': BlockKind.image, 'image': data});
        } else {
          missing++;
          para.add(
            image[2]!.startsWith('http')
                ? image[2]!
                : '[${image[1]!.isEmpty ? 'immagine' : image[1]!}]',
          );
        }
        continue;
      }
      if (t == '---' || RegExp(r'^</?(aside|details|summary)>$').hasMatch(t)) {
        para.add('');
        continue;
      }
      para.add(
        _inline(
          line
              .replaceFirst(RegExp(r'^#{1,6} '), '')
              .replaceFirst(RegExp(r'^> ?'), '')
              .replaceFirstMapped(RegExp(r'^(\s*)[-*+] '), (m) => '${m[1]}• '),
        ).trimRight(),
      );
    }
    flush();
    return out;
  }

  static final _check = RegExp(r'^\s*[-*+] \[([ xX])\] ?(.*)$');

  static List<String> _cells(String row) {
    final inner = row.substring(
      1,
      row.length > 1 && row.endsWith('|') ? row.length - 1 : row.length,
    );
    return [
      for (final c in inner.split(RegExp(r'(?<!\\)\|')))
        _inline(c.replaceAll(r'\|', '|').replaceAll('<br>', '\n')).trim(),
    ];
  }

  /// Una imagen del ZIP en base64, reducida como las que se añaden a mano.
  String? _image(String link, String dir) {
    if (link.contains('://')) return null;
    var path = link;
    try {
      path = Uri.decodeFull(link);
    } catch (_) {
      // Un «%» suelto en el nombre: se busca tal cual.
    }
    final parts = <String>[if (dir.isNotEmpty) ...dir.split('/')];
    for (final s in path.split('/')) {
      if (s == '..') {
        if (parts.isNotEmpty) parts.removeLast();
      } else if (s != '.') {
        parts.add(s);
      }
    }
    final data = files[parts.join('/')] ?? files[path];
    if (data == null) return null;
    try {
      final d = img.decodeImage(data);
      if (d == null) return null;
      const side = 1600;
      final big = d.width > side || d.height > side;
      if (!big && data.length < 600 * 1024) return base64Encode(data);
      final small = !big
          ? d
          : d.width >= d.height
          ? img.copyResize(d, width: side)
          : img.copyResize(d, height: side);
      return base64Encode(img.encodeJpg(small, quality: 80));
    } catch (_) {
      return null;
    }
  }
}

/// El texto sin las marcas de Markdown; de un enlace quedan el texto y la
/// dirección (de uno a otra página, solo el texto).
String _inline(String s) {
  var t = s.replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\(([^)\s]+)\)'), (m) {
    final text = m[1]!, url = m[2]!;
    if (!url.contains('://') && !url.startsWith('mailto:')) return text;
    return text.isEmpty || text == url ? url : '$text ($url)';
  });
  t = t
      .replaceAllMapped(RegExp(r'\*\*(.+?)\*\*'), (m) => m[1]!)
      .replaceAllMapped(
        RegExp(r'(?<![\w*\\])\*(?=\S)([^*]+?)(?<=\S)\*(?![\w*])'),
        (m) => m[1]!,
      )
      .replaceAllMapped(RegExp('~~(.+?)~~'), (m) => m[1]!)
      .replaceAllMapped(RegExp('`([^`]+)`'), (m) => m[1]!);
  return t.replaceAllMapped(
    RegExp(r'\\([\\`*_{}\[\]()#+\-.!~>|$])'),
    (m) => m[1]!,
  );
}

/// Todas las filas con las mismas columnas.
List<List<String>> _square(List<List<String>> rows) {
  final n = rows.fold(0, (m, r) => r.length > m ? r.length : m);
  return [
    for (final r in rows) [...r, for (var i = r.length; i < n; i++) ''],
  ];
}

/// CSV con comillas, comas y saltos de línea dentro de una celda.
List<List<String>> parseCsv(String s) {
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.length > 1 || row.first.isNotEmpty) rows.add(row);
    row = [];
  }

  for (var i = 0; i < s.length; i++) {
    final c = s[i];
    if (quoted) {
      if (c != '"') {
        cell.write(c);
      } else if (i + 1 < s.length && s[i + 1] == '"') {
        cell.write('"');
        i++;
      } else {
        quoted = false;
      }
    } else if (c == '"') {
      quoted = true;
    } else if (c == ',') {
      endCell();
    } else if (c == '\n') {
      endRow();
    } else if (c != '\r') {
      cell.write(c);
    }
  }
  if (cell.isNotEmpty || row.isNotEmpty) endRow();
  return _square(rows);
}
