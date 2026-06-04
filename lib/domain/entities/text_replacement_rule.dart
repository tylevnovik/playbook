import 'package:equatable/equatable.dart';

class TextReplacementRule extends Equatable {
  final String id;
  final String name;
  final String pattern;
  final String replacement;
  final bool isRegex;
  final bool caseSensitive;
  final bool enabled;
  final bool isBuiltIn;

  const TextReplacementRule({
    required this.id,
    required this.name,
    required this.pattern,
    required this.replacement,
    this.isRegex = true,
    this.caseSensitive = false,
    this.enabled = true,
    this.isBuiltIn = false,
  });

  TextReplacementRule copyWith({
    String? id,
    String? name,
    String? pattern,
    String? replacement,
    bool? isRegex,
    bool? caseSensitive,
    bool? enabled,
    bool? isBuiltIn,
  }) {
    return TextReplacementRule(
      id: id ?? this.id,
      name: name ?? this.name,
      pattern: pattern ?? this.pattern,
      replacement: replacement ?? this.replacement,
      isRegex: isRegex ?? this.isRegex,
      caseSensitive: caseSensitive ?? this.caseSensitive,
      enabled: enabled ?? this.enabled,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'pattern': pattern,
      'replacement': replacement,
      'is_regex': isRegex,
      'case_sensitive': caseSensitive,
      'enabled': enabled,
      'is_built_in': isBuiltIn,
    };
  }

  static TextReplacementRule fromJson(Map<String, dynamic> json) {
    return TextReplacementRule(
      id:
          json['id'] as String? ??
          'replacement_${DateTime.now().millisecondsSinceEpoch}',
      name: json['name'] as String? ?? 'Text Replacement',
      pattern: json['pattern'] as String? ?? '',
      replacement: json['replacement'] as String? ?? '',
      isRegex: json['is_regex'] as bool? ?? json['isRegex'] as bool? ?? true,
      caseSensitive:
          json['case_sensitive'] as bool? ??
          json['caseSensitive'] as bool? ??
          false,
      enabled: json['enabled'] as bool? ?? true,
      isBuiltIn: json['is_built_in'] as bool? ?? false,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    pattern,
    replacement,
    isRegex,
    caseSensitive,
    enabled,
    isBuiltIn,
  ];
}
