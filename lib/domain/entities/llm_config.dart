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
  final double? frequencyPenalty;
  final double? presencePenalty;
  final int? seed;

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
    this.frequencyPenalty,
    this.presencePenalty,
    this.seed,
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
    double? frequencyPenalty,
    double? presencePenalty,
    int? seed,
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
      frequencyPenalty: frequencyPenalty ?? this.frequencyPenalty,
      presencePenalty: presencePenalty ?? this.presencePenalty,
      seed: seed ?? this.seed,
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
    frequencyPenalty,
    presencePenalty,
    seed,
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
  final double? topP;
  final int? topK;
  final double? frequencyPenalty;
  final double? presencePenalty;
  final int? seed;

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
    this.topP,
    this.topK,
    this.frequencyPenalty,
    this.presencePenalty,
    this.seed,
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
      topP: topP,
      topK: topK,
      frequencyPenalty: frequencyPenalty,
      presencePenalty: presencePenalty,
      seed: seed,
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
    double? topP,
    int? topK,
    double? frequencyPenalty,
    double? presencePenalty,
    int? seed,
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
      topP: topP ?? this.topP,
      topK: topK ?? this.topK,
      frequencyPenalty: frequencyPenalty ?? this.frequencyPenalty,
      presencePenalty: presencePenalty ?? this.presencePenalty,
      seed: seed ?? this.seed,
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
      'top_p': topP,
      'top_k': topK,
      'frequency_penalty': frequencyPenalty,
      'presence_penalty': presencePenalty,
      'seed': seed,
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
      topP: _readDouble(json['top_p']),
      topK: _readInt(json['top_k']),
      frequencyPenalty: _readDouble(json['frequency_penalty']),
      presencePenalty: _readDouble(json['presence_penalty']),
      seed: _readInt(json['seed']),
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
    topP,
    topK,
    frequencyPenalty,
    presencePenalty,
    seed,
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
