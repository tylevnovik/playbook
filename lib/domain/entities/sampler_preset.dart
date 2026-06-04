import 'package:equatable/equatable.dart';

import 'llm_config.dart';

class SamplerPreset extends Equatable {
  final String id;
  final String name;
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
  final bool isBuiltIn;

  const SamplerPreset({
    required this.id,
    required this.name,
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
    this.isBuiltIn = false,
  });

  SamplerPreset copyWith({
    String? id,
    String? name,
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
    bool? isBuiltIn,
  }) {
    return SamplerPreset(
      id: id ?? this.id,
      name: name ?? this.name,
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
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  LlmProviderProfile applyToProfile(LlmProviderProfile profile) {
    return LlmProviderProfile(
      id: profile.id,
      name: profile.name,
      providerType: profile.providerType,
      apiKey: profile.apiKey,
      baseUrl: profile.baseUrl,
      model: profile.model,
      contextWindow: profile.contextWindow,
      maxTokens: profile.maxTokens,
      isBuiltIn: profile.isBuiltIn,
      temperature: temperature,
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
    );
  }

  static SamplerPreset fromProfile(
    LlmProviderProfile profile, {
    required String id,
    required String name,
  }) {
    return SamplerPreset(
      id: id,
      name: name,
      temperature: profile.temperature,
      topP: profile.topP,
      topK: profile.topK,
      minP: profile.minP,
      frequencyPenalty: profile.frequencyPenalty,
      presencePenalty: profile.presencePenalty,
      repetitionPenalty: profile.repetitionPenalty,
      seed: profile.seed,
      logitBias: profile.logitBias,
      logprobs: profile.logprobs,
      topLogprobs: profile.topLogprobs,
      reasoningEffort: profile.reasoningEffort,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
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
      'is_built_in': isBuiltIn,
    };
  }

  static SamplerPreset fromJson(Map<String, dynamic> json) {
    return SamplerPreset(
      id:
          json['id'] as String? ??
          'sampler_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? 'Sampler Preset',
      temperature: _readDouble(json['temperature']),
      topP: _readDouble(json['top_p'] ?? json['topP']),
      topK: _readInt(json['top_k'] ?? json['topK']),
      minP: _readDouble(json['min_p'] ?? json['minP']),
      frequencyPenalty: _readDouble(
        json['frequency_penalty'] ?? json['frequencyPenalty'],
      ),
      presencePenalty: _readDouble(
        json['presence_penalty'] ?? json['presencePenalty'],
      ),
      repetitionPenalty: _readDouble(
        json['repetition_penalty'] ?? json['repetitionPenalty'],
      ),
      seed: _readInt(json['seed']),
      logitBias: _readLogitBias(json['logit_bias'] ?? json['logitBias']),
      logprobs: _readBool(json['logprobs']),
      topLogprobs: _readInt(json['top_logprobs'] ?? json['topLogprobs']),
      reasoningEffort: _readReasoningEffort(
        json['reasoning_effort'] ?? json['reasoningEffort'],
      ),
      isBuiltIn: json['is_built_in'] as bool? ?? false,
    );
  }

  static List<SamplerPreset> builtInPresets() {
    return const [
      SamplerPreset(
        id: providerDefaultsPresetId,
        name: 'Provider Defaults',
        isBuiltIn: true,
      ),
      SamplerPreset(
        id: focusedPresetId,
        name: 'Focused',
        temperature: 0.4,
        topP: 0.85,
        frequencyPenalty: 0.1,
        presencePenalty: 0.0,
        isBuiltIn: true,
      ),
      SamplerPreset(
        id: creativePresetId,
        name: 'Creative',
        temperature: 1.0,
        topP: 0.95,
        frequencyPenalty: 0.0,
        presencePenalty: 0.2,
        isBuiltIn: true,
      ),
    ];
  }

  static const providerDefaultsPresetId = 'sampler_provider_defaults';
  static const focusedPresetId = 'sampler_focused';
  static const creativePresetId = 'sampler_creative';

  @override
  List<Object?> get props => [
    id,
    name,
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
    isBuiltIn,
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

Map<String, double> _readLogitBias(Object? value) {
  if (value is! Map) return const {};
  return {
    for (final entry in value.entries)
      if (_readDouble(entry.value) != null)
        entry.key.toString(): _readDouble(entry.value)!,
  };
}
