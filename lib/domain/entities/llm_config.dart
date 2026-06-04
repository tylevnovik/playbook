import 'package:equatable/equatable.dart';

enum LlmProviderType { openai, anthropic, gemini, mimo, tokenPlan, deepseek }

class LlmConfig extends Equatable {
  final String? providerId;
  final String? providerName;
  final LlmProviderType providerType;
  final String apiKey;
  final String? baseUrl;
  final String model;
  final double temperature;
  final int maxTokens;
  final int contextWindow;
  final List<String> stopStrings;
  final double? topP;
  final int? topK;
  final double? minP;
  final double? frequencyPenalty;
  final double? presencePenalty;
  final double? repetitionPenalty;
  final int? seed;
  final Map<String, double> logitBias;
  final bool? logprobs;
  final int? topLogprobs;
  final String? reasoningEffort;
  final String? toolChoice;
  final bool? parallelToolCalls;
  final String? toolsJson;

  const LlmConfig({
    this.providerId,
    this.providerName,
    required this.providerType,
    required this.apiKey,
    this.baseUrl,
    required this.model,
    this.temperature = 0.7,
    this.maxTokens = 1000,
    this.contextWindow = 8000,
    this.stopStrings = const [],
    this.topP,
    this.topK,
    this.minP,
    this.frequencyPenalty,
    this.presencePenalty,
    this.repetitionPenalty,
    this.seed,
    this.logitBias = const {},
    this.logprobs,
    this.topLogprobs,
    this.reasoningEffort,
    this.toolChoice,
    this.parallelToolCalls,
    this.toolsJson,
  });

  LlmConfig copyWith({
    String? providerId,
    String? providerName,
    LlmProviderType? providerType,
    String? apiKey,
    String? baseUrl,
    String? model,
    double? temperature,
    int? maxTokens,
    int? contextWindow,
    List<String>? stopStrings,
    double? topP,
    int? topK,
    double? minP,
    double? frequencyPenalty,
    double? presencePenalty,
    double? repetitionPenalty,
    int? seed,
    Map<String, double>? logitBias,
    bool? logprobs,
    int? topLogprobs,
    String? reasoningEffort,
    String? toolChoice,
    bool? parallelToolCalls,
    String? toolsJson,
  }) {
    return LlmConfig(
      providerId: providerId ?? this.providerId,
      providerName: providerName ?? this.providerName,
      providerType: providerType ?? this.providerType,
      apiKey: apiKey ?? this.apiKey,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      temperature: temperature ?? this.temperature,
      maxTokens: maxTokens ?? this.maxTokens,
      contextWindow: contextWindow ?? this.contextWindow,
      stopStrings: stopStrings ?? this.stopStrings,
      topP: topP ?? this.topP,
      topK: topK ?? this.topK,
      minP: minP ?? this.minP,
      frequencyPenalty: frequencyPenalty ?? this.frequencyPenalty,
      presencePenalty: presencePenalty ?? this.presencePenalty,
      repetitionPenalty: repetitionPenalty ?? this.repetitionPenalty,
      seed: seed ?? this.seed,
      logitBias: logitBias ?? this.logitBias,
      logprobs: logprobs ?? this.logprobs,
      topLogprobs: topLogprobs ?? this.topLogprobs,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
      toolChoice: toolChoice ?? this.toolChoice,
      parallelToolCalls: parallelToolCalls ?? this.parallelToolCalls,
      toolsJson: toolsJson ?? this.toolsJson,
    );
  }

  @override
  List<Object?> get props => [
    providerId,
    providerName,
    providerType,
    apiKey,
    baseUrl,
    model,
    temperature,
    maxTokens,
    contextWindow,
    stopStrings,
    topP,
    topK,
    minP,
    frequencyPenalty,
    presencePenalty,
    repetitionPenalty,
    seed,
    logitBias,
    logprobs,
    topLogprobs,
    reasoningEffort,
    toolChoice,
    parallelToolCalls,
    toolsJson,
  ];
}

class LlmProviderProfile extends Equatable {
  final String id;
  final String name;
  final LlmProviderType providerType;
  final String apiKey;
  final String baseUrl;
  final String model;
  final int contextWindow;
  final int maxTokens;
  final bool isBuiltIn;
  final double? temperature;
  final double? topP;
  final int? topK;
  final double? minP;
  final double? frequencyPenalty;
  final double? presencePenalty;
  final double? repetitionPenalty;
  final int? seed;
  final Map<String, double> logitBias;
  final bool? logprobs;
  final int? topLogprobs;
  final String? reasoningEffort;
  final String? toolChoice;
  final bool? parallelToolCalls;
  final String? toolsJson;

  const LlmProviderProfile({
    required this.id,
    required this.name,
    required this.providerType,
    required this.apiKey,
    required this.baseUrl,
    required this.model,
    required this.contextWindow,
    required this.maxTokens,
    this.isBuiltIn = false,
    this.temperature,
    this.topP,
    this.topK,
    this.minP,
    this.frequencyPenalty,
    this.presencePenalty,
    this.repetitionPenalty,
    this.seed,
    this.logitBias = const {},
    this.logprobs,
    this.topLogprobs,
    this.reasoningEffort,
    this.toolChoice,
    this.parallelToolCalls,
    this.toolsJson,
  });

  LlmConfig toConfig() {
    return LlmConfig(
      providerId: id,
      providerName: name,
      providerType: providerType,
      apiKey: apiKey,
      baseUrl: baseUrl,
      model: model,
      contextWindow: contextWindow,
      maxTokens: maxTokens,
      temperature: temperature ?? 0.7,
      topP: topP,
      topK: topK,
      minP: minP,
      frequencyPenalty: frequencyPenalty,
      presencePenalty: presencePenalty,
      repetitionPenalty: repetitionPenalty,
      seed: seed,
      logitBias: logitBias,
      logprobs: logprobs,
      topLogprobs: topLogprobs,
      reasoningEffort: reasoningEffort,
      toolChoice: toolChoice,
      parallelToolCalls: parallelToolCalls,
      toolsJson: toolsJson,
    );
  }

  LlmProviderProfile copyWith({
    String? id,
    String? name,
    LlmProviderType? providerType,
    String? apiKey,
    String? baseUrl,
    String? model,
    int? contextWindow,
    int? maxTokens,
    bool? isBuiltIn,
    double? temperature,
    double? topP,
    int? topK,
    double? minP,
    double? frequencyPenalty,
    double? presencePenalty,
    double? repetitionPenalty,
    int? seed,
    Map<String, double>? logitBias,
    bool? logprobs,
    int? topLogprobs,
    String? reasoningEffort,
    String? toolChoice,
    bool? parallelToolCalls,
    String? toolsJson,
  }) {
    return LlmProviderProfile(
      id: id ?? this.id,
      name: name ?? this.name,
      providerType: providerType ?? this.providerType,
      apiKey: apiKey ?? this.apiKey,
      baseUrl: baseUrl ?? this.baseUrl,
      model: model ?? this.model,
      contextWindow: contextWindow ?? this.contextWindow,
      maxTokens: maxTokens ?? this.maxTokens,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
      temperature: temperature ?? this.temperature,
      topP: topP ?? this.topP,
      topK: topK ?? this.topK,
      minP: minP ?? this.minP,
      frequencyPenalty: frequencyPenalty ?? this.frequencyPenalty,
      presencePenalty: presencePenalty ?? this.presencePenalty,
      repetitionPenalty: repetitionPenalty ?? this.repetitionPenalty,
      seed: seed ?? this.seed,
      logitBias: logitBias ?? this.logitBias,
      logprobs: logprobs ?? this.logprobs,
      topLogprobs: topLogprobs ?? this.topLogprobs,
      reasoningEffort: reasoningEffort ?? this.reasoningEffort,
      toolChoice: toolChoice ?? this.toolChoice,
      parallelToolCalls: parallelToolCalls ?? this.parallelToolCalls,
      toolsJson: toolsJson ?? this.toolsJson,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'provider_type': providerType.name,
      'api_key': apiKey,
      'base_url': baseUrl,
      'model': model,
      'context_window': contextWindow,
      'max_tokens': maxTokens,
      'is_built_in': isBuiltIn,
      'temperature': temperature,
      'top_p': topP,
      'top_k': topK,
      'min_p': minP,
      'frequency_penalty': frequencyPenalty,
      'presence_penalty': presencePenalty,
      'repetition_penalty': repetitionPenalty,
      'seed': seed,
      'logit_bias': logitBias,
      'logprobs': logprobs,
      'top_logprobs': topLogprobs,
      'reasoning_effort': reasoningEffort,
      'tool_choice': toolChoice,
      'parallel_tool_calls': parallelToolCalls,
      'tools_json': toolsJson,
    };
  }

  static LlmProviderProfile fromJson(Map<String, dynamic> json) {
    final typeName = json['provider_type'] as String? ?? 'openai';
    final type = LlmProviderType.values.firstWhere(
      (item) => item.name == typeName,
      orElse: () => LlmProviderType.openai,
    );

    return LlmProviderProfile(
      id: json['id'] as String,
      name: json['name'] as String? ?? 'Provider',
      providerType: type,
      apiKey: json['api_key'] as String? ?? '',
      baseUrl: json['base_url'] as String? ?? '',
      model: json['model'] as String? ?? '',
      contextWindow: json['context_window'] as int? ?? 8000,
      maxTokens: json['max_tokens'] as int? ?? 1000,
      isBuiltIn: json['is_built_in'] as bool? ?? false,
      temperature: _readDouble(json['temperature']),
      topP: _readDouble(json['top_p']),
      topK: _readInt(json['top_k']),
      minP: _readDouble(json['min_p']),
      frequencyPenalty: _readDouble(json['frequency_penalty']),
      presencePenalty: _readDouble(json['presence_penalty']),
      repetitionPenalty: _readDouble(json['repetition_penalty']),
      seed: _readInt(json['seed']),
      logitBias: _readLogitBias(json['logit_bias']),
      logprobs: _readBool(json['logprobs']),
      topLogprobs: _readInt(json['top_logprobs']),
      reasoningEffort: _readReasoningEffort(json['reasoning_effort']),
      toolChoice: _readToolChoice(json['tool_choice']),
      parallelToolCalls: _readBool(json['parallel_tool_calls']),
      toolsJson: _readString(json['tools_json']),
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    providerType,
    apiKey,
    baseUrl,
    model,
    contextWindow,
    maxTokens,
    isBuiltIn,
    temperature,
    topP,
    topK,
    minP,
    frequencyPenalty,
    presencePenalty,
    repetitionPenalty,
    seed,
    logitBias,
    logprobs,
    topLogprobs,
    reasoningEffort,
    toolChoice,
    parallelToolCalls,
    toolsJson,
  ];
}

double? _readDouble(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}

int? _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

bool? _readBool(Object? value) {
  if (value is bool) return value;
  if (value is num) return value != 0;
  if (value is String) {
    final normalized = value.toLowerCase().trim();
    if (['true', '1', 'yes', 'on'].contains(normalized)) return true;
    if (['false', '0', 'no', 'off'].contains(normalized)) return false;
  }
  return null;
}

String? _readReasoningEffort(Object? value) {
  if (value is! String) return null;
  final normalized = value.toLowerCase().trim();
  if (['minimal', 'low', 'medium', 'high'].contains(normalized)) {
    return normalized;
  }
  return null;
}

String? _readToolChoice(Object? value) {
  if (value is! String) return null;
  final normalized = value.toLowerCase().trim();
  if (['auto', 'none', 'required'].contains(normalized)) {
    return normalized;
  }
  return null;
}

String? _readString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

Map<String, double> _readLogitBias(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (_readDouble(entry.value) != null)
        entry.key.toString(): _readDouble(entry.value)!,
  };
}
