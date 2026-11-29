import 'dart:io' show Directory, File, FileStat;
import 'dart:typed_data';

const int _maxCachedFiles = 40;

Directory _cacheDirectory() =>
    Directory('${Directory.systemTemp.path}/metagym_plan_cards_v1');

Future<Uint8List?> readPlanCardCacheFile(String fileName) async {
  try {
    final file = File('${_cacheDirectory().path}/$fileName');
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    if (bytes.isEmpty) return null;
    return bytes;
  } catch (_) {
    return null;
  }
}

Future<void> writePlanCardCacheFile(String fileName, Uint8List bytes) async {
  try {
    final dir = _cacheDirectory();
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final target = File('${dir.path}/$fileName');
    final temp = File('${dir.path}/$fileName.tmp');
    await temp.writeAsBytes(bytes, flush: false);
    if (await target.exists()) {
      await target.delete().catchError((_) => target);
    }
    await temp.rename(target.path);

    final entities = await dir
        .list()
        .where((e) => e is File && !e.path.endsWith('.tmp'))
        .cast<File>()
        .toList();
    if (entities.length > _maxCachedFiles) {
      final withStats = <(File, FileStat)>[];
      for (final file in entities) {
        try {
          withStats.add((file, await file.stat()));
        } catch (_) {}
      }
      withStats.sort((a, b) => a.$2.modified.compareTo(b.$2.modified));
      final removeCount = withStats.length - _maxCachedFiles;
      for (var i = 0; i < removeCount; i++) {
        await withStats[i].$1.delete().catchError((_) => withStats[i].$1);
      }
    }
  } catch (_) {
    // Non-fatal: RAM cache still holds the decoded image for this session.
  }
}
