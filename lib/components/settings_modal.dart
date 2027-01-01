import 'dart:async';

import 'package:jaspr/dom.dart';
import 'package:jaspr/jaspr.dart';
import 'package:signals_core/signals_core.dart';

import '../domain/ai_providers.dart';
import '../domain/models.dart';
import '../services/ai_service.dart';
import '../services/browser_service.dart';
import '../state/app_controller.dart';
import '../state/signal_state.dart';
import 'icon.dart';
import 'modal_shell.dart';

class SettingsModal extends StatefulComponent {
  const SettingsModal({super.key, required this.controller});

  final AppController controller;

  @override
  State<SettingsModal> createState() => _SettingsModalState();
}

class _SettingsModalState extends SignalState<SettingsModal> {
  final _author = signal('Researcher');
  final _theme = signal('light');
  final _providerId = signal(AppSettings.defaultAiProvider);
  final _aiBaseUrl = signal(AppSettings.defaultAiBaseUrl);
  final _aiModel = signal(AppSettings.defaultAiModel);
  final _aiApiKey = signal('');
  final _engine = signal('auto');
  final _error = signal<String?>(null);
  final _modelOptions = signal<List<String>>(const []);
  final _fetchedModels = signal<List<String>>(const []);
  final _fetchingModels = signal(false);
  final _modelsStatus = signal('');
  final _modelsError = signal(false);
  int _modelsSeq = 0;

  AppController get _controller => component.controller;

  AiProviderPreset get _preset => aiProviderById(_providerId.value);

  @override
  void initSignalState() {
    final settings = _controller.settings.value;
    _author.value = settings.authorName;
    _theme.value = settings.theme;
    _providerId.value = settings.aiProvider;
    _aiBaseUrl.value = settings.aiBaseUrl;
    _aiModel.value = settings.aiModel;
    _aiApiKey.value = settings.aiApiKey;
    _engine.value = settings.compileEngine;
    _modelOptions.value = aiProviderById(settings.aiProvider).models;
    if (settings.aiApiKey.trim().isNotEmpty) {
      Future.microtask(() => _fetchModels(silent: true));
    }
  }

  @override
  void trackSignals() {
    _theme.value;
    _providerId.value;
    _engine.value;
    _aiApiKey.value;
    _error.value;
    _modelOptions.value;
    _fetchedModels.value;
    _fetchingModels.value;
    _modelsStatus.value;
    _modelsError.value;
  }

  void _selectProvider(String id) {
    if (id == _providerId.value) return;
    final preset = aiProviderById(id);
    _providerId.value = id;
    _aiBaseUrl.value = preset.baseUrl;
    _aiModel.value = preset.defaultModel;
    _aiApiKey.value = '';
    _error.value = null;
    _modelsSeq += 1;
    _fetchingModels.value = false;
    _modelOptions.value = preset.models;
    _fetchedModels.value = const [];
    _modelsStatus.value = '';
    _modelsError.value = false;
    Future.microtask(() {
      setInputValue('settings-ai-url', preset.baseUrl);
      setInputValue('settings-ai-model', preset.defaultModel);
      setInputValue('settings-ai-key', '');
    });
  }

  Future<void> _fetchModels({bool silent = false}) async {
    final preset = _preset;
    final key = _aiApiKey.value.trim();
    if (key.isEmpty && preset.id != 'opencode-go') {
      if (!silent) {
        _modelsError.value = true;
        _modelsStatus.value = 'Enter an API key first to fetch models from ${preset.label}.';
      }
      return;
    }
    final seq = ++_modelsSeq;
    final baseUrl = _aiBaseUrl.value.trim().isEmpty ? preset.baseUrl : _aiBaseUrl.value.trim();
    if (!silent) {
      _fetchingModels.value = true;
      _modelsError.value = false;
      _modelsStatus.value = 'Fetching models from ${preset.label}…';
    }
    try {
      final models = await listAiModels(
        settings: AppSettings(
          aiProvider: preset.id,
          aiBaseUrl: baseUrl,
          aiModel: _aiModel.value,
          aiApiKey: key,
        ),
      );
      if (!mounted || seq != _modelsSeq || _providerId.value != preset.id) return;
      _fetchedModels.value = models;
      _modelOptions.value = models;
      _fetchingModels.value = false;
      _modelsError.value = false;
      _modelsStatus.value =
          '${models.length} models available from ${preset.label}. Pick one below or keep a custom ID.';
    } on AiServiceException catch (error) {
      if (!mounted || seq != _modelsSeq || _providerId.value != preset.id) return;
      _fetchingModels.value = false;
      if (!silent) {
        _modelsError.value = true;
        _modelsStatus.value = error.message;
      }
    } catch (_) {
      if (!mounted || seq != _modelsSeq || _providerId.value != preset.id) return;
      _fetchingModels.value = false;
      if (!silent) {
        _modelsError.value = true;
        _modelsStatus.value = 'Could not fetch models from ${preset.label}. Check your connection and API key.';
      }
    }
  }

  void _selectFetchedModel(String id) {
    if (id.isEmpty) return;
    _aiModel.value = id;
    setInputValue('settings-ai-model', id);
  }

  Future<void> _save() async {
    final preset = _preset;
    final author = _author.value.trim().isEmpty ? 'Researcher' : _author.value.trim();
    final baseUrl = preset.baseUrlEditable
        ? (_aiBaseUrl.value.trim().isEmpty ? preset.baseUrl : _aiBaseUrl.value.trim())
        : preset.baseUrl;
    final model = _aiModel.value.trim().isEmpty ? preset.defaultModel : _aiModel.value.trim();
    final key = _aiApiKey.value.trim();
    final uri = Uri.tryParse(baseUrl);
    if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https') || uri.host.isEmpty) {
      _error.value = 'Enter a valid http(s) base URL, such as https://api.openai.com/v1.';
      return;
    }
    await _controller.updateSettings(
      AppSettings(
        theme: _theme.value,
        authorName: author,
        aiProvider: preset.id,
        aiBaseUrl: baseUrl,
        aiModel: model,
        aiApiKey: key,
        compileEngine: _engine.value,
        autoApplyAiEdits: _controller.settings.value.autoApplyAiEdits,
      ),
    );
    if (!mounted) return;
    _controller.closeSettings();
    _controller.showToast('Settings saved');
  }

  @override
  Component build(BuildContext context) {
    final preset = _preset;
    final configured = _aiApiKey.value.trim().isNotEmpty;
    final theme = _theme.value;
    final engine = _engine.value;
    final error = _error.value;
    return ModalShell(
      title: 'Settings',
      subtitle: 'Saved in this browser. Your key is only sent to the AI provider you choose.',
      onClose: _controller.closeSettings,
      size: 'md',
      testId: 'settings-modal',
      children: [
        if (error != null)
          div(
            [
              const Icon('alert', size: 16),
              Component.text(error),
            ],
            classes: 'inline-error',
            attributes: {'role': 'alert', 'data-testid': 'settings-error'},
          ),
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
                  'value': _author.value,
                  'placeholder': 'Researcher',
                  'data-testid': 'settings-author',
                  'autocomplete': 'off',
                },
                onInput: (value) => _author.value = value,
              ),
              span([Component.text('Used on review comments and presence avatars.')], classes: 'field-hint'),
            ], classes: 'field'),
            div([
              span([Component.text('Appearance')], classes: 'field-label'),
              div([
                button(
                  [const Icon('sun', size: 15), Component.text('Light')],
                  classes: 'segment ${theme == 'light' ? 'active' : ''}',
                  attributes: {
                    'type': 'button',
                    'data-testid': 'settings-theme-light',
                    'aria-pressed': '${theme == 'light'}',
                  },
                  onClick: () => _theme.value = 'light',
                ),
                button(
                  [const Icon('moon', size: 15), Component.text('Dark')],
                  classes: 'segment ${theme == 'dark' ? 'active' : ''}',
                  attributes: {
                    'type': 'button',
                    'data-testid': 'settings-theme-dark',
                    'aria-pressed': '${theme == 'dark'}',
                  },
                  onClick: () => _theme.value = 'dark',
                ),
              ], classes: 'segmented'),
            ], classes: 'field'),
          ], classes: 'form-grid two'),
          label([
            span([Component.text('LaTeX engine')], classes: 'field-label'),
            select(
              [
                option(
                  [Component.text('Auto — pdfLaTeX, with a compatibility shim for XeLaTeX-only documents')],
                  value: 'auto',
                  selected: engine == 'auto',
                ),
                option([Component.text('pdfLaTeX')], value: 'pdflatex', selected: engine == 'pdflatex'),
                option([Component.text('XeLaTeX')], value: 'xelatex', selected: engine == 'xelatex'),
              ],
              classes: 'input select-input',
              id: 'settings-engine',
              attributes: {'data-testid': 'settings-engine'},
              onChange: (values) {
                if (values.isNotEmpty) _engine.value = values.first;
              },
            ),
            span([
              Component.text(
                'pdfLaTeX compiles almost any LaTeX. XeLaTeX-only documents (fontspec, unicode-math, Unicode symbols) are adapted automatically; if XeLaTeX is picked explicitly and cannot start, Refract falls back to pdfLaTeX.',
              ),
            ], classes: 'field-hint'),
          ], classes: 'field'),
        ], classes: 'settings-section'),
        section([
          div([
            h3([Component.text('AI assistant')], classes: 'settings-heading'),
            span(
              [
                Component.text(configured ? '${preset.label} configured' : 'Offline assistant only'),
              ],
              classes: 'badge ${configured ? 'badge-violet' : 'badge-neutral'}',
              attributes: {'data-testid': 'settings-ai-status'},
            ),
          ], classes: 'settings-heading-row'),
          p([
            Component.text(
              'Bring a key from OpenCode Go, ChatGPT (OpenAI API), or Claude (Anthropic API). Without a key, the built-in assistant still proofreads, outlines, reports stats, and fixes common compile errors locally. With a key, free-form requests use your model with the full project in context.',
            ),
          ], classes: 'settings-copy'),
          div(
            [
              for (final provider in aiProviders) _providerCard(provider),
            ],
            classes: 'provider-grid',
            attributes: {'role': 'radiogroup', 'aria-label': 'AI provider'},
          ),
          p(
            [Component.text(preset.description)],
            classes: 'settings-copy provider-description',
            attributes: {'data-testid': 'settings-provider-description'},
          ),
          div([
            label([
              span([Component.text('API base URL')], classes: 'field-label'),
              input<String>(
                classes: 'input ${!preset.baseUrlEditable ? 'input-readonly' : ''}',
                type: InputType.text,
                id: 'settings-ai-url',
                attributes: {
                  'value': _aiBaseUrl.value,
                  'placeholder': preset.baseUrl,
                  'data-testid': 'settings-ai-url',
                  'autocomplete': 'off',
                  'spellcheck': 'false',
                  if (!preset.baseUrlEditable) 'readonly': 'readonly',
                },
                onInput: (value) => _aiBaseUrl.value = value,
              ),
              span([
                Component.text(
                  preset.baseUrlEditable
                      ? 'Point this at a proxy or gateway if your provider requires one.'
                      : 'OpenCode Go requests go through this site\'s /api/ai/opencode-go function.',
                ),
              ], classes: 'field-hint'),
            ], classes: 'field'),
            div([
              div([
                span([Component.text('Model')], classes: 'field-label'),
                button(
                  [
                    const Icon('refresh', size: 12),
                    Component.text(_fetchingModels.value ? 'Fetching…' : 'Fetch models'),
                  ],
                  classes: 'btn btn-outline btn-xs',
                  attributes: {
                    'type': 'button',
                    'data-testid': 'settings-fetch-models',
                    if (_fetchingModels.value) 'disabled': 'disabled',
                  },
                  onClick: () {
                    unawaited(_fetchModels());
                  },
                ),
              ], classes: 'field-label-row'),
              input<String>(
                classes: 'input',
                type: InputType.text,
                id: 'settings-ai-model',
                attributes: {
                  'value': _aiModel.value,
                  'placeholder': preset.defaultModel,
                  'list': 'ai-model-options',
                  'data-testid': 'settings-ai-model',
                  'aria-label': 'Model',
                  'autocomplete': 'off',
                  'spellcheck': 'false',
                },
                onInput: (value) => _aiModel.value = value,
              ),
              span([
                Component.text('Type a model ID, choose a suggestion, or fetch the live list from your provider.'),
              ], classes: 'field-hint'),
              if (_modelsStatus.value.isNotEmpty)
                p(
                  [Component.text(_modelsStatus.value)],
                  classes: 'field-hint ${_modelsError.value ? 'field-hint-warn' : 'field-hint-ok'}',
                  attributes: {'role': 'status', 'data-testid': 'settings-models-status'},
                ),
              if (_fetchedModels.value.isNotEmpty)
                select(
                  [
                    if (!_fetchedModels.value.contains(_aiModel.value))
                      option([Component.text('Choose a fetched model…')], value: '', selected: true),
                    for (final model in _fetchedModels.value)
                      option([Component.text(model)], value: model, selected: model == _aiModel.value),
                  ],
                  classes: 'input select-input',
                  id: 'settings-model-select',
                  attributes: {
                    'aria-label': 'Fetched models',
                    'data-testid': 'settings-model-select',
                  },
                  onChange: (values) {
                    if (values.isNotEmpty) _selectFetchedModel(values.first);
                  },
                ),
            ], classes: 'field'),
          ], classes: 'form-grid two'),
          Component.element(
            tag: 'datalist',
            id: 'ai-model-options',
            children: [
              for (final model in _modelOptions.value) Component.element(tag: 'option', attributes: {'value': model}),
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
                'value': _aiApiKey.value,
                'placeholder': preset.keyHint,
                'data-testid': 'settings-ai-key',
                'autocomplete': 'off',
                'spellcheck': 'false',
              },
              onInput: (value) => _aiApiKey.value = value,
            ),
            span(
              [
                Component.text(
                  preset.id == 'opencode-go'
                      ? '${preset.note} The key is stored only in this browser.'
                      : 'Stored only in this browser and never included in exports or share links. Requests go directly from your browser to ${preset.label}; the optional base URL lets you use a CORS proxy or gateway.',
                ),
              ],
              classes: 'field-hint',
              attributes: {'data-testid': 'settings-key-hint'},
            ),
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
            onClick: _controller.closeSettings,
          ),
          button(
            [const Icon('check', size: 15), Component.text('Save settings')],
            classes: 'btn btn-primary',
            attributes: {'type': 'button', 'data-testid': 'settings-save'},
            onClick: () {
              unawaited(_save());
            },
          ),
        ], classes: 'modal-actions'),
      ],
    );
  }

  Component _providerCard(AiProviderPreset provider) {
    final active = provider.id == _providerId.value;
    final icon = switch (provider.id) {
      'opencode-go' => 'terminal',
      'claude' => 'message',
      _ => 'sparkles',
    };
    return button(
      [
        span([const Icon('check', size: 13)], classes: 'provider-check'),
        span([Icon(icon, size: 18)], classes: 'provider-icon provider-icon-${provider.id}'),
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
