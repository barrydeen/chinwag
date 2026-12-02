import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/providers.dart';
import '../../app/theme.dart';
import '../../core/models/models.dart';
import 'endpoint_editor_screen.dart';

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

  @override
  Widget build(BuildContext context) {
    final colors = context.firth;
    final endpointsAsync = ref.watch(endpointsStateProvider);
    final settingsAsync = ref.watch(settingsProvider);

    final settings = settingsAsync.valueOrNull ?? AppSettings.defaults;
    if (settingsAsync.hasValue) {
      _hydrateOnce(settings);
    }

    final endpointsState = endpointsAsync.valueOrNull ?? const EndpointsState();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Settings'),
      ),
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
                children: List<Widget>.generate(endpointsState.endpoints.length,
                    (index) {
                  final endpoint = endpointsState.endpoints[index];
                  final modelCount =
                      endpointsState.modelsFor(endpoint.id).length;
                  final modelText =
                      modelCount == 1 ? '1 model' : '$modelCount models';

                  return Column(
                    children: <Widget>[
                      if (index > 0) Divider(height: 1, color: colors.hairline),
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
                }),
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
              ButtonSegment<bool>(
                value: false,
                label: Text('Keyframes'),
              ),
              ButtonSegment<bool>(
                value: true,
                label: Text('Native raw video'),
              ),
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
              ref
                  .read(settingsProvider.notifier)
                  .setDefaultSystemPrompt(value);
            },
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    required this.title,
    this.trailing,
  });

  final String title;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = context.firth;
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
