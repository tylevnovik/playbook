import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/domain/entities/llm_config.dart';
import 'package:playbook/domain/entities/sampler_preset.dart';

void main() {
  test('provider defaults sampler clears profile sampler controls', () {
    const profile = LlmProviderProfile(
      id: 'profile',
      name: 'Profile',
      providerType: LlmProviderType.openai,
      apiKey: 'key',
      baseUrl: 'https://example.test/v1',
      model: 'model',
      contextWindow: 8000,
      maxTokens: 1000,
      temperature: 0.9,
      topP: 0.95,
      topK: 50,
      minP: 0.05,
      repetitionPenalty: 1.1,
      logitBias: {'42': -2},
      logprobs: true,
      topLogprobs: 5,
      reasoningEffort: 'medium',
    );

    final updated = SamplerPreset.builtInPresets()
        .firstWhere(
          (preset) => preset.id == SamplerPreset.providerDefaultsPresetId,
        )
        .applyToProfile(profile);

    expect(updated.temperature, isNull);
    expect(updated.topP, isNull);
    expect(updated.topK, isNull);
    expect(updated.minP, isNull);
    expect(updated.repetitionPenalty, isNull);
    expect(updated.logitBias, isEmpty);
    expect(updated.logprobs, isNull);
    expect(updated.topLogprobs, isNull);
    expect(updated.reasoningEffort, isNull);
    expect(updated.model, profile.model);
  });
}
