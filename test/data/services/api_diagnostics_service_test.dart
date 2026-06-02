import 'package:flutter_test/flutter_test.dart';

import 'package:playbook/data/services/api_diagnostics_service.dart';
import 'package:playbook/domain/entities/llm_config.dart';

void main() {
  test('parses OpenRouter style model catalog metadata', () {
    final entries = ApiDiagnosticsService.parseModelCatalogForProvider(
      LlmProviderType.openai,
      {
        'data': [
          {
            'id': 'openai/gpt-4.1',
            'name': 'GPT-4.1',
            'context_length': 1048576,
            'owned_by': 'openai',
            'pricing': {'prompt': '0.000002', 'completion': '0.000008'},
          },
          {
            'id': 'meta-llama/llama-3.1-70b',
            'contextWindow': '131072',
            'provider_name': 'Meta',
            'pricing': {'input': 0.00000035, 'output': 0.0000004},
          },
        ],
      },
    );

    expect(entries, hasLength(2));
    expect(entries.first.id, 'openai/gpt-4.1');
    expect(entries.first.displayName, 'GPT-4.1');
    expect(entries.first.contextWindow, 1048576);
    expect(entries.first.promptPricePerMillion, 2);
    expect(entries.first.completionPricePerMillion, 8);
    expect(entries.first.providerName, 'openai');
    expect(entries.last.contextWindow, 131072);
    expect(entries.last.promptPricePerMillion, closeTo(0.35, 0.0001));
    expect(entries.last.completionPricePerMillion, closeTo(0.4, 0.0001));
  });

  test('parses Gemini model catalog and filters non generation models', () {
    final entries = ApiDiagnosticsService.parseModelCatalogForProvider(
      LlmProviderType.gemini,
      {
        'models': [
          {
            'name': 'models/gemini-2.5-flash',
            'baseModelId': 'gemini-2.5-flash',
            'displayName': 'Gemini 2.5 Flash',
            'inputTokenLimit': 1048576,
            'supportedGenerationMethods': ['generateContent'],
          },
          {
            'name': 'models/embedding-001',
            'supportedGenerationMethods': ['embedContent'],
          },
        ],
      },
    );

    expect(entries, hasLength(1));
    expect(entries.single.id, 'gemini-2.5-flash');
    expect(entries.single.displayName, 'Gemini 2.5 Flash');
    expect(entries.single.contextWindow, 1048576);
  });
}
