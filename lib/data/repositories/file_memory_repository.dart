import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/interfaces/repositories.dart';

/// Local file-backed implementation of [MemoryRepository].
///
/// Stores plain UTF-8 text/markdown at `<baseDir>/<fileName>` (defaulting to
/// `<appDocumentsDir>/memory.md`).
class FileMemoryRepository implements MemoryRepository {
  FileMemoryRepository({
    Future<Directory> Function()? baseDirectoryProvider,
    this.fileName = 'memory.md',
  }) : _baseDirectoryProvider =
            baseDirectoryProvider ?? getApplicationDocumentsDirectory;

  final Future<Directory> Function() _baseDirectoryProvider;
  final String fileName;

  @override
  Future<String> getMemoryFilePath() async {
    final baseDir = await _baseDirectoryProvider();
    return p.join(baseDir.path, fileName);
  }

  @override
  Future<String> readMemory() async {
    final file = File(await getMemoryFilePath());
    if (!await file.exists()) {
      return '';
    }
    return file.readAsString(encoding: utf8);
  }

  @override
  Future<String> writeMemory(String content, {int? maxChars}) async {
    final normalized = _normalizeAndCap(content, maxChars: maxChars);
    final file = File(await getMemoryFilePath());

    if (normalized.isEmpty) {
      if (await file.exists()) {
        await file.delete();
      }
      return '';
    }

    await file.parent.create(recursive: true);
    final tempFile = File(
      '${file.path}.tmp.${DateTime.now().microsecondsSinceEpoch}',
    );
    try {
      await tempFile.writeAsString(
        normalized,
        encoding: utf8,
        flush: true,
      );
      await tempFile.rename(file.path);
    } catch (_) {
      try {
        if (await tempFile.exists()) {
          await tempFile.delete();
        }
      } catch (_) {
        // Ignore cleanup failure after write/rename error.
      }
      rethrow;
    }

    return normalized;
  }

  @override
  Future<void> clearMemory() async {
    final file = File(await getMemoryFilePath());
    if (await file.exists()) {
      await file.delete();
    }
  }

  static String _normalizeAndCap(String content, {int? maxChars}) {
    final normalized = content.replaceAll('\r\n', '\n').trim();
    if (normalized.isEmpty) {
      return '';
    }
    if (maxChars == null) {
      return normalized;
    }
    if (maxChars <= 0) {
      return '';
    }
    if (normalized.length <= maxChars) {
      return normalized;
    }

    final prefix = _truncateRuneSafe(normalized, maxChars);
    final lastNewline = prefix.lastIndexOf('\n');
    if (lastNewline > 0 && lastNewline >= prefix.length ~/ 2) {
      return prefix.substring(0, lastNewline).trimRight();
    }
    return prefix.trimRight();
  }

  /// Truncates [text] to at most [maxCodeUnits] UTF-16 code units without ever
  /// splitting a UTF-16 surrogate pair.
  static String _truncateRuneSafe(String text, int maxCodeUnits) {
    if (text.length <= maxCodeUnits) {
      return text;
    }
    var end = maxCodeUnits;
    if (end > 0 && _isHighSurrogate(text.codeUnitAt(end - 1))) {
      end -= 1;
    }
    return text.substring(0, end);
  }

  static bool _isHighSurrogate(int codeUnit) =>
      codeUnit >= 0xD800 && codeUnit <= 0xDBFF;
}
