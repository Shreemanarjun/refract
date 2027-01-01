import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';

import '../domain/ai_providers.dart';
import '../domain/models.dart';
import '../services/browser_service.dart';
import '../state/app_controller.dart';
import 'icon.dart';
import 'modal_shell.dart';

class SettingsModal extends StatefulComponent {
  const SettingsModal({super.key, required this.controller});

  final AppController controller;

  @override
  State<SettingsModal> createState() => _SettingsModalState();
}

class _SettingsModalState extends State<SettingsModal> {
  late String _author;
  late String _theme;
  late String _providerId;
  late String _aiBaseUrl;
  late String _aiModel;
  late String _aiApiKey;
  late String _engine;
  String? _error;

  @override
  void initState() {
    super.initState();
    final settings = component.controller.settings;
    _author = settings.authorName;
    _theme = settings.theme;
    _providerId = settings.aiProvider;
    _aiBaseUrl = settings.aiBaseUrl;
    _aiModel = settings.aiModel;
    _aiApiKey = settings.aiApiKey;
    _engine = settings.compileEngine;
  }

  AiProviderPreset get _preset => aiProviderById(_providerId);

  void _selectProvider(String id) {
    if (id == _providerId) return;
    final preset = aiProviderById(id);
    setState(() {
      _providerId = id;
      _aiBaseUrl = preset.baseUrl;
      _aiModel = preset.defaultModel;
      _aiApiKey = '';
      _error = null;
    });
    Future.microtask(() {
      setInputValue('settings-ai-url', preset.baseUrl);
      setInputValue('settings-ai-model', preset.defaultModel);
      setInputValue('settings-ai-key', '');
    });
  }

  void _save() {
    final preset = _preset;
    final author = _author.trim().isEmpty ? 'Researcher' : _author.trim();
    final baseUrl = preset.baseUrlEditable ? (_aiBaseUrl.trim().isEmpty ? preset.baseUrl : _aiBaseUrl.trim()) : preset.baseUrl;
    final model = _aiModel.trim().isEmpty ? preset.defaultModel : _aiModel.trim();
    final key = _aiApiKey.trim();
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      setState(() => _error = 'Enter a valid http(s) base URL, such as https://api.openai.com/v1.');
      return;
    }
    component.controller.updateSettings(
      AppSettings(
        theme: _theme,
        authorName: author,
        aiProvider: preset.id,
        aiBaseUrl: baseUrl,
        aiModel: model,
        aiApiKey: key,
        compileEngine: _engine,
      ),
    );
    component.controller.closeSettings();
    component.controller.showToast('Settings saved');
  }

  @override
  Component build(BuildContext context) {
    final preset = _preset;
    final configured = _aiApiKey.trim().isNotEmpty;
    return ModalShell(
      title: 'Settings',
      subtitle: 'Saved in this browser. Your key is only sent to the AI provider you choose.',
      onClose: component.controller.closeSettings,
      size: 'md',
      testId: 'settings-modal',
      children: [
        if (_error != null)
          div([
            const Icon('alert', size: 16),
            Component.text(_error!),
          ], classes: 'inline-error', attributes: {'role': 'alert', 'data-testid': 'settings-error'}),
        section([
          h3([Component.text('Profile & appearance')], classes: 'settings-heading'),
          div([
            label([
              span([Component.text('Author name')], classes: 'field-label'),
              input<String>(
                classes: 'input',
                type: InputType.text,
                id: 'settings-author',
                attributes: {
                  'value': _author,
                  'placeholder': 'Researcher',
                  'data-testid': 'settings-author',
                  'autocomplete': 'off',
                },
                onInput: (value) => _author = value,
              ),
              span([Component.text('Used on review comments and presence avatars.')], classes: 'field-hint'),
            ], classes: 'field'),
            div([
              span([Component.text('Appearance')], classes: 'field-label'),
              div([
                button(
                  [const Icon('sun', size: 15), Component.text('Light')],
                  classes: 'segment ${_theme == 'light' ? 'active' : ''}',
                  attributes: {
                    'type': 'button',
                    'data-testid': 'settings-theme-light',
                    'aria-pressed': '${_theme == 'light'}',
                  },
                  onClick: () => setState(() => _theme = 'light'),
                ),
                button(
                  [const Icon('moon', size: 15), Component.text('Dark')],
                  classes: 'segment ${_theme == 'dark' ? 'active' : ''}',
                  attributes: {
                    'type': 'button',
                    'data-testid': 'settings-theme-dark',
                    'aria-pressed': '${_theme == 'dark'}',
                  },
                  onClick: () => setState(() => _theme = 'dark'),
                ),
              ], classes: 'segmented'),
            ], classes: 'field'),
          ], classes: 'form-grid two'),
          label([
            span([Component.text('LaTeX engine')], classes: 'field-label'),
            select([
              option([Component.text('Auto-detect (pdfLaTeX, or XeLaTeX for fontspec)')], value: 'auto', selected: _engine == 'auto'),
              option([Component.text('pdfLaTeX')], value: 'pdflatex', selected: _engine == 'pdflatex'),
              option([Component.text('XeLaTeX')], value: 'xelatex', selected: _engine == 'xelatex'),
            ], classes: 'input select-input', id: 'settings-engine', attributes: {'data-testid': 'settings-engine'}, onChange: (values) {
              if (values.isNotEmpty) _engine = values.first;
            }),
            span([
              Component.text('Auto works for almost every paper and picks XeLaTeX when custom fonts are requested.'),
            ], classes: 'field-hint'),
          ], classes: 'field'),
        ], classes: 'settings-section'),
        section([
          div([
            h3([Component.text('AI assistant')], classes: 'settings-heading'),
            span([
              Component.text(configured ? '${preset.label} configured' : 'Offline assistant only'),
            ], classes: 'badge ${configured ? 'badge-violet' : 'badge-neutral'}', attributes: {'data-testid': 'settings-ai-status'}),
          ], classes: 'settings-heading-row'),
          p([
            Component.text(
              'Bring a key from OpenCode Go, ChatGPT (OpenAI API), or Claude (Anthropic API). Without a key, the built-in assistant still proofreads, outlines, reports stats, and fixes common compile errors locally. With a key, free-form requests use your model with the full project in context.',
            ),
          ], classes: 'settings-copy'),
          div([
            for (final provider in aiProviders) _providerCard(provider),
          ], classes: 'provider-grid', attributes: {'role': 'radiogroup', 'aria-label': 'AI provider'}),
          p([Component.text(preset.description)], classes: 'settings-copy provider-description', attributes: {'data-testid': 'settings-provider-description'}),
          div([
            label([
              span([Component.text('API base URL')], classes: 'field-label'),
              input<String>(
                classes: 'input ${!preset.baseUrlEditable ? 'input-readonly' : ''}',
                type: InputType.text,
                id: 'settings-ai-url',
                attributes: {
                  'value': _aiBaseUrl,
                  'placeholder': preset.baseUrl,
                  'data-testid': 'settings-ai-url',
                  'autocomplete': 'off',
                  'spellcheck': 'false',
                  if (!preset.baseUrlEditable) 'readonly': 'readonly',
                },
                onInput: (value) => _aiBaseUrl = value,
              ),
              span([
                Component.text(
                  preset.baseUrlEditable
                      ? 'Point this at a proxy or gateway if your provider requires one.'
                      : 'OpenCode Go requests go through this site\'s /api/ai/opencode-go function.',
                ),
              ], classes: 'field-hint'),
            ], classes: 'field'),
            label([
              span([Component.text('Model')], classes: 'field-label'),
              input<String>(
                classes: 'input',
                type: InputType.text,
                id: 'settings-ai-model',
                attributes: {
                  'value': _aiModel,
                  'placeholder': preset.defaultModel,
                  'list': 'ai-model-options',
                  'data-testid': 'settings-ai-model',
                  'autocomplete': 'off',
                  'spellcheck': 'false',
                },
                onInput: (value) => _aiModel = value,
              ),
              span([Component.text('Pick a suggestion or type any model ID your account can use.')], classes: 'field-hint'),
            ], classes: 'field'),
          ], classes: 'form-grid two'),
          Component.element(
            tag: 'datalist',
            id: 'ai-model-options',
            children: [
              for (final model in preset.models) Component.element(tag: 'option', attributes: {'value': model}),
            ],
          ),
          label([
            div([
              span([Component.text('API key')], classes: 'field-label'),
              span([Component.text(preset.consoleLabel)], classes: 'field-label-note'),
            ], classes: 'field-label-row'),
            input<String>(
              classes: 'input',
              type: InputType.password,
              id: 'settings-ai-key',
              attributes: {
                'value': _aiApiKey,
                'placeholder': preset.keyHint,
                'data-testid': 'settings-ai-key',
                'autocomplete': 'off',
                'spellcheck': 'false',
              },
              onInput: (value) => _aiApiKey = value,
            ),
            span([
              Component.text(
                preset.id == 'opencode-go'
                    ? '${preset.note} The key is stored only in this browser.'
                    : 'Stored only in this browser and never included in exports or share links. Requests go directly from your browser to ${preset.label}; the optional base URL lets you use a CORS proxy or gateway.',
              ),
            ], classes: 'field-hint', attributes: {'data-testid': 'settings-key-hint'}),
          ], classes: 'field'),
          div([
            const Icon('shield', size: 16),
            Component.text(
              'Local-first by default: projects, chats, snapshots, and API keys live only in this browser. Use "Export .zip" for backups before clearing site data. Provider bills and rate limits apply to your own account.',
            ),
          ], classes: 'callout callout-amber'),
        ], classes: 'settings-section'),
        div([
          button(
            [Component.text('Cancel')],
            classes: 'btn btn-ghost',
            attributes: {'type': 'button', 'data-testid': 'settings-cancel'},
            onClick: component.controller.closeSettings,
          ),
          button(
            [const Icon('check', size: 15), Component.text('Save settings')],
            classes: 'btn btn-primary',
            attributes: {'type': 'button', 'data-testid': 'settings-save'},
            onClick: _save,
          ),
        ], classes: 'modal-actions'),
      ],
    );
  }

  Component _providerCard(AiProviderPreset provider) {
    final active = provider.id == _providerId;
    final icon = switch (provider.id) {
      'opencode-go' => 'terminal',
      'claude' => 'message',
      _ => 'sparkles',
    };
    return button(
      [
        span([const Icon('check', size: 13)], classes: 'provider-check'),
        span([Icon(icon, size: 17)], classes: 'provider-icon provider-icon-${provider.id}'),
        div([
          span([Component.text(provider.label)], classes: 'provider-name'),
          span([Component.text(provider.tagline)], classes: 'provider-tagline'),
        ], classes: 'provider-copy'),
      ],
      classes: 'provider-card ${active ? 'active' : ''} provider-card-${provider.id}',
      attributes: {
        'type': 'button',
        'role': 'radio',
        'aria-checked': '$active',
        'data-testid': 'settings-provider-${provider.id}',
      },
      onClick: () => _selectProvider(provider.id),
    );
  }
}
