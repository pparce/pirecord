import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pnote/ai/gemini_model.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/voice/intent.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Una respuesta de Gemini con [json] como texto.
http.Response reply(Map<String, Object?> json) => http.Response(
  jsonEncode({
    'candidates': [
      {
        'content': {
          'parts': [
            {'text': jsonEncode(json)},
          ],
        },
      },
    ],
    'usageMetadata': {'promptTokenCount': 900, 'candidatesTokenCount': 40},
  }),
  200,
  headers: {'content-type': 'application/json'},
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Store sample() {
    final s = Store.memory('t')..ensureDefaults();
    final spesa = s.createObj(Kind.lista, title: 'Spesa casa');
    s.addCheckItems(s.checklistOf(spesa), ['Latte segreto']);
    final nota = s.createObj(Kind.nota, title: 'Diario');
    s.addBlock(nota.id, BlockKind.text, data: {'text': 'contenuto privato'});
    final locked = s.createObj(Kind.lista, title: 'Regali nascosti');
    s.put(locked.id, {'locked': true});
    final cat = s.createCategory('Salute');
    s.setCategoryLocked(cat, true);
    final medicine = s.createObj(Kind.lista, title: 'Farmaci');
    s.put(medicine.id, {'cat': cat});
    return s;
  }

  test('a Gemini solo llegan la frase y los títulos de las listas', () async {
    final store = sample()..setGemini(key: 'AIzaTEST1234');
    late http.Request sent;
    final g = GeminiModel(
      () => store,
      client: MockClient((req) async {
        sent = req;
        return reply({
          'action': 'add_to_list',
          'list': 'Spesa casa',
          'items': ['pane'],
          'text': '',
          'day': '',
          'time': '',
          'query': '',
        });
      }),
    );
    expect(g.ready, isTrue);

    final a = await g.interpret('è finito il pane');
    expect(a, isA<AddToList>());
    // Va a la lista que ya existe, no a una nueva «spesa».
    final id = applyAction(store, a!);
    expect(store.get(id!)!['title'], 'Spesa casa');

    // La clave en la cabecera, no en la URL.
    expect(sent.url.toString(), isNot(contains('AIza')));
    expect(sent.headers['x-goog-api-key'], 'AIzaTEST1234');
    expect(sent.url.path, endsWith('/gemini-3.1-flash-lite:generateContent'));

    final body = sent.body;
    expect(body, contains('Spesa casa'));
    expect(body, contains('è finito il pane'));
    expect(body, isNot(contains('Latte segreto')));
    expect(body, isNot(contains('contenuto privato')));
    expect(body, isNot(contains('Diario'))); // solo títulos de listas
    expect(body, isNot(contains('Regali nascosti'))); // protegida
    expect(body, isNot(contains('Farmaci'))); // en una categoría protegida
    expect(body, isNot(contains('Salute')));

    final u = await g.usageThisMonth();
    expect(u.calls, 1);
    expect(u.input, 900);
    expect(u.output, 40);
  });

  test('una clave mala no rompe nada: devuelve null y el error', () async {
    final store = sample()..setGemini(key: 'mala');
    final g = GeminiModel(
      () => store,
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({
            'error': {
              'message': 'API key not valid. Please pass a valid API key.',
            },
          }),
          400,
        ),
      ),
    );
    expect(await g.interpret('compra latte'), isNull);
    expect(g.error, 'Chiave non valida');
  });

  test('sin clave no está lista y no llama a nadie', () async {
    final store = sample();
    var calls = 0;
    final g = GeminiModel(
      () => store,
      client: MockClient((_) async {
        calls++;
        return http.Response('{}', 200);
      }),
    );
    expect(g.ready, isFalse);
    expect(await g.interpret('compra latte'), isNull);
    expect(calls, 0);
    store.setGemini(key: 'AIzaX', model: 'gemini-2.5-flash-lite');
    expect(g.ready, isTrue);
    expect(g.model.id, 'gemini-2.5-flash-lite');
  });
}
