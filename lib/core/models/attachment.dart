import 'dart:convert';

import 'package:flutter/foundation.dart';

const Object _unset = Object();

/// Supported attachment categories.
enum AttachmentType {
  image('image'),
  pdf('pdf'),
  video('video');

  const AttachmentType(this.dbValue);

  final String dbValue;

  static AttachmentType fromDbValue(String value) {
    return AttachmentType.values.firstWhere(
      (type) => type.dbValue == value,
      orElse: () => AttachmentType.image,
    );
  }
}

/// A locally stored attachment associated with a [ChatMessage].
@immutable
class ChatAttachment {
  const ChatAttachment({
    required this.id,
    required this.messageId,
    required this.type,
    required this.fileName,
    required this.mimeType,
    required this.filePath,
    required this.fileSizeBytes,
    this.thumbnailPath,
    this.extractedText,
    this.pageCount,
    this.durationMs,
    this.framePaths = const <String>[],
    this.sendRawVideo = false,
    this.width,
    this.height,
    required this.createdAt,
  });

  final String id;
  final String messageId;
  final AttachmentType type;
  final String fileName;
  final String mimeType;
  final String filePath;
  final int fileSizeBytes;
  final String? thumbnailPath;
  final String? extractedText;
  final int? pageCount;
  final int? durationMs;

  /// Extracted JPEG keyframe paths for video attachments.
  final List<String> framePaths;

  /// When `true` on a video attachment, sends raw base64 `video_url` instead of
  /// JPEG keyframes as `image_url` parts.
  final bool sendRawVideo;

  final int? width;
  final int? height;
  final DateTime createdAt;

  ChatAttachment copyWith({
    String? id,
    String? messageId,
    AttachmentType? type,
    String? fileName,
    String? mimeType,
    String? filePath,
    int? fileSizeBytes,
    Object? thumbnailPath = _unset,
    Object? extractedText = _unset,
    Object? pageCount = _unset,
    Object? durationMs = _unset,
    List<String>? framePaths,
    bool? sendRawVideo,
    Object? width = _unset,
    Object? height = _unset,
    DateTime? createdAt,
  }) {
    return ChatAttachment(
      id: id ?? this.id,
      messageId: messageId ?? this.messageId,
      type: type ?? this.type,
      fileName: fileName ?? this.fileName,
      mimeType: mimeType ?? this.mimeType,
      filePath: filePath ?? this.filePath,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      thumbnailPath: identical(thumbnailPath, _unset)
          ? this.thumbnailPath
          : thumbnailPath as String?,
      extractedText: identical(extractedText, _unset)
          ? this.extractedText
          : extractedText as String?,
      pageCount: identical(pageCount, _unset)
          ? this.pageCount
          : pageCount as int?,
      durationMs: identical(durationMs, _unset)
          ? this.durationMs
          : durationMs as int?,
      framePaths: framePaths ?? this.framePaths,
      sendRawVideo: sendRawVideo ?? this.sendRawVideo,
      width: identical(width, _unset) ? this.width : width as int?,
      height: identical(height, _unset) ? this.height : height as int?,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, Object?> toMap() {
    return <String, Object?>{
      'id': id,
      'message_id': messageId,
      'type': type.dbValue,
      'file_name': fileName,
      'mime_type': mimeType,
      'file_path': filePath,
      'file_size_bytes': fileSizeBytes,
      'thumbnail_path': thumbnailPath,
      'extracted_text': extractedText,
      'page_count': pageCount,
      'duration_ms': durationMs,
      'frame_paths_json': framePaths.isEmpty ? null : jsonEncode(framePaths),
      'send_raw_video': sendRawVideo ? 1 : 0,
      'width': width,
      'height': height,
      'created_at': createdAt.toUtc().millisecondsSinceEpoch,
    };
  }

  factory ChatAttachment.fromMap(Map<String, Object?> map) {
    final framesJson = map['frame_paths_json'] as String?;
    var parsedFrames = const <String>[];
    if (framesJson != null && framesJson.isNotEmpty) {
      final decoded = jsonDecode(framesJson);
      if (decoded is List) {
        parsedFrames = List<String>.unmodifiable(
          decoded.whereType<String>(),
        );
      }
    }
    return ChatAttachment(
      id: map['id']! as String,
      messageId: map['message_id']! as String,
      type: AttachmentType.fromDbValue(map['type']! as String),
      fileName: map['file_name']! as String,
      mimeType: map['mime_type']! as String,
      filePath: map['file_path']! as String,
      fileSizeBytes: map['file_size_bytes']! as int,
      thumbnailPath: map['thumbnail_path'] as String?,
      extractedText: map['extracted_text'] as String?,
      pageCount: map['page_count'] as int?,
      durationMs: map['duration_ms'] as int?,
      framePaths: parsedFrames,
      sendRawVideo: (map['send_raw_video'] as int? ?? 0) != 0,
      width: map['width'] as int?,
      height: map['height'] as int?,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        map['created_at']! as int,
        isUtc: true,
      ),
    );
  }

  /// All local filesystem paths owned by this attachment.
  List<String> get allLocalPaths {
    return <String>[
      filePath,
      if (thumbnailPath != null && thumbnailPath!.isNotEmpty) thumbnailPath!,
      ...framePaths,
    ];
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is ChatAttachment &&
            other.id == id &&
            other.messageId == messageId &&
            other.type == type &&
            other.fileName == fileName &&
            other.mimeType == mimeType &&
            other.filePath == filePath &&
            other.fileSizeBytes == fileSizeBytes &&
            other.thumbnailPath == thumbnailPath &&
            other.extractedText == extractedText &&
            other.pageCount == pageCount &&
            other.durationMs == durationMs &&
            listEquals(other.framePaths, framePaths) &&
            other.sendRawVideo == sendRawVideo &&
            other.width == width &&
            other.height == height &&
            other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(
        id,
        messageId,
        type,
        fileName,
        mimeType,
        filePath,
        fileSizeBytes,
        thumbnailPath,
        extractedText,
        pageCount,
        durationMs,
        Object.hashAll(framePaths),
        sendRawVideo,
        width,
        height,
        createdAt,
      );
}
