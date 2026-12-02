import 'package:flutter/foundation.dart';

import 'endpoint.dart';

/// Result returned by a selective memory update check after a chat turn.
@immutable
class MemoryUpdateResult {
  const MemoryUpdateResult({
    required this.updated,
    required this.memory,
    this.reason,
  });

  final bool updated;
  final String memory;
  final String? reason;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is MemoryUpdateResult &&
            other.updated == updated &&
            other.memory == memory &&
            other.reason == reason;
  }

  @override
  int get hashCode => Object.hash(updated, memory, reason);
}

/// Resolved endpoint and model ID for auxiliary tasks (chat titles, follow-up
/// suggestions, and user memory updates).
@immutable
class AuxModelTarget {
  const AuxModelTarget({
    required this.endpoint,
    required this.modelId,
  });

  final EndpointConfig endpoint;
  final String modelId;

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        other is AuxModelTarget &&
            other.endpoint == endpoint &&
            other.modelId == modelId;
  }

  @override
  int get hashCode => Object.hash(endpoint, modelId);
}
