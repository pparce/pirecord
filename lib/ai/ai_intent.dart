import '../voice/intent.dart';
import 'ai_prompt.dart';

export 'ai_prompt.dart';

/// Convierte lo que devolvió el modelo en una acción de las de siempre. Si el
/// contenido no tiene sentido (una lista sin nombre, una búsqueda vacía…), se
/// guarda como nota con lo que se dijo, igual que hacen las reglas.
VoiceAction actionFromAiJson(
  Map<String, dynamic> j,
  String original, {
  DateTime? today,
}) {
  String str(String k) => (j[k] is String ? j[k] as String : '').trim();
  final items = (j['items'] is List ? j['items'] as List : const [])
      .whereType<String>()
      .map((e) => e.trim())
      .where((e) => e.isNotEmpty)
      .toList();
  final fallback = NewNote(original.trim());

  switch (str('action')) {
    case 'add_to_list':
      if (str('list').isEmpty || items.isEmpty) return fallback;
      return AddToList(str('list').toLowerCase(), items);
    case 'new_list':
      if (str('list').isEmpty) return fallback;
      return NewList(str('list').toLowerCase(), items);
    case 'new_task':
      return NewTask(
        str('text').isEmpty ? original.trim() : str('text'),
        due: dueFromDay(
          dayInText(original).isNotEmpty ? dayInText(original) : str('day'),
          today ?? DateTime.now(),
        ),
        priority: urgentInText(original) ? 2 : 1,
      );
    case 'new_event':
      final when = dayInText(original).isNotEmpty
          ? dayInText(original)
          : str('day');
      final time = eventTime(original, str('time'));
      final text = str('text').isEmpty ? original.trim() : str('text');
      final now = today ?? DateTime.now();
      // Sin día pero con hora: hoy. Sin ninguno de los dos no es una cita.
      final day =
          dueFromDay(when, now) ??
          (time != null ? dueFromDay('today', now) : null);
      if (day == null) return NewTask(text);
      return NewEvent(text, day: day, time: time);
    case 'search':
      if (str('query').isEmpty) return fallback;
      return SearchFor(str('query'));
    case 'add_table':
      return const AddTable();
    default:
      return str('text').isEmpty ? fallback : NewNote(str('text'));
  }
}
