// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../app/providers.dart';
import '../../../app/theme.dart';
import '../../../core/models/models.dart';

/// Bottom sheet allowing in-chat switching across all configured endpoints and models.
class ModelSwitcherSheet extends StatelessWidget {
  const ModelSwitcherSheet({
    super.key,
    required this.endpointsState,
    required this.selectedEndpointId,
    required this.selectedModelId,
    required this.onSelect,
    required this.onManageEndpoints,
    this.onEditEndpoint,
  });

  final EndpointsState endpointsState;
  final String? selectedEndpointId;
  final String? selectedModelId;
  final void Function(String endpointId, String modelId) onSelect;
  final VoidCallback onManageEndpoints;
  final ValueChanged<EndpointConfig>? onEditEndpoint;

  String _compactUrl(String baseUrl) {
    final uri = Uri.tryParse(baseUrl.trim());
    if (uri != null && uri.host.isNotEmpty) {
      return uri.hasPort ? '${uri.host}:${uri.port}' : uri.host;
    }
    return baseUrl;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final endpoints = endpointsState.endpoints;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 16, 12),
              child: Row(
                children: <Widget>[
                  Text(
                    'Switch model',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: () {
                      Navigator.of(context).pop();
                      onManageEndpoints();
                    },
                    child: const Text('Manage'),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.hairline),
            if (endpoints.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      'No endpoints configured yet.',
                      style: TextStyle(
                        fontSize: 14,
                        color: colors.inkSecondary,
                      ),
                    ),
                    const SizedBox(height: 14),
                    FilledButton(
                      onPressed: () {
                        Navigator.of(context).pop();
                        onManageEndpoints();
                      },
                      child: const Text('Add an endpoint'),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: endpoints.length,
                  itemBuilder: (context, index) {
                    final endpoint = endpoints[index];
                    final models = endpointsState.modelsFor(endpoint.id);
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
                            child: Row(
                              children: <Widget>[
                                Expanded(
                                  child: Text(
                                    endpoint.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      letterSpacing: 0.2,
                                      color: colors.inkSecondary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  _compactUrl(endpoint.normalizedBaseUrl),
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: colors.inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (models.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                                vertical: 8,
                              ),
                              child: Row(
                                children: <Widget>[
                                  Text(
                                    'No models added',
                                    style: TextStyle(
                                      fontSize: 13,
                                      color: colors.inkMuted,
                                    ),
                                  ),
                                  if (onEditEndpoint != null) ...<Widget>[
                                    const SizedBox(width: 8),
                                    TextButton(
                                      onPressed: () {
                                        Navigator.of(context).pop();
                                        onEditEndpoint!(endpoint);
                                      },
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                        ),
                                      ),
                                      child: const Text('Add models'),
                                    ),
                                  ],
                                ],
                              ),
                            )
                          else
                            ...models.map((model) {
                              final isSelected =
                                  selectedEndpointId == endpoint.id &&
                                  selectedModelId == model.modelId;
                              return ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 20,
                                  vertical: 2,
                                ),
                                tileColor: isSelected
                                    ? colors.surfaceSubtle
                                    : Colors.transparent,
                                title: Text(
                                  model.displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: isSelected
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: colors.ink,
                                  ),
                                ),
                                subtitle: model.displayName != model.modelId
                                    ? Text(
                                        model.modelId,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: colors.inkMuted,
                                        ),
                                      )
                                    : null,
                                trailing: isSelected
                                    ? Icon(
                                        Icons.check_rounded,
                                        size: 18,
                                        color: colors.ink,
                                      )
                                    : null,
                                onTap: () {
                                  onSelect(endpoint.id, model.modelId);
                                  Navigator.of(context).pop();
                                },
                              );
                            }),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
