Future<bool> tinyHasModel() async => false;
Future<void> tinyDownload() async => throw UnsupportedError('TinyASR');
int get tinyReceivedBytes => 0;
Future<void> tinyDelete() async {}
Future<String?> tinyTranscribe(
  String audioPath, {
  String lang = 'auto',
  void Function(int percent)? onProgress,
}) async => null;
