// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';

const Uuid _uuid = Uuid();

/// Editor screen for creating or modifying an OpenAI-compatible endpoint and its models.
class EndpointEditorScreen extends ConsumerStatefulWidget {
  const EndpointEditorScreen({super.key, this.endpoint});

  final EndpointConfig? endpoint;

  @override
  ConsumerState<EndpointEditorScreen> createState() =>
      _EndpointEditorScreenState();
}

class _EndpointEditorScreenState extends ConsumerState<EndpointEditorScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _apiKeyController;
  final TextEditingController _manualModelController = TextEditingController();

  late final String _endpointId;
  late bool _isDefault;
  bool _obscureApiKey = true;
  bool _isSaving = false;
  bool _isFetchingModels = false;
  String? _fetchError;

  /// Currently configured models (both saved and newly added/checked).
  final List<ModelEntry> _configuredModels = <ModelEntry>[];

  /// IDs of previously persisted manual models deleted during this edit session.
  final Set<String> _deletedManualIds = <String>{};

  /// Models returned by `GET /models` during this session, shown with checkboxes.
  List<String> _discoveredModelIds = <String>[];
  final Set<String> _selectedDiscoveredIds = <String>{};

  bool get _isEditing => widget.endpoint != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.endpoint;
    final endpointsState =
        ref.read(endpointsStateProvider).valueOrNull ?? const EndpointsState();

    _endpointId = existing?.id ?? _uuid.v4();
    _nameController = TextEditingController(text: existing?.name ?? '');
    _baseUrlController = TextEditingController(text: existing?.baseUrl ?? '');
    _apiKeyController = TextEditingController(text: existing?.apiKey ?? '');
    _isDefault = existing?.isDefault ?? endpointsState.endpoints.isEmpty;

    if (existing != null) {
      _configuredModels.addAll(endpointsState.modelsFor(existing.id));
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    _baseUrlController.dispose();
    _apiKeyController.dispose();
    _manualModelController.dispose();
    super.dispose();
  }

  EndpointConfig _buildDraftEndpoint() {
    final now = DateTime.now().toUtc();
    final apiKey = _apiKeyController.text.trim();
    return EndpointConfig(
      id: _endpointId,
      name: _nameController.text.trim().isEmpty
          ? 'Custom Endpoint'
          : _nameController.text.trim(),
      baseUrl: _baseUrlController.text.trim(),
      apiKey: apiKey.isEmpty ? null : apiKey,
      isDefault: _isDefault,
      supportsStreamOptions: widget.endpoint?.supportsStreamOptions,
      supportsTools: widget.endpoint?.supportsTools,
      createdAt: widget.endpoint?.createdAt ?? now,
      updatedAt: now,
    );
  }

  Future<void> _fetchModels() async {
    final rawUrl = _baseUrlController.text.trim();
    if (rawUrl.isEmpty) {
      setState(() => _fetchError = 'Enter a Base URL first.');
      return;
    }

    setState(() {
      _isFetchingModels = true;
      _fetchError = null;
    });

    try {
      final remote = await ref
          .read(endpointsStateProvider.notifier)
          .fetchRemoteModels(_buildDraftEndpoint());

      if (!mounted) return;
      final existingIds = _configuredModels.map((m) => m.modelId).toSet();
      final ids = remote.map((r) => r.id).where((id) => id.isNotEmpty).toList();

      setState(() {
        _isFetchingModels = false;
        _discoveredModelIds = ids;
        _selectedDiscoveredIds
          ..clear()
          ..addAll(
            ids.where((id) => existingIds.isEmpty || existingIds.contains(id)),
          );
        if (_selectedDiscoveredIds.isEmpty) {
          _selectedDiscoveredIds.addAll(ids);
        }
        _syncSelectedDiscoveredIntoConfigured();
        if (ids.isEmpty) {
          _fetchError =
              'No models were returned by /models. You can add models manually below.';
        }
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _isFetchingModels = false;
        _fetchError =
            'Could not fetch models ($error). You can still add models manually.';
      });
    }
  }

  void _syncSelectedDiscoveredIntoConfigured() {
    final now = DateTime.now().toUtc();
    final manualModels = _configuredModels.where((m) => m.isManual).toList();
    final manualIds = manualModels.map((m) => m.modelId).toSet();

    final existingFetchedById = <String, ModelEntry>{
      for (final m in _configuredModels.where((m) => !m.isManual)) m.modelId: m,
    };

    final nextFetched = <ModelEntry>[];
    for (final id in _discoveredModelIds) {
      if (!_selectedDiscoveredIds.contains(id) || manualIds.contains(id)) {
        continue;
      }
      nextFetched.add(
        existingFetchedById[id] ??
            ModelEntry(
              id: _uuid.v4(),
              endpointId: _endpointId,
              modelId: id,
              displayName: id,
              isManual: false,
              createdAt: now,
            ),
      );
    }

    _configuredModels
      ..clear()
      ..addAll(manualModels)
      ..addAll(nextFetched);
  }

  void _toggleDiscoveredModel(String modelId, bool checked) {
    setState(() {
      if (checked) {
        _selectedDiscoveredIds.add(modelId);
      } else {
        _selectedDiscoveredIds.remove(modelId);
      }
      _syncSelectedDiscoveredIntoConfigured();
    });
  }

  void _addManualModel() {
    final modelId = _manualModelController.text.trim();
    if (modelId.isEmpty) return;

    final alreadyExists = _configuredModels.any((m) => m.modelId == modelId);
    if (alreadyExists) {
      _manualModelController.clear();
      return;
    }

    final entry = ModelEntry(
      id: _uuid.v4(),
      endpointId: _endpointId,
      modelId: modelId,
      displayName: modelId,
      isManual: true,
      createdAt: DateTime.now().toUtc(),
    );

    setState(() {
      _configuredModels.add(entry);
      _manualModelController.clear();
    });
  }

  void _removeConfiguredModel(ModelEntry model) {
    setState(() {
      _configuredModels.removeWhere((m) => m.id == model.id);
      _selectedDiscoveredIds.remove(model.modelId);
      if (model.isManual) {
        _deletedManualIds.add(model.id);
      }
    });
  }

  Future<void> _save() async {
    if (_isSaving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    setState(() => _isSaving = true);
    try {
      final draft = _buildDraftEndpoint();
      await ref
          .read(endpointsStateProvider.notifier)
          .saveEndpointWithModels(
            endpoint: draft,
            models: List<ModelEntry>.unmodifiable(_configuredModels),
            deletedModelIds: _deletedManualIds.toList(),
          );
      if (!mounted) return;
      Navigator.of(context).pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() => _isSaving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Failed to save endpoint: $error')),
      );
    }
  }

  Future<void> _deleteEndpoint() async {
    if (!_isEditing) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final colors = dialogContext.chinwag;
        return AlertDialog(
          title: const Text('Delete endpoint?'),
          content: Text(
            'Remove "${widget.endpoint!.name}" and its saved model list?',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              style: TextButton.styleFrom(foregroundColor: colors.danger),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    await ref.read(endpointsStateProvider.notifier).deleteEndpoint(_endpointId);
    if (!mounted) return;
    Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isEditing ? 'Edit endpoint' : 'Add endpoint'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: TextButton(
              key: const Key('save_endpoint_button'),
              onPressed: _isSaving ? null : _save,
              child: _isSaving
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 1.5),
                    )
                  : const Text('Save'),
            ),
          ),
        ],
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
          children: <Widget>[
            const _FieldLabel('Name'),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('endpoint_name_field'),
              controller: _nameController,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                hintText: 'Local Ollama, OpenAI, LM Studio…',
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) {
                  return 'Enter a name for this endpoint';
                }
                return null;
              },
            ),
            const SizedBox(height: 18),
            const _FieldLabel('Base URL'),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('endpoint_url_field'),
              controller: _baseUrlController,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                hintText: 'http://192.168.1.x:11434/v1',
                helperText:
                    'e.g. http://192.168.1.x:11434/v1 or https://api.openai.com/v1',
              ),
              validator: (value) {
                final trimmed = value?.trim() ?? '';
                if (trimmed.isEmpty) {
                  return 'Enter an OpenAI-compatible Base URL';
                }
                final uri = Uri.tryParse(trimmed);
                if (uri == null ||
                    !uri.hasScheme ||
                    (uri.scheme != 'http' && uri.scheme != 'https') ||
                    uri.host.isEmpty) {
                  return 'Enter a valid http:// or https:// URL';
                }
                return null;
              },
            ),
            const SizedBox(height: 18),
            const _FieldLabel('API Key (optional)'),
            const SizedBox(height: 6),
            TextFormField(
              key: const Key('endpoint_api_key_field'),
              controller: _apiKeyController,
              obscureText: _obscureApiKey,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                hintText: 'sk-… (leave blank for local servers)',
                suffixIcon: IconButton(
                  key: const Key('toggle_api_key_visibility'),
                  icon: Icon(
                    _obscureApiKey
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                    size: 19,
                    color: colors.inkSecondary,
                  ),
                  tooltip: _obscureApiKey ? 'Show API key' : 'Hide API key',
                  onPressed: () =>
                      setState(() => _obscureApiKey = !_obscureApiKey),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Material(
              color: colors.surface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: BorderSide(color: colors.hairline, width: 0.75),
              ),
              clipBehavior: Clip.antiAlias,
              child: SwitchListTile(
                key: const Key('endpoint_default_switch'),
                value: _isDefault,
                onChanged: (value) => setState(() => _isDefault = value),
                title: const Text(
                  'Default endpoint',
                  style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
                ),
                subtitle: Text(
                  'Used automatically for new conversations',
                  style: TextStyle(fontSize: 12.5, color: colors.inkSecondary),
                ),
              ),
            ),
            const SizedBox(height: 28),
            Row(
              children: <Widget>[
                Text(
                  'Models',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.ink,
                  ),
                ),
                const Spacer(),
                OutlinedButton.icon(
                  key: const Key('fetch_models_button'),
                  onPressed: _isFetchingModels ? null : _fetchModels,
                  icon: _isFetchingModels
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.5,
                            color: colors.ink,
                          ),
                        )
                      : const Icon(Icons.sync_rounded, size: 16),
                  label: const Text('Fetch Models'),
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                  ),
                ),
              ],
            ),
            if (_fetchError != null) ...<Widget>[
              const SizedBox(height: 10),
              Text(
                _fetchError!,
                style: TextStyle(fontSize: 12.5, color: colors.danger),
              ),
            ],
            if (_discoveredModelIds.isNotEmpty) ...<Widget>[
              const SizedBox(height: 12),
              Text(
                'Discovered from /models',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: colors.inkSecondary,
                ),
              ),
              const SizedBox(height: 6),
              Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: colors.hairline, width: 0.75),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: _discoveredModelIds.map((modelId) {
                    final checked = _selectedDiscoveredIds.contains(modelId);
                    return CheckboxListTile(
                      dense: true,
                      value: checked,
                      controlAffinity: ListTileControlAffinity.leading,
                      activeColor: colors.accent,
                      checkColor: colors.accentInk,
                      title: Text(
                        modelId,
                        style: TextStyle(fontSize: 13.5, color: colors.ink),
                      ),
                      onChanged: (value) =>
                          _toggleDiscoveredModel(modelId, value ?? false),
                    );
                  }).toList(),
                ),
              ),
            ],
            const SizedBox(height: 14),
            Row(
              children: <Widget>[
                Expanded(
                  child: TextField(
                    key: const Key('manual_model_id_field'),
                    controller: _manualModelController,
                    autocorrect: false,
                    decoration: const InputDecoration(
                      hintText: 'Add model ID manually (e.g. deepseek-r1:14b)',
                      isDense: true,
                    ),
                    onSubmitted: (_) => _addManualModel(),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  key: const Key('add_manual_model_button'),
                  onPressed: _addManualModel,
                  child: const Text('Add'),
                ),
              ],
            ),
            const SizedBox(height: 14),
            if (_configuredModels.isEmpty)
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: colors.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: colors.hairline, width: 0.75),
                ),
                child: Text(
                  'No models configured yet. Fetch from /models or add a model ID manually.',
                  style: TextStyle(fontSize: 13, color: colors.inkMuted),
                ),
              )
            else
              Material(
                color: colors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: colors.hairline, width: 0.75),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: List<Widget>.generate(_configuredModels.length, (
                    index,
                  ) {
                    final model = _configuredModels[index];
                    return Column(
                      children: <Widget>[
                        if (index > 0)
                          Divider(height: 1, color: colors.hairline),
                        ListTile(
                          dense: true,
                          title: Text(
                            model.displayName,
                            style: TextStyle(fontSize: 14, color: colors.ink),
                          ),
                          subtitle: Text(
                            model.isManual ? 'Manual' : 'Fetched',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colors.inkMuted,
                            ),
                          ),
                          trailing: IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 17,
                              color: colors.inkMuted,
                            ),
                            tooltip: 'Remove model',
                            onPressed: () => _removeConfiguredModel(model),
                          ),
                        ),
                      ],
                    );
                  }),
                ),
              ),
            if (_isEditing) ...<Widget>[
              const SizedBox(height: 32),
              OutlinedButton.icon(
                key: const Key('delete_endpoint_button'),
                onPressed: _deleteEndpoint,
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.danger,
                  side: BorderSide(color: colors.danger.withValues(alpha: 0.5)),
                ),
                icon: const Icon(Icons.delete_outline_rounded, size: 18),
                label: const Text('Delete endpoint'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        color: context.chinwag.inkSecondary,
      ),
    );
  }
}
