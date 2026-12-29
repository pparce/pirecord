import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/mcp/mcp_protocol.dart';
import 'package:pnote/mcp/mcp_server.dart';
import 'package:pnote/mcp/mcp_tools.dart';

void main() {
  late Store store;
  late McpServer server;
  late HttpClient http;
  const token = 'secreto';
  var nextId = 1;

  setUp(() async {
    store = Store.memory('mac')..ensureDefaults();
    server = (await McpServer.start(
      McpProtocol(McpTools(store)),
      token: token,
      port: 0, // libre
    ))!;
    http = HttpClient();
  });
  tearDown(() async {
    http.close(force: true);
    await server.stop();
  });

  Future<(int, Object?)> post(
    Object? body, {
    String auth = 'Bearer $token',
    String? origin,
  }) async {
    final req = await http.postUrl(
      Uri.parse('http://127.0.0.1:${server.port}/mcp'),
    );
    req.headers.set('authorization', auth);
    req.headers.contentType = ContentType.json;
    if (origin != null) req.headers.set('origin', origin);
    req.write(jsonEncode(body));
    final res = await req.close();
    final text = await utf8.decodeStream(res);
    return (res.statusCode, text.isEmpty ? null : jsonDecode(text));
  }

  Future<Map<String, Object?>> rpc(String method, [Map? params]) async {
    final (code, body) = await post({
      'jsonrpc': '2.0',
      'id': nextId++,
      'method': method,
      'params': ?params,
    });
    expect(code, 200);
    return (body! as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>> tool(String name, Map args) async {
    final r = await rpc('tools/call', {'name': name, 'arguments': args});
    final result = (r['result']! as Map).cast<String, Object?>();
    expect(result['isError'], isNot(true), reason: '$result');
    final text = ((result['content']! as List).first as Map)['text'] as String;
    return (jsonDecode(text) as Map).cast<String, Object?>();
  }

  test('sin token o desde una web, no', () async {
    expect((await post({}, auth: 'Bearer otro')).$1, 401);
    expect((await post({}, origin: 'https://malicioso.example')).$1, 403);
  });

  test('inicializar y listar herramientas', () async {
    final init = await rpc('initialize', {
      'protocolVersion': '2025-06-18',
      'capabilities': {},
      'clientInfo': {'name': 'test', 'version': '1'},
    });
    final result = init['result']! as Map;
    expect(result['protocolVersion'], '2025-06-18');
    expect((result['serverInfo'] as Map)['name'], 'pnote');
    // La notificación no lleva respuesta.
    final (code, body) = await post({
      'jsonrpc': '2.0',
      'method': 'notifications/initialized',
    });
    expect(code, 202);
    expect(body, isNull);

    final tools =
        ((await rpc('tools/list'))['result']! as Map)['tools'] as List;
    expect(
      tools.map((t) => (t as Map)['name']),
      containsAll(['pnote_create', 'pnote_export', 'pnote_import']),
    );
  });

  test('montar un proyecto, copiarlo y exportarlo', () async {
    await tool('pnote_create_space', {'name': 'Casa nuova'});
    final created = await tool('pnote_create', {
      'space': 'Casa nuova',
      'notes': [
        {
          'kind': 'nota',
          'title': 'Piano',
          'category': 'Progetto',
          'blocks': [
            {'kind': 'text', 'text': 'Trasloco a marzo'},
          ],
        },
        {
          'kind': 'lista',
          'title': 'Da comprare',
          'blocks': [
            {
              'kind': 'checklist',
              'items': ['Divano', 'Lampade'],
            },
          ],
        },
        {
          'kind': 'task',
          'title': 'Firmare il contratto',
          'due': '2026-12-20',
          'priority': 2,
        },
        {
          'kind': 'evento',
          'title': 'Visita al notaio',
          'start': '2026-12-18T10:00',
          'end': '2026-12-18T11:00',
          'allDay': false,
        },
      ],
    });
    expect((created['created'] as List).length, 4);

    final space = store.spaces.firstWhere((s) => s['name'] == 'Casa nuova');
    final notes = store.objects.where((o) => o.space == space.id).toList();
    expect(notes.length, 4);
    final piano = notes.firstWhere((o) => o.title == 'Piano');
    expect(store.categoryName(piano.category!), 'Progetto');

    // Leer, cambiar y añadir a la lista.
    final read = await tool('pnote_read', {
      'ids': [piano.id],
    });
    expect(((read['notes'] as List).single as Map)['blocks'], [
      {'kind': 'text', 'text': 'Trasloco a marzo'},
    ]);
    await tool('pnote_update', {
      'id': piano.id,
      'fields': {'title': 'Piano trasloco', 'pinned': true},
      'append_blocks': [
        {'kind': 'text', 'text': 'Budget: 3000 €'},
      ],
    });
    expect(store.obj(piano.id)!.title, 'Piano trasloco');
    expect(store.blocksOf(piano.id).length, 2);
    await tool('pnote_add_to_list', {
      'list': 'Da comprare',
      'items': ['Tende'],
    });
    final lista = store.findList('da comprare')!;
    expect(store.checklistOf(lista).items.length, 3);

    // Copiar el espacio entero como plantilla.
    final copy = await tool('pnote_duplicate', {
      'from_space': 'Casa nuova',
      'to_space': 'Casa al mare',
    });
    expect((copy['copied'] as Map).length, 4);
    final mare = store.spaces.firstWhere((s) => s['name'] == 'Casa al mare');
    expect(store.objects.where((o) => o.space == mare.id).length, 4);

    // Exportar un espacio y volverlo a importar como copia.
    final exported = await tool('pnote_export', {'space': 'Casa al mare'});
    expect(exported['format'], 'pnote');
    final imported = await tool('pnote_import', {
      'data': exported,
      'space': 'Archivio',
    });
    expect(imported['notes'], 4);

    final overview = await tool('pnote_overview', {'query': 'notaio'});
    expect(overview['total'], 3);

    // Un error de la herramienta llega como resultado, no como fallo del protocolo.
    final bad = await rpc('tools/call', {
      'name': 'pnote_update',
      'arguments': {'id': 'no-existe'},
    });
    expect((bad['result']! as Map)['isError'], isTrue);
    expect(Kind.all, contains(Kind.evento));
  });
}
