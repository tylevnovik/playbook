import 'package:flutter_test/flutter_test.dart';
import 'package:playbook/core/utils/text_replacement_engine.dart';
import 'package:playbook/domain/entities/text_replacement_rule.dart';

void main() {
  test('applies plain text and regex replacements in order', () {
    final result = applyTextReplacementRules('Secret code 42', const [
      TextReplacementRule(
        id: 'plain',
        name: 'Plain',
        pattern: 'secret',
        replacement: 'public',
        isRegex: false,
        caseSensitive: false,
      ),
      TextReplacementRule(
        id: 'regex',
        name: 'Regex',
        pattern: r'code (\d+)',
        replacement: r'cipher $1',
      ),
    ]);

    expect(result, 'public cipher 42');
  });

  test('skips disabled and invalid regex rules', () {
    final result = applyTextReplacementRules('keep this', const [
      TextReplacementRule(
        id: 'disabled',
        name: 'Disabled',
        pattern: 'keep',
        replacement: 'drop',
        enabled: false,
      ),
      TextReplacementRule(
        id: 'invalid',
        name: 'Invalid',
        pattern: '(',
        replacement: 'drop',
      ),
    ]);

    expect(result, 'keep this');
  });
}
