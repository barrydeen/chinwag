import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../core/interfaces/interfaces.dart';

/// Stores copied and processed chat attachments locally under
/// `<appDocumentsDir>/attachments/<attachmentId>/` with path-safety guards.
class LocalAttachmentStorage implements AttachmentStorage {
  LocalAttachmentStorage({
    Future<Directory> Function()? baseDirectoryProvider,
  }) : _baseDirectoryProvider =
            baseDirectoryProvider ?? getApplicationDocumentsDirectory;

  static const String attachmentsFolderName = 'attachments';

  final Future<Directory> Function() _baseDirectoryProvider;

  Future<Directory> _attachmentsRoot() async {
    final baseDir = await _baseDirectoryProvider();
    final root = Directory(p.join(baseDir.path, attachmentsFolderName));
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  @override
  Future<String> createAttachmentDir(String attachmentId) async {
    final safeId = _sanitizeSegment(attachmentId, fallback: 'attachment');
    final root = await _attachmentsRoot();
    final dir = Directory(p.join(root.path, safeId));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir.path;
  }

  @override
  Future<String> copyFileToAttachmentDir(
    String attachmentId,
    String sourcePath,
    String targetFileName,
  ) async {
    final sourceFile = File(sourcePath);
    if (!await sourceFile.exists()) {
      throw FileSystemException('Source file does not exist', sourcePath);
    }

    final dirPath = await createAttachmentDir(attachmentId);
    final safeName = _sanitizeSegment(targetFileName, fallback: 'file');
    final targetPath = p.join(dirPath, safeName);

    if (p.canonicalize(sourcePath) == p.canonicalize(targetPath)) {
      return targetPath;
    }

    final copied = await sourceFile.copy(targetPath);
    return copied.path;
  }

  @override
  Future<void> deleteAttachmentDir(String attachmentId) async {
    final safeId = _sanitizeSegment(attachmentId, fallback: '');
    if (safeId.isEmpty) return;

    final baseDir = await _baseDirectoryProvider();
    final dir = Directory(
      p.join(baseDir.path, attachmentsFolderName, safeId),
    );
    if (await dir.exists()) {
      try {
        await dir.delete(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup; ignore races or already-removed dirs.
      }
    }
  }

  @override
  Future<void> deleteAttachmentFiles(List<String> paths) async {
    final baseDir = await _baseDirectoryProvider();
    final rootPath = p.canonicalize(
      p.join(baseDir.path, attachmentsFolderName),
    );
    final touchedDirs = <String>{};

    for (final path in paths) {
      if (path.trim().isEmpty) continue;
      final file = File(path);
      if (await file.exists()) {
        try {
          await file.delete();
        } on FileSystemException {
          // Ignore best-effort deletion failure.
        }
      }
      final parentDir = p.canonicalize(p.dirname(path));
      if (parentDir != rootPath && p.isWithin(rootPath, parentDir)) {
        touchedDirs.add(parentDir);
      }
    }

    // Prune now-empty per-attachment directories under attachments root.
    for (final dirPath in touchedDirs) {
      final dir = Directory(dirPath);
      if (!await dir.exists()) continue;
      try {
        if (await dir.list().isEmpty) {
          await dir.delete();
        }
      } on FileSystemException {
        // Ignore if non-empty or already removed.
      }
    }
  }

  static String _sanitizeSegment(String input, {required String fallback}) {
    final base = p.basename(input.trim());
    final cleaned = base.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    if (cleaned.isEmpty || cleaned == '.' || cleaned == '..') {
      return fallback;
    }
    return cleaned;
  }
}
