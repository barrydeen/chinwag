import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../core/models/models.dart';

/// Reads local file bytes for attachment encoding. Returns `null` if the file
/// does not exist or cannot be read.
typedef AttachmentFileReader = Future<Uint8List?> Function(String path);

/// Builds OpenAI Chat Completions JSON request payloads from Chinwag domain
/// models, including multimodal image, PDF, and video attachments as well as
/// assistant tool-call and `role: "tool"` history messages.
class OpenAiPayloadBuilder {
  const OpenAiPayloadBuilder({
    this._fileReader,
  });

  /// Maximum file size (25 MiB) permitted when sending a raw video data URI.
  static const int maxRawVideoBytes = 25 * 1024 * 1024;

  final AttachmentFileReader? _fileReader;

  /// Builds a complete OpenAI `/chat/completions` JSON request body.
  Future<Map<String, Object?>> buildChatRequest({
    required String modelId,
    required List<ChatMessage> messages,
    String? systemPrompt,
    List<ToolDefinition> tools = const <ToolDefinition>[],
    bool stream = true,
    bool includeUsage = true,
  }) async {
    final wireMessages = await buildMessages(
      messages,
      systemPrompt: systemPrompt,
    );

    final body = <String, Object?>{
      'model': modelId,
      'messages': wireMessages,
      'stream': stream,
    };

    if (stream && includeUsage) {
      body['stream_options'] = const <String, Object?>{
        'include_usage': true,
      };
    }

    if (tools.isNotEmpty) {
      body['tools'] = tools.map((tool) => tool.toOpenAiJson()).toList();
      body['tool_choice'] = 'auto';
    }

    return body;
  }

  /// Converts a list of persisted [ChatMessage]s and an optional [systemPrompt]
  /// into OpenAI `messages` wire JSON objects.
  Future<List<Map<String, Object?>>> buildMessages(
    List<ChatMessage> messages, {
    String? systemPrompt,
  }) async {
    final result = <Map<String, Object?>>[];

    final trimmedSystem = systemPrompt?.trim();
    if (trimmedSystem != null && trimmedSystem.isNotEmpty) {
      result.add(<String, Object?>{
        'role': 'system',
        'content': trimmedSystem,
      });
    }

    for (final message in messages) {
      // Skip failed empty assistant placeholders so they don't pollute context.
      if (message.role == MessageRole.assistant &&
          message.status == MessageStatus.error &&
          message.content.isEmpty &&
          message.toolCalls.isEmpty) {
        continue;
      }

      switch (message.role) {
        case MessageRole.system:
          if (message.content.trim().isNotEmpty) {
            result.add(<String, Object?>{
              'role': 'system',
              'content': message.content,
            });
          }
        case MessageRole.user:
          result.add(await _buildUserMessage(message));
        case MessageRole.assistant:
          result.add(_buildAssistantMessage(message));
        case MessageRole.tool:
          result.add(<String, Object?>{
            'role': 'tool',
            'tool_call_id': message.toolCallId ?? '',
            'content': message.content,
          });
      }
    }

    return result;
  }

  Future<Map<String, Object?>> _buildUserMessage(ChatMessage message) async {
    if (message.attachments.isEmpty) {
      return <String, Object?>{
        'role': 'user',
        'content': message.content,
      };
    }

    final parts = <Map<String, Object?>>[];
    if (message.content.isNotEmpty) {
      parts.add(<String, Object?>{
        'type': 'text',
        'text': message.content,
      });
    }

    for (final attachment in message.attachments) {
      parts.addAll(await _buildAttachmentParts(attachment));
    }

    if (parts.isEmpty) {
      return <String, Object?>{
        'role': 'user',
        'content': '',
      };
    }

    return <String, Object?>{
      'role': 'user',
      'content': parts,
    };
  }

  Map<String, Object?> _buildAssistantMessage(ChatMessage message) {
    if (message.toolCalls.isEmpty) {
      return <String, Object?>{
        'role': 'assistant',
        'content': message.content,
      };
    }

    return <String, Object?>{
      'role': 'assistant',
      'content': message.content.isEmpty ? null : message.content,
      'tool_calls':
          message.toolCalls.map((call) => call.toOpenAiJson()).toList(),
    };
  }

  Future<List<Map<String, Object?>>> _buildAttachmentParts(
    ChatAttachment attachment,
  ) async {
    switch (attachment.type) {
      case AttachmentType.image:
        return _buildImageParts(attachment);
      case AttachmentType.pdf:
        return _buildPdfParts(attachment);
      case AttachmentType.video:
        return _buildVideoParts(attachment);
    }
  }

  Future<List<Map<String, Object?>>> _buildImageParts(
    ChatAttachment attachment,
  ) async {
    final bytes = await _readFileBytes(attachment.filePath);
    if (bytes == null || bytes.isEmpty) {
      return <Map<String, Object?>>[
        <String, Object?>{
          'type': 'text',
          'text': '[Attached image unavailable: ${attachment.fileName}]',
        },
      ];
    }

    final mime =
        attachment.mimeType.trim().isEmpty ? 'image/jpeg' : attachment.mimeType;
    final encoded = base64Encode(bytes);
    return <Map<String, Object?>>[
      <String, Object?>{
        'type': 'image_url',
        'image_url': <String, Object?>{
          'url': 'data:$mime;base64,$encoded',
        },
      },
    ];
  }

  List<Map<String, Object?>> _buildPdfParts(ChatAttachment attachment) {
    final header = attachment.pageCount != null
        ? '[Attached PDF: ${attachment.fileName}, ${attachment.pageCount} pages]'
        : '[Attached PDF: ${attachment.fileName}]';
    final extracted = attachment.extractedText?.trim();
    final body = (extracted == null || extracted.isEmpty)
        ? '(No extractable text found in PDF.)'
        : extracted;
    return <Map<String, Object?>>[
      <String, Object?>{
        'type': 'text',
        'text': '$header\n$body',
      },
    ];
  }

  Future<List<Map<String, Object?>>> _buildVideoParts(
    ChatAttachment attachment,
  ) async {
    final durationLabel = _formatDuration(attachment.durationMs);

    if (attachment.sendRawVideo) {
      final withinMetadataGuard =
          attachment.fileSizeBytes <= maxRawVideoBytes;
      if (withinMetadataGuard) {
        final bytes = await _readFileBytes(attachment.filePath);
        if (bytes != null &&
            bytes.isNotEmpty &&
            bytes.length <= maxRawVideoBytes) {
          final mime = attachment.mimeType.trim().isEmpty
              ? 'video/mp4'
              : attachment.mimeType;
          final header = durationLabel != null
              ? '[Attached video: ${attachment.fileName}, $durationLabel]'
              : '[Attached video: ${attachment.fileName}]';
          return <Map<String, Object?>>[
            <String, Object?>{
              'type': 'text',
              'text': header,
            },
            <String, Object?>{
              'type': 'video_url',
              'video_url': <String, Object?>{
                'url': 'data:$mime;base64,${base64Encode(bytes)}',
              },
            },
          ];
        }
      }
      // Exceeds 25MB limit or raw file unavailable: fall back to keyframes.
      return _buildVideoKeyframeParts(
        attachment,
        durationLabel: durationLabel,
        rawSkippedReason:
            'raw video exceeded 25MB limit or was unavailable; sending keyframes',
      );
    }

    return _buildVideoKeyframeParts(
      attachment,
      durationLabel: durationLabel,
    );
  }

  Future<List<Map<String, Object?>>> _buildVideoKeyframeParts(
    ChatAttachment attachment, {
    String? durationLabel,
    String? rawSkippedReason,
  }) async {
    final frameParts = <Map<String, Object?>>[];
    for (final framePath in attachment.framePaths) {
      final bytes = await _readFileBytes(framePath);
      if (bytes == null || bytes.isEmpty) continue;
      frameParts.add(<String, Object?>{
        'type': 'image_url',
        'image_url': <String, Object?>{
          'url': 'data:image/jpeg;base64,${base64Encode(bytes)}',
        },
      });
    }

    final metaPieces = <String>[
      attachment.fileName,
      ?durationLabel,
      if (frameParts.isNotEmpty)
        '${frameParts.length} evenly-spaced keyframes'
      else
        'no keyframes available',
      ?rawSkippedReason,
    ];

    return <Map<String, Object?>>[
      <String, Object?>{
        'type': 'text',
        'text': '[Attached video: ${metaPieces.join(', ')}]',
      },
      ...frameParts,
    ];
  }

  Future<Uint8List?> _readFileBytes(String path) async {
    if (_fileReader != null) {
      return _fileReader(path);
    }
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      return await file.readAsBytes();
    } catch (_) {
      return null;
    }
  }

  static String? _formatDuration(int? durationMs) {
    if (durationMs == null || durationMs <= 0) return null;
    final totalSeconds = (durationMs / 1000).round();
    final minutes = totalSeconds ~/ 60;
    final seconds = totalSeconds % 60;
    if (minutes > 0) {
      return '${minutes}m ${seconds}s';
    }
    return '${seconds}s';
  }
}
