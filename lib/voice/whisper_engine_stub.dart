/// En la web no hay Whisper.
bool get whisperSupported => false;

Future<String> whisperModelPath(String model) async =>
    throw UnsupportedError('Whisper non è disponibile qui');

Future<bool> whisperHasModel(String model) async => false;

Future<void> whisperDownload(String model) async =>
    throw UnsupportedError('Whisper non è disponibile qui');

Future<int> whisperPartialBytes(String model) async => 0;

Future<void> whisperDelete(String model) async {}

Future<String?> whisperTranscribe(
  String model,
  String audioPath, {
  String lang = 'auto',
  void Function(int percent)? onProgress,
}) async => null;
