import '../../domain/entities/text_replacement_rule.dart';

String applyTextReplacementRules(
  String value,
  List<TextReplacementRule> rules,
) {
  var result = value;
  for (final rule in rules) {
    if (!rule.enabled || rule.pattern.trim().isEmpty) continue;
    result = _applyRule(result, rule);
  }
  return result;
}

String _applyRule(String value, TextReplacementRule rule) {
  if (!rule.isRegex) {
    final pattern = RegExp(
      RegExp.escape(rule.pattern),
      caseSensitive: rule.caseSensitive,
      multiLine: true,
    );
    return value.replaceAllMapped(
      pattern,
      (match) => _expandBackReferences(rule.replacement, match),
    );
  }

  try {
    final pattern = RegExp(
      rule.pattern,
      caseSensitive: rule.caseSensitive,
      multiLine: true,
    );
    return value.replaceAllMapped(
      pattern,
      (match) => _expandBackReferences(rule.replacement, match),
    );
  } on FormatException {
    return value;
  }
}

String _expandBackReferences(String replacement, Match match) {
  return replacement.replaceAllMapped(RegExp(r'\$(\d+)'), (token) {
    final index = int.tryParse(token.group(1) ?? '');
    if (index == null || index > match.groupCount) return token.group(0) ?? '';
    return match.group(index) ?? '';
  });
}
