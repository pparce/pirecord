import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/notion.dart';
import 'package:pnote/data/store.dart';

const _a = '0123456789abcdef0123456789abcdef';
const _b = 'fedcba9876543210fedcba9876543210';

Uint8List _zip(Map<String, List<int>> files) {
  final a = Archive();
  files.forEach((n, d) => a.addFile(ArchiveFile.bytes(n, d)));
  return Uint8List.fromList(ZipEncoder().encode(a));
}

Uint8List _texts(Map<String, String> files) =>
    _zip({for (final e in files.entries) e.key: utf8.encode(e.value)});

void main() {
  test('una página: texto, casillas, tabla, código e imagen', () {
    final png = img.encodePng(img.Image(width: 2, height: 2));
    final data = parseNotion(
      _zip({
        'Viaje a España $_a.md': utf8.encode('''
# Viaje a **España**

## Plan
Ir en *tren*, ver [la web](https://renfe.com) y [otra](Otra%20$_b.md).
2 * 3 * 4 y snake_case_name

- uno
    - dos

- [x] billetes
- [ ] hotel

| Día | Lugar |
| --- | --- |
| 1 | a \\| b |
| 2 |

```bash
  echo "**hola**"
```

![foto](Viaje%20a%20Espa%C3%B1a/foto%201.png)
![nube](https://x.com/a.png)
'''),
        'Viaje a España/foto 1.png': png,
      }),
    );
    final p = data.pages.single;
    expect(p.title, 'Viaje a España');
    expect(
      [for (final b in p.blocks) b['kind']],
      ['text', 'checklist', 'table', 'copy', 'image', 'text'],
    );
    expect(
      p.blocks[0]['text'],
      'Plan\nIr en tren, ver la web (https://renfe.com) y otra.\n'
      '2 * 3 * 4 y snake_case_name\n\n• uno\n    • dos',
    );
    expect(p.blocks[1]['items'], [
      {'t': 'billetes', 'd': true},
      {'t': 'hotel', 'd': false},
    ]);
    expect(p.blocks[2]['rows'], [
      ['Día', 'Lugar'],
      ['1', 'a | b'],
      ['2', ''],
    ]);
    expect(p.blocks[3]['text'], '  echo "**hola**"');
    expect(p.blocks[3]['label'], 'bash');
    expect(base64Decode(p.blocks[4]['image'] as String), png);
    expect(p.blocks[5]['text'], 'https://x.com/a.png');
    expect(data.missing, 1);
  });

  test('ZIP dentro de ZIP, subpáginas y base de datos', () {
    final inner = _texts({
      'Casa $_a.md': '# Casa\n\nhola',
      'Casa/Cocina $_b.md': '# Cocina\n\npintar',
      'Casa/Gastos $_b.csv': 'Nombre\nvista',
      'Casa/Gastos ${_b}_all.csv':
          '\uFEFFNombre,Nota\r\nLuz,"a, ""b""\nc"\r\nGas,\r\n',
      'Casa/Gastos $_b/Luz $_a.md': '# Luz\n\nNota: a\n',
      'Casa/Gastos $_b/Gas $_a.md': '# Gas\n\nNota: x\n\nLlamar al técnico',
    });
    final data = parseNotion(_zip({'Export-Part-1.zip': inner}));
    final byTitle = {for (final p in data.pages) p.title: p};
    // «Luz» no tiene contenido propio: ya está en la tabla.
    expect(byTitle.keys, unorderedEquals(['Casa', 'Cocina', 'Gastos', 'Gas']));
    expect(byTitle['Gastos']!.blocks.single['rows'], [
      ['Nombre', 'Nota'],
      ['Luz', 'a, "b"\nc'],
      ['Gas', ''],
    ]);

    final s = Store.memory('a');
    importNotion(s, data);
    final folder = s.folders.single;
    expect(folder.title, 'Notion');
    final notes = {for (final o in s.folderItems(folder.id)) o.title: o};
    expect(notes, hasLength(4));
    expect(s.folderItems(folder.id).first.title, 'Casa');
    expect(notes['Casa']!.link, isNull);
    expect(notes['Cocina']!.link, notes['Casa']!.id);
    expect(notes['Gas']!.link, notes['Gastos']!.id);
    expect(notes['Gastos']!.kind, Kind.tabella);
  });

  test('un .md suelto va sin carpeta', () {
    final s = Store.memory('a');
    final ids = importNotion(
      s,
      parseNotion(utf8.encode('# Uno\ntexto'), name: 'Uno $_a.md'),
    );
    expect(s.folders, isEmpty);
    expect(s.obj(ids.single)!.title, 'Uno');
  });

  test('una base de datos larga se corta y lo dice', () {
    final csv = ['N', for (var i = 0; i < 250; i++) '$i'].join('\n');
    final data = parseNotion(_texts({'Largo $_a.csv': csv}));
    expect(data.cutRows, 50);
    expect((data.pages.single.blocks.first['rows'] as List), hasLength(201));
    expect(data.pages.single.blocks.last['text'], contains('di 250'));
  });

  test('lo que no es de Notion se explica', () {
    Matcher fails(String m) => throwsA(
      isA<NotionFormatException>().having(
        (e) => e.message,
        'message',
        contains(m),
      ),
    );
    expect(() => parseNotion(utf8.encode('hola')), fails('Notion'));
    expect(() => parseNotion(_texts({'a.html': '<p>'})), fails('Markdown'));
    expect(() => parseNotion(_texts({'a.txt': 'x'})), fails('pagine'));
  });
}
