enum AiProtocol { openaiChat, anthropicMessages, opencodeGoProxy }

class AiProviderPreset {
  const AiProviderPreset({
    required this.id,
    required this.label,
    required this.tagline,
    required this.description,
    required this.baseUrl,
    required this.defaultModel,
    required this.models,
    required this.protocol,
    required this.keyHint,
    required this.consoleLabel,
    this.baseUrlEditable = true,
    this.note = '',
  });

  final String id;
  final String label;
  final String tagline;
  final String description;
  final String baseUrl;
  final String defaultModel;
  final List<String> models;
  final AiProtocol protocol;
  final String keyHint;
  final String consoleLabel;
  final bool baseUrlEditable;
  final String note;
}

const aiProviders = <AiProviderPreset>[
  AiProviderPreset(
    id: 'opencode-go',
    label: 'OpenCode Go',
    tagline: 'One subscription, many open models',
    description:
        'Use an OpenCode Go or Go Plus API key from the OpenCode Console. Requests are relayed by this site\'s serverless proxy so the required session header can be attached.',
    baseUrl: 'https://opencode.ai/inference/go/openai/v1',
    defaultModel: 'gpt-6-luna',
    models: [
      'gpt-6-luna',
      'gpt-5.6-luna',
      'gemini-4-argon',
      'claude-haiku-5-5',
      'grok-4.7',
      'qwen3.8-max',
      'glm-5.3',
      'kimi-k3.1-pro',
      'deepseek-v4-pro',
      'deepseek-v4.1-flash',
      'minimax-m3',
    ],
    protocol: AiProtocol.opencodeGoProxy,
    keyHint: 'oc_… (OpenCode Console API key)',
    consoleLabel: 'OpenCode Console',
    baseUrlEditable: false,
    note:
        'The built-in proxy at /api/ai/opencode-go adds the x-opencode-session header OpenCode Go requires. Your key is forwarded per request and never stored on the server.',
  ),
  AiProviderPreset(
    id: 'chatgpt',
    label: 'ChatGPT',
    tagline: 'OpenAI API · GPT models',
    description:
        'Connect an OpenAI API key to use GPT models with the full project in context. ChatGPT subscriptions do not include API access; create a key in the OpenAI platform.',
    baseUrl: 'https://api.openai.com/v1',
    defaultModel: 'gpt-6.3-astra',
    models: ['gpt-6.3-astra', 'gpt-6.2-sol', 'gpt-6.1-terra', 'gpt-6-luna', 'gpt-5.2'],
    protocol: AiProtocol.openaiChat,
    keyHint: 'sk-… (OpenAI API key)',
    consoleLabel: 'OpenAI platform',
  ),
  AiProviderPreset(
    id: 'claude',
    label: 'Claude',
    tagline: 'Anthropic API · Claude models',
    description:
        'Connect an Anthropic API key to use Claude through the Messages API. Requests are sent directly from your browser to Anthropic with the direct-browser header.',
    baseUrl: 'https://api.anthropic.com/v1',
    defaultModel: 'claude-sonnet-5-6',
    models: ['claude-sonnet-5-6', 'claude-opus-5-6', 'claude-fable-5-2', 'claude-haiku-5-5', 'claude-opus-4-8'],
    protocol: AiProtocol.anthropicMessages,
    keyHint: 'sk-ant-… (Anthropic API key)',
    consoleLabel: 'Anthropic Console',
  ),
];

AiProviderPreset aiProviderById(String? id) {
  for (final provider in aiProviders) {
    if (provider.id == id) return provider;
  }
  return aiProviders[1];
}

String inferAiProviderId(String? baseUrl) {
  final url = (baseUrl ?? '').toLowerCase();
  if (url.contains('opencode.ai')) return 'opencode-go';
  if (url.contains('anthropic.com')) return 'claude';
  return 'chatgpt';
}
