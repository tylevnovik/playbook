import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/core/utils/token_estimator.dart';

void main() {
  test('keeps the legacy general estimate as the default', () {
    expect(TokenEstimator.estimate('abcd中文'), 3);
  });

  test('selects tokenizer profiles from provider and model names', () {
    expect(
      TokenEstimator.profileFor(providerType: 'openai', model: 'gpt-4.1'),
      TokenizerProfile.openAi,
    );
    expect(
      TokenEstimator.profileFor(providerType: 'anthropic', model: 'claude'),
      TokenizerProfile.anthropic,
    );
    expect(
      TokenEstimator.profileFor(providerType: 'gemini', model: 'flash'),
      TokenizerProfile.gemini,
    );
    expect(
      TokenEstimator.profileFor(
        providerType: 'openaiCompatible',
        model: 'llama-3',
      ),
      TokenizerProfile.llama,
    );
    expect(
      TokenEstimator.profileFor(
        providerType: 'deepseek',
        model: 'deepseek-chat',
      ),
      TokenizerProfile.cjkDense,
    );
  });

  test('returns comparable estimates across tokenizer profiles', () {
    final estimates = TokenEstimator.compareProfiles([
      'A long corridor with stained glass.',
      '角色低声说：线索还没有结束。',
    ]);

    expect(estimates, hasLength(5));
    expect(
      estimates.map((estimate) => estimate.profile),
      contains(TokenizerProfile.openAi),
    );
    expect(estimates.every((estimate) => estimate.tokens > 0), isTrue);
    expect(
      estimates.map((estimate) => estimate.tokens).toSet().length,
      greaterThan(1),
    );
  });
}
