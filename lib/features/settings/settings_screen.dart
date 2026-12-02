// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import 'endpoint_editor_screen.dart';
import 'memory_editor_screen.dart';

/// Minimal settings screen for managing endpoints, appearance, tools, media, and system prompt.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final TextEditingController _searxngController = TextEditingController();
  final TextEditingController _systemPromptController = TextEditingController();
  bool _hydratedTextControllers = false;

  @override
  void dispose() {
    _searxngController.dispose();
    _systemPromptController.dispose();
    super.dispose();
  }

  void _hydrateOnce(AppSettings settings) {
    if (_hydratedTextControllers) return;
    _hydratedTextControllers = true;
    _searxngController.text = settings.searxngBaseUrl;
    _systemPromptController.text = settings.defaultSystemPrompt;
  }

  Future<void> _openEditor({EndpointConfig? endpoint}) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => EndpointEditorScreen(endpoint: endpoint),
      ),
    );
  }

  Future<void> _openMemoryEditor() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(builder: (_) => const MemoryEditorScreen()),
    );
  }

  Future<void> _openAuxModelPicker(
    EndpointsState endpointsState,
    AppSettings settings,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _AuxModelPickerSheet(
        endpointsState: endpointsState,
        selectedEndpointId: settings.auxEndpointId,
        selectedModelId: settings.auxModelId,
        onSelectSameAsChat: () {
          ref.read(settingsProvider.notifier).clearAuxModel();
        },
        onSelectModel: (endpointId, modelId) {
          ref
              .read(settingsProvider.notifier)
              .setAuxModel(endpointId: endpointId, modelId: modelId);
        },
      ),
    );
  }

  Future<void> _openMemoryCapDialog(
    AppSettings settings,
    MemoryState memoryState,
  ) async {
    final chosen = await showDialog<int>(
      context: context,
      builder: (_) => _MemoryCapDialog(
        currentCap: settings.memoryMaxChars,
        currentMemoryLength: memoryState.charCount,
      ),
    );
    if (chosen == null || !mounted) return;
    await ref.read(settingsProvider.notifier).setMemoryMaxChars(chosen);
  }

  String _formatAuxModelLabel(
    AppSettings settings,
    EndpointsState endpointsState,
  ) {
    if (!settings.hasAuxModel) {
      return 'Same as chat model';
    }
    final endpoint = endpointsState.endpointById(settings.auxEndpointId);
    final modelId = settings.auxModelId!;
    if (endpoint != null) {
      return '$modelId · ${endpoint.name}';
    }
    return modelId;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final endpointsAsync = ref.watch(endpointsStateProvider);
    final settingsAsync = ref.watch(settingsProvider);
    final memoryAsync = ref.watch(memoryProvider);

    final settings = settingsAsync.valueOrNull ?? AppSettings.defaults;
    if (settingsAsync.hasValue) {
      _hydrateOnce(settings);
    }

    final endpointsState = endpointsAsync.valueOrNull ?? const EndpointsState();
    final memoryState = memoryAsync.valueOrNull ?? const MemoryState();
    final auxModelLabel = _formatAuxModelLabel(settings, endpointsState);

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 40),
        children: <Widget>[
          _SectionHeading(
            title: 'Endpoints',
            trailing: TextButton.icon(
              key: const Key('settings_add_endpoint_button'),
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add_rounded, size: 17),
              label: const Text('Add endpoint'),
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (endpointsState.endpoints.isEmpty)
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: colors.hairline, width: 0.75),
              ),
              child: Text(
                'No endpoints added yet. Add a local Ollama, LM Studio, vLLM, or cloud OpenAI-compatible server.',
                style: TextStyle(fontSize: 13.5, color: colors.inkSecondary),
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
                children: List<Widget>.generate(
                  endpointsState.endpoints.length,
                  (index) {
                    final endpoint = endpointsState.endpoints[index];
                    final modelCount = endpointsState
                        .modelsFor(endpoint.id)
                        .length;
                    final modelText = modelCount == 1
                        ? '1 model'
                        : '$modelCount models';

                    return Column(
                      children: <Widget>[
                        if (index > 0)
                          Divider(height: 1, color: colors.hairline),
                        ListTile(
                          title: Row(
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  endpoint.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w500,
                                    color: colors.ink,
                                  ),
                                ),
                              ),
                              if (endpoint.isDefault) ...<Widget>[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: colors.surfaceSubtle,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: colors.hairline,
                                      width: 0.75,
                                    ),
                                  ),
                                  child: Text(
                                    'Default',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w500,
                                      color: colors.inkSecondary,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            '${endpoint.normalizedBaseUrl} · $modelText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: colors.inkMuted,
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            size: 19,
                            color: colors.inkMuted,
                          ),
                          onTap: () => _openEditor(endpoint: endpoint),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          const SizedBox(height: 28),
          const _SectionHeading(title: 'Appearance'),
          const SizedBox(height: 10),
          SegmentedButton<AppThemeMode>(
            key: const Key('theme_mode_selector'),
            showSelectedIcon: false,
            segments: const <ButtonSegment<AppThemeMode>>[
              ButtonSegment<AppThemeMode>(
                value: AppThemeMode.system,
                label: Text('System'),
              ),
              ButtonSegment<AppThemeMode>(
                value: AppThemeMode.light,
                label: Text('Light'),
              ),
              ButtonSegment<AppThemeMode>(
                value: AppThemeMode.dark,
                label: Text('Dark'),
              ),
            ],
            selected: <AppThemeMode>{settings.themeMode},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) return;
              ref.read(settingsProvider.notifier).setThemeMode(selection.first);
            },
          ),
          const SizedBox(height: 28),
          const _SectionHeading(title: 'Auxiliary'),
          const SizedBox(height: 10),
          Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colors.hairline, width: 0.75),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                ListTile(
                  key: const Key('aux_model_tile'),
                  title: const Text(
                    'Aux model',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const SizedBox(height: 2),
                      Text(
                        auxModelLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          color: colors.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Titles, follow-up questions & memory',
                        style: TextStyle(fontSize: 12, color: colors.inkMuted),
                      ),
                    ],
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: colors.inkMuted,
                  ),
                  onTap: () => _openAuxModelPicker(endpointsState, settings),
                ),
                Divider(height: 1, color: colors.hairline),
                SwitchListTile(
                  key: const Key('follow_ups_switch'),
                  value: settings.followUpsEnabled,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setFollowUpsEnabled(value),
                  title: const Text(
                    'Follow-up questions',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    'Suggest 3 next questions after each reply',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.inkSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          const _SectionHeading(title: 'Memory'),
          const SizedBox(height: 10),
          Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colors.hairline, width: 0.75),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: <Widget>[
                SwitchListTile(
                  key: const Key('memory_enabled_switch'),
                  value: settings.memoryEnabled,
                  onChanged: (value) => ref
                      .read(settingsProvider.notifier)
                      .setMemoryEnabled(value),
                  title: const Text(
                    'Memory',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    'Remember key facts across chats',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: colors.inkSecondary,
                    ),
                  ),
                ),
                Divider(height: 1, color: colors.hairline),
                ListTile(
                  key: const Key('memory_cap_tile'),
                  title: const Text(
                    'Memory character cap',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    '${formatCharCount(settings.memoryMaxChars)} chars',
                    style: ChinwagTheme.tabularStyle(
                      TextStyle(fontSize: 12.5, color: colors.inkSecondary),
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: colors.inkMuted,
                  ),
                  onTap: () => _openMemoryCapDialog(settings, memoryState),
                ),
                Divider(height: 1, color: colors.hairline),
                ListTile(
                  key: const Key('memory_file_tile'),
                  title: const Text(
                    'Memory file',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  subtitle: Text(
                    '${formatCharCount(memoryState.charCount)} / ${formatCharCount(settings.memoryMaxChars)} chars',
                    style: ChinwagTheme.tabularStyle(
                      TextStyle(
                        fontSize: 12.5,
                        color: memoryState.charCount > settings.memoryMaxChars
                            ? colors.danger
                            : colors.inkSecondary,
                      ),
                    ),
                  ),
                  trailing: Icon(
                    Icons.chevron_right_rounded,
                    size: 19,
                    color: colors.inkMuted,
                  ),
                  onTap: _openMemoryEditor,
                ),
              ],
            ),
          ),
          const SizedBox(height: 28),
          const _SectionHeading(title: 'Web Search'),
          const SizedBox(height: 10),
          Material(
            color: colors.surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: colors.hairline, width: 0.75),
            ),
            clipBehavior: Clip.antiAlias,
            child: SwitchListTile(
              key: const Key('default_tools_switch'),
              value: settings.defaultToolsEnabled,
              onChanged: (value) => ref
                  .read(settingsProvider.notifier)
                  .setDefaultToolsEnabled(value),
              title: const Text(
                'Enable web search by default',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500),
              ),
              subtitle: Text(
                'New chats start with client-side search tools active',
                style: TextStyle(fontSize: 12.5, color: colors.inkSecondary),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('searxng_url_field'),
            controller: _searxngController,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: const InputDecoration(
              labelText: 'Custom SearXNG Base URL (optional)',
              hintText: 'https://search.example.com',
              helperText: 'Leave blank to use built-in DuckDuckGo search',
            ),
            onChanged: (value) {
              ref.read(settingsProvider.notifier).setSearxngBaseUrl(value);
            },
          ),
          const SizedBox(height: 28),
          const _SectionHeading(title: 'Video Attachments'),
          const SizedBox(height: 10),
          SegmentedButton<bool>(
            key: const Key('video_mode_selector'),
            showSelectedIcon: false,
            segments: const <ButtonSegment<bool>>[
              ButtonSegment<bool>(value: false, label: Text('Keyframes')),
              ButtonSegment<bool>(value: true, label: Text('Native raw video')),
            ],
            selected: <bool>{settings.videoSendRawDefault},
            onSelectionChanged: (selection) {
              if (selection.isEmpty) return;
              ref
                  .read(settingsProvider.notifier)
                  .setVideoSendRawDefault(selection.first);
            },
          ),
          const SizedBox(height: 6),
          Text(
            settings.videoSendRawDefault
                ? 'Sends raw base64 video_url (up to 25 MB; requires native video model support).'
                : 'Universal mode — extracts evenly-spaced JPEG keyframes for any vision model.',
            style: TextStyle(fontSize: 12, color: colors.inkMuted),
          ),
          const SizedBox(height: 28),
          const _SectionHeading(title: 'Default System Prompt'),
          const SizedBox(height: 10),
          TextField(
            key: const Key('default_system_prompt_field'),
            controller: _systemPromptController,
            minLines: 3,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Optional instructions applied to new conversations…',
            ),
            onChanged: (value) {
              ref.read(settingsProvider.notifier).setDefaultSystemPrompt(value);
            },
          ),
        ],
      ),
    );
  }
}

class _AuxModelPickerSheet extends StatelessWidget {
  const _AuxModelPickerSheet({
    required this.endpointsState,
    required this.selectedEndpointId,
    required this.selectedModelId,
    required this.onSelectSameAsChat,
    required this.onSelectModel,
  });

  final EndpointsState endpointsState;
  final String? selectedEndpointId;
  final String? selectedModelId;
  final VoidCallback onSelectSameAsChat;
  final void Function(String endpointId, String modelId) onSelectModel;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final endpoints = endpointsState.endpoints;
    final isDefaultSelected =
        selectedEndpointId == null || selectedModelId == null;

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
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    'Aux model',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Titles, follow-up questions & memory',
                    style: TextStyle(fontSize: 12, color: colors.inkMuted),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.hairline),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: <Widget>[
                  ListTile(
                    key: const Key('aux_model_same_as_chat'),
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 4,
                    ),
                    tileColor: isDefaultSelected
                        ? colors.surfaceSubtle
                        : Colors.transparent,
                    title: Text(
                      'Same as chat model (default)',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: isDefaultSelected
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: colors.ink,
                      ),
                    ),
                    trailing: isDefaultSelected
                        ? Icon(Icons.check_rounded, size: 18, color: colors.ink)
                        : null,
                    onTap: () {
                      onSelectSameAsChat();
                      Navigator.of(context).pop();
                    },
                  ),
                  if (endpoints.isNotEmpty) ...<Widget>[
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Divider(height: 1, color: colors.hairline),
                    ),
                    for (final endpoint in endpoints) ...<Widget>[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 8, 20, 4),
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
                      if (endpointsState.modelsFor(endpoint.id).isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 20,
                            vertical: 6,
                          ),
                          child: Text(
                            'No models added',
                            style: TextStyle(
                              fontSize: 13,
                              color: colors.inkMuted,
                            ),
                          ),
                        )
                      else
                        for (final model in endpointsState.modelsFor(
                          endpoint.id,
                        ))
                          ListTile(
                            key: Key(
                              'aux_model_option_${endpoint.id}_${model.modelId}',
                            ),
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 2,
                            ),
                            tileColor:
                                selectedEndpointId == endpoint.id &&
                                    selectedModelId == model.modelId
                                ? colors.surfaceSubtle
                                : Colors.transparent,
                            title: Text(
                              model.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight:
                                    selectedEndpointId == endpoint.id &&
                                        selectedModelId == model.modelId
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
                            trailing:
                                selectedEndpointId == endpoint.id &&
                                    selectedModelId == model.modelId
                                ? Icon(
                                    Icons.check_rounded,
                                    size: 18,
                                    color: colors.ink,
                                  )
                                : null,
                            onTap: () {
                              onSelectModel(endpoint.id, model.modelId);
                              Navigator.of(context).pop();
                            },
                          ),
                    ],
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MemoryCapDialog extends StatefulWidget {
  const _MemoryCapDialog({
    required this.currentCap,
    required this.currentMemoryLength,
  });

  final int currentCap;
  final int currentMemoryLength;

  @override
  State<_MemoryCapDialog> createState() => _MemoryCapDialogState();
}

class _MemoryCapDialogState extends State<_MemoryCapDialog> {
  static const List<int> _presets = <int>[1000, 2000, 4000, 8000];

  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.currentCap.toString());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  int? get _parsedValue => int.tryParse(_controller.text.trim());

  void _selectPreset(int value) {
    setState(() {
      _controller.text = value.toString();
      _errorText = null;
    });
  }

  void _submit() {
    final parsed = _parsedValue;
    if (parsed == null ||
        parsed < AppSettings.minMemoryMaxChars ||
        parsed > AppSettings.maxMemoryMaxChars) {
      setState(() {
        _errorText =
            'Enter a number between ${formatCharCount(AppSettings.minMemoryMaxChars)} and ${formatCharCount(AppSettings.maxMemoryMaxChars)}.';
      });
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    final parsed = _parsedValue;
    final willExceed =
        parsed != null &&
        parsed >= AppSettings.minMemoryMaxChars &&
        widget.currentMemoryLength > parsed;

    return AlertDialog(
      title: const Text('Memory character cap'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _presets.map((preset) {
              final selected = parsed == preset;
              return Material(
                color: selected ? colors.accent : colors.surfaceSubtle,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                  side: BorderSide(
                    color: selected ? colors.accent : colors.hairline,
                    width: 0.75,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  key: Key('memory_cap_preset_$preset'),
                  onTap: () => _selectPreset(preset),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 6,
                    ),
                    child: Text(
                      formatCharCount(preset),
                      style: ChinwagTheme.tabularStyle(
                        TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          color: selected ? colors.accentInk : colors.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          TextField(
            key: const Key('memory_cap_input'),
            controller: _controller,
            keyboardType: TextInputType.number,
            inputFormatters: <TextInputFormatter>[
              FilteringTextInputFormatter.digitsOnly,
            ],
            decoration: InputDecoration(
              labelText: 'Custom max characters',
              helperText:
                  '${formatCharCount(AppSettings.minMemoryMaxChars)} – ${formatCharCount(AppSettings.maxMemoryMaxChars)} chars',
              errorText: _errorText,
            ),
            onChanged: (_) {
              setState(() {
                _errorText = null;
              });
            },
            onSubmitted: (_) => _submit(),
          ),
          if (willExceed) ...<Widget>[
            const SizedBox(height: 10),
            Text(
              'Current memory (${formatCharCount(widget.currentMemoryLength)} chars) exceeds this cap and will trim on next save.',
              style: TextStyle(fontSize: 12, color: colors.danger),
            ),
          ],
        ],
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const Key('memory_cap_save_button'),
          onPressed: _submit,
          child: const Text('Save'),
        ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.title, this.trailing});

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.chinwag;
    return Row(
      children: <Widget>[
        Text(
          title,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
            color: colors.inkSecondary,
          ),
        ),
        const Spacer(),
        ?trailing,
      ],
    );
  }
}
