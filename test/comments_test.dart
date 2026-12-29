import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pnote/data/comments.dart';
import 'package:pnote/data/notes.dart';
import 'package:pnote/data/record.dart';
import 'package:pnote/data/store.dart';
import 'package:pnote/notify/inbox.dart';
import 'package:pnote/sync/share_service.dart';
import 'package:pnote/ui/comments_ui.dart';
import 'package:pnote/ui/object_screen.dart';
import 'package:pnote_relay/relay.dart';

import 'relay_sync_test.dart' show until;
import 'screens/screens_test.dart' show demo, frame;
import 'share_test.dart' show phone;

void main() {
  group('datos', () {
    test(
      'un comentario sobre un elemento lo sigue encontrando si se mueve',
      () {
        final s = Store.memory('a')..ensureDefaults();
        final o = s.createObj(Kind.lista, title: 'Spesa');
        final b = s.addBlock(o.id, BlockKind.checklist);
        s.addCheckItems(b, ['Pane', 'Latte', 'Uova']);
        final c = s.addComment(
          o.id,
          'Quello senza lattosio',
          anchor: CommentAnchor(block: b.id, item: 1, quote: 'Latte'),
          by: 'a',
          byName: 'Ana',
        );
        expect(s.commentsOf(o.id).single.text, 'Quello senza lattosio');
        expect(s.commentPlace(c), 'Elemento della lista');
        // «Latte» pasa a ser el primero: el comentario va con él.
        final items = [const CheckItem('Latte'), const CheckItem('Pane')];
        expect(s.commentedItem(c, items), 0);
        // Los comentarios no son bloques: no salen en la nota como contenido.
        expect(s.blocksOf(o.id), hasLength(1));
        s.setCommentResolved(c.id, true);
        expect(s.commentsOf(o.id).single.resolved, isTrue);
      },
    );

    test(
      'la bandeja avisa de los comentarios de otros, no de los míos',
      () async {
        final s = Store.memory('a')..ensureDefaults();
        final o = s.createObj(Kind.nota, title: 'Viaggio');
        final inbox = ReminderInbox()..mine = () => {'a'};
        inbox.attach(s, DateTime.now().subtract(const Duration(minutes: 1)));
        final got = <InboxEntry>[];
        inbox.commented.listen(got.add);

        Rec remote(String id, String by, String text) => Rec.fromJson(
          (Store.memory('x')..put(id, {
                'type': 'comment',
                'parent': o.id,
                'text': text,
                'by': by,
                'byName': by == 'b' ? 'Beto' : 'Ana',
                'created': DateTime.now().millisecondsSinceEpoch,
              }))
              .get(id)!
              .toJson(),
        );

        s.applyRemote(remote('c1', 'b', 'Prenoto io'), 'b');
        s.applyRemote(remote('c2', 'a', 'Scritto da me sul pc'), 'pc');
        s.addComment(o.id, 'Locale', by: 'a', byName: 'Ana');
        // El mismo otra vez (otro dispositivo lo reenvía): no se repite.
        s.applyRemote(remote('c1', 'b', 'Prenoto io'), 'pc');

        await Future<void>.delayed(Duration.zero);
        expect(inbox.entries, hasLength(1));
        final e = inbox.entries.single;
        expect(e.comment, 'c1');
        expect(e.who, 'Beto');
        expect(e.title, 'Viaggio');
        expect(e.read, isFalse);
        expect(got.single.text, 'Prenoto io');
        // Se guarda y se lee igual.
        expect(InboxEntry.fromJson(e.toJson())!.comment, 'c1');
      },
    );
  });

  test('la cita se busca donde estaba aunque la palabra se repita', () {
    const t = 'il latte e poi il latte di soia';
    expect(findQuote(t, 'latte', 17), (18, 23));
    expect(findQuote(t, 'latte', 0), (3, 8));
    expect(findQuote(t, 'caffè', 0), isNull);
    expect(findQuote('abc', 'abc…', null), (0, 3));
  });

  group('compartidas', () {
    late RelayServer relay;
    late Directory data;
    late String url;

    setUp(() async {
      data = await Directory.systemTemp.createTemp('comments-relay');
      relay = await RelayServer.start(
        port: 0,
        address: InternetAddress.loopbackIPv4,
        dataDir: data.path,
        adminCode: 'codice-admin',
      );
      url = 'ws://127.0.0.1:${relay.port}/relay';
    });

    tearDown(() async {
      await relay.close();
      await data.delete(recursive: true);
    });

    test(
      'el comentario de Beto llega a Ana con lo comentado y la avisa',
      () async {
        final ana = await phone('ana', url);
        final beto = await phone('beto', url);
        addTearDown(() async {
          await ana.stop();
          await beto.stop();
        });
        await until(() => ana.relay!.pending && beto.relay!.pending, 'espera');
        expect(await ana.claimRelay('codice-admin'), isTrue);
        final link = (await ana.share!.createInvite()).encode();
        await beto.share!.acceptInvite(
          ShareInvite.parse(link)!,
          useRelay: beto.useRelay,
        );
        await until(() => ana.share!.contacts.length == 1, 'contacto');

        final sa = ana.store;
        final inbox = ReminderInbox()..mine = () => {ana.person.id};
        inbox.attach(sa, DateTime.now());
        final note = sa.createObj(Kind.pagamento, title: 'Preventivo cucina');
        final table = sa.addBlock(
          note.id,
          BlockKind.table,
          data: {
            'rows': [
              ['Voce', 'Prezzo'],
              ['Piano', '1200'],
            ],
          },
        );
        await ana.share!.share(note.id, ana.share!.contacts.single.id);

        final sb = beto.store;
        await until(() => sb.blockOf(table.id) != null, 'llega la nota');
        final c = sb.addComment(
          note.id,
          'Troppo caro, chiedo un altro preventivo',
          anchor: CommentAnchor(block: table.id, cell: '1:1', quote: '1200'),
          by: beto.person.id,
          byName: beto.person.name,
        );

        await until(
          () => sa.commentsOf(note.id).isNotEmpty,
          'llega el comentario',
        );
        final got = sa.commentsOf(note.id).single;
        expect(got.id, c.id);
        expect(got.quote, '1200');
        expect(got.cell, '1:1');
        expect(sa.commentPlace(got), 'Cella della tabella');
        await until(() => inbox.entries.isNotEmpty, 'aviso');
        expect(inbox.entries.single.who, 'beto');
        expect(inbox.entries.single.comment, c.id);

        // Ana lo marca resuelto y a Beto le llega.
        sa.setCommentResolved(c.id, true);
        await until(() => sb.commentsOf(note.id).single.resolved, 'resuelto');
      },
    );
  });

  testWidgets('comentar la nota y llegar a un comentario de otro', (
    tester,
  ) async {
    final (app, _, _) = await demo();
    final store = app.store!;
    final o = store.createObj(Kind.lista, title: 'Spesa');
    final b = store.addBlock(o.id, BlockKind.checklist);
    store.addCheckItems(b, ['Pane', 'Latte']);

    await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
    await tester.pumpAndSettle();

    // Comentario sobre toda la nota, desde el botón de arriba.
    await tester.tap(find.byType(CommentsButton));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Commenta tutta la nota…'),
      'Per sabato',
    );
    await tester.tap(find.byTooltip('Invia'));
    await tester.pumpAndSettle();
    expect(store.commentsOf(o.id).single.text, 'Per sabato');
    expect(store.commentsOf(o.id).single.block, isNull);
    await tester.tapAt(const Offset(10, 10)); // cerrar la hoja
    await tester.pumpAndSettle();

    // Llega uno de Beto sobre «Latte» y se pide ir a él (desde la notificación).
    final c = store.addComment(
      o.id,
      'Prendi quello di avena',
      anchor: CommentAnchor(block: b.id, item: 1, quote: 'Latte'),
      by: 'beto',
      byName: 'Beto',
    );
    await tester.pump();
    CommentFocus.pending.value = c.id;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(CommentFocus.pending.value, isNull);
    expect(find.text('Prendi quello di avena'), findsOneWidget);
    expect(find.text('Beto · Elemento della lista'), findsOneWidget);
    expect(find.text('«Latte»'), findsOneWidget);
    // El elemento lleva el bocadillo y el bloque dice cuántos hay.
    expect(find.text('1 commento'), findsOneWidget);
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets(
    'lo comentado se ve marcado, y tocarlo lleva al comentario; se responde',
    (tester) async {
      final (app, _, _) = await demo();
      final store = app.store!;
      final o = store.createObj(Kind.nota, title: 'Ricetta');
      const text = 'Usa il latte e poi il latte di soia';
      final b = store.addBlock(o.id, BlockKind.text, data: {'text': text});
      final c = store.addComment(
        o.id,
        'Meglio di avena',
        anchor: CommentAnchor(block: b.id, quote: 'latte', start: 21),
        by: 'beto',
        byName: 'Beto',
      );

      await tester.pumpWidget(frame(app, ObjectScreen(id: o.id)));
      await tester.pumpAndSettle();

      // El segundo «latte» va resaltado; el primero no.
      final field = find.byWidgetPredicate(
        (w) => w is EditableText && w.controller.text == text,
      );
      final ctrl = tester.widget<EditableText>(field).controller;
      final span = ctrl.buildTextSpan(
        context: tester.element(field),
        withComposing: false,
      );
      final marked = [
        for (final ch in span.children!.cast<TextSpan>())
          if (ch.style?.backgroundColor != null) ch.text,
      ];
      expect(marked, ['latte']);
      expect((span.children!.first as TextSpan).text, 'Usa il latte e poi il ');

      // Tocar lo marcado abre ese comentario.
      final re = tester.state<EditableTextState>(field).renderEditable;
      final caret = re.getLocalRectForCaret(const TextPosition(offset: 23));
      await tester.tapAt(re.localToGlobal(caret.center));
      await tester.pumpAndSettle();
      expect(find.text('Meglio di avena'), findsOneWidget);
      expect(find.text('Commenti'), findsOneWidget);

      // Responder: queda en el hilo, no como comentario nuevo.
      await tester.tap(find.text('Rispondi'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Scrivi una risposta…'),
        'Ok, la compro',
      );
      await tester.tap(find.byTooltip('Invia'));
      await tester.pumpAndSettle();
      final replies = store.repliesOf(c.id);
      expect(replies.single.text, 'Ok, la compro');
      expect(find.text('Ok, la compro'), findsOneWidget);
      expect(find.text('Rispondi · 1 risposta'), findsOneWidget);
      expect(store.rootOf(replies.single).id, c.id);
    await tester.pump(const Duration(seconds: 1));
    },
  );
}
