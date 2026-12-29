import 'record.dart';
import 'store.dart';
import 'notes.dart';

/// Un comentario sobre una nota: sobre toda ella o sobre una parte (un trozo de
/// texto, un elemento de lista, una celda de tabla…).
///
/// Es un registro propio (`type: 'comment'`, `parent`: la nota), aparte de los
/// bloques: no se pinta como contenido, pero viaja con la nota, igual que sus
/// bloques, a los dispositivos enlazados y a quien la tenga compartida.
class Comment {
  const Comment(this.rec);
  final Rec rec;

  String get id => rec.id;
  String get note => rec['parent'] as String? ?? '';

  /// El bloque comentado (`null`: la nota entera).
  String? get block => rec['block'] as String?;

  /// Elemento de lista (su posición al comentar; se busca también por [quote]).
  int? get item => (rec['item'] as num?)?.toInt();

  /// Celda de tabla, «fila:columna».
  String? get cell => rec['cell'] as String?;

  /// Lo que estaba seleccionado (o el texto del elemento / la celda).
  String get quote => rec['quote'] as String? ?? '';

  /// Dónde empezaba lo seleccionado en el texto (para marcarlo si se repite).
  int? get start => (rec['start'] as num?)?.toInt();

  /// Si es una respuesta: el comentario al que responde.
  String? get replyTo => rec['replyTo'] as String?;

  String get text => rec['text'] as String? ?? '';

  /// Quién lo escribió: el id de su dispositivo principal y su nombre.
  String get by => rec['by'] as String? ?? '';
  String get byName => rec['byName'] as String? ?? '';
  int get created => (rec['created'] as num?)?.toInt() ?? rec.updatedMillis;
  bool get resolved => rec['resolved'] == true;

  DateTime get at => DateTime.fromMillisecondsSinceEpoch(created);
}

/// Lo que se comenta, al crearlo.
class CommentAnchor {
  const CommentAnchor({
    this.block,
    this.item,
    this.cell,
    this.quote = '',
    this.start,
  });

  /// Toda la nota.
  const CommentAnchor.note() : this();

  final String? block;
  final int? item;
  final String? cell;
  final String quote;
  final int? start;
}

extension Comments on Store {
  /// Los de [note], del más antiguo al más reciente.
  List<Comment> commentsOf(String note) => [
    for (final r in ofType('comment'))
      if (r['parent'] == note) Comment(r),
  ]..sort((a, b) => a.created.compareTo(b.created));

  /// Todos los de notas que existen, del más reciente al más antiguo.
  List<Comment> get allComments => [
    for (final r in ofType('comment'))
      if (obj(r['parent'] as String? ?? '') != null) Comment(r),
  ]..sort((a, b) => b.created.compareTo(a.created));

  Comment addComment(
    String note,
    String text, {
    CommentAnchor anchor = const CommentAnchor.note(),
    required String by,
    required String byName,
    String? replyTo,
  }) {
    final id = newId();
    final quote = anchor.quote.trim();
    put(id, {
      'type': 'comment',
      'parent': note,
      'text': text.trim(),
      'block': ?anchor.block,
      'item': ?anchor.item,
      'cell': ?anchor.cell,
      'start': ?anchor.start,
      'replyTo': ?replyTo,
      if (quote.isNotEmpty)
        'quote': quote.length > 300 ? '${quote.substring(0, 300)}…' : quote,
      'by': by,
      'byName': byName,
      'created': DateTime.now().millisecondsSinceEpoch,
    });
    return Comment(get(id)!);
  }

  /// Las respuestas a [id], de la más antigua a la más reciente.
  List<Comment> repliesOf(String id) => [
    for (final r in ofType('comment'))
      if (r['replyTo'] == id) Comment(r),
  ]..sort((a, b) => a.created.compareTo(b.created));

  /// El comentario del que cuelga [c] (él mismo si no es una respuesta).
  Comment rootOf(Comment c) {
    final r = c.replyTo == null ? null : get(c.replyTo!);
    return r == null || r.deleted ? c : Comment(r);
  }

  void setCommentResolved(String id, bool resolved) =>
      put(id, {'resolved': resolved});

  /// Dónde está lo comentado, en palabras: «Nota», «Testo», «Lista · Latte»…
  String commentPlace(Comment c) {
    final b = c.block == null ? null : get(c.block!);
    if (c.block == null) return 'Tutta la nota';
    if (b == null || b.deleted) return 'Parte eliminata';
    return switch (b['kind']) {
      BlockKind.checklist => 'Elemento della lista',
      BlockKind.table => 'Cella della tabella',
      BlockKind.image => 'Immagine',
      BlockKind.drawing => 'Disegno',
      BlockKind.audio => 'Audio',
      _ => 'Testo',
    };
  }

  /// La posición del elemento comentado ahora: el que tiene el mismo texto, o
  /// si ya no hay ninguno, el de la posición de entonces.
  int? commentedItem(Comment c, List<CheckItem> items) {
    if (c.item == null) return null;
    final byText = items.indexWhere((i) => i.text.trim() == c.quote);
    if (byText >= 0) return byText;
    return c.item! < items.length ? c.item : null;
  }
}

/// Dónde está [quote] en [text]: la vez más cercana a [start] (si se repite).
/// `null` si ya no está (se editó el texto).
(int, int)? findQuote(String text, String quote, int? start) {
  if (quote.isEmpty) return null;
  final q = quote.endsWith('…') ? quote.substring(0, quote.length - 1) : quote;
  if (q.isEmpty) return null;
  (int, int)? best;
  var from = 0;
  while (true) {
    final i = text.indexOf(q, from);
    if (i < 0) break;
    if (best == null ||
        (start != null && (i - start).abs() < (best.$1 - start).abs())) {
      best = (i, i + q.length);
    }
    from = i + 1;
  }
  return best;
}
