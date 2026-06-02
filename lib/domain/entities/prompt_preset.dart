import 'dart:convert';

import 'package:equatable/equatable.dart';

class PromptPreset extends Equatable {
  final String id;
  final String name;
  final String description;
  final String contextTemplate;
  final String instructTemplate;
  final String systemPrompt;
  final String exampleSeparator;
  final List<String> stopStrings;
  final Map<String, String> macros;
  final bool isBuiltIn;

  const PromptPreset({
    required this.id,
    required this.name,
    this.description = '',
    required this.contextTemplate,
    required this.instructTemplate,
    this.systemPrompt = '',
    this.exampleSeparator = '<START>',
    this.stopStrings = const [],
    this.macros = const {},
    this.isBuiltIn = false,
  });

  PromptPreset copyWith({
    String? id,
    String? name,
    String? description,
    String? contextTemplate,
    String? instructTemplate,
    String? systemPrompt,
    String? exampleSeparator,
    List<String>? stopStrings,
    Map<String, String>? macros,
    bool? isBuiltIn,
  }) {
    return PromptPreset(
      id: id ?? this.id,
      name: name ?? this.name,
      description: description ?? this.description,
      contextTemplate: contextTemplate ?? this.contextTemplate,
      instructTemplate: instructTemplate ?? this.instructTemplate,
      systemPrompt: systemPrompt ?? this.systemPrompt,
      exampleSeparator: exampleSeparator ?? this.exampleSeparator,
      stopStrings: stopStrings ?? this.stopStrings,
      macros: macros ?? this.macros,
      isBuiltIn: isBuiltIn ?? this.isBuiltIn,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'description': description,
      'context_template': contextTemplate,
      'instruct_template': instructTemplate,
      'system_prompt': systemPrompt,
      'example_separator': exampleSeparator,
      'stop_strings': stopStrings,
      'macros': macros,
      'is_built_in': isBuiltIn,
    };
  }

  String toPrettyJson() {
    return const JsonEncoder.withIndent('  ').convert({
      'type': 'playbook_prompt_preset',
      'version': 1,
      'preset': toJson(),
    });
  }

  static PromptPreset fromJson(Map<String, dynamic> json) {
    final source = json['preset'] is Map
        ? Map<String, dynamic>.from(json['preset'] as Map)
        : json;

    return PromptPreset(
      id:
          source['id'] as String? ??
          'preset_${DateTime.now().millisecondsSinceEpoch}',
      name: source['name'] as String? ?? 'Prompt Preset',
      description: source['description'] as String? ?? '',
      contextTemplate:
          source['context_template'] as String? ??
          source['contextTemplate'] as String? ??
          defaultContextTemplate,
      instructTemplate:
          source['instruct_template'] as String? ??
          source['instructTemplate'] as String? ??
          defaultInstructTemplate,
      systemPrompt:
          source['system_prompt'] as String? ??
          source['systemPrompt'] as String? ??
          '',
      exampleSeparator:
          source['example_separator'] as String? ??
          source['exampleSeparator'] as String? ??
          '<START>',
      stopStrings: _readStringList(source['stop_strings'] ?? source['stop']),
      macros: _readStringMap(source['macros']),
      isBuiltIn: source['is_built_in'] as bool? ?? false,
    );
  }

  static PromptPreset fromJsonString(String jsonContent) {
    final decoded = jsonDecode(jsonContent);
    if (decoded is! Map) {
      throw const FormatException('Prompt preset JSON must be an object');
    }
    return fromJson(Map<String, dynamic>.from(decoded));
  }

  static List<PromptPreset> builtInPresets() {
    return const [
      PromptPreset(
        id: defaultPresetId,
        name: 'Playbook Roleplay',
        description:
            'Default Playbook prompt with DM narration, speaker labels, story states, and world-book recall.',
        contextTemplate: defaultContextTemplate,
        instructTemplate: defaultInstructTemplate,
        systemPrompt: '',
        exampleSeparator: '<START>',
        stopStrings: [],
        macros: {},
        isBuiltIn: true,
      ),
      PromptPreset(
        id: chatMlPresetId,
        name: 'ChatML Roleplay',
        description:
            'A compact preset inspired by ChatML-style roleplay control while keeping Playbook speaker labels.',
        contextTemplate: chatMlContextTemplate,
        instructTemplate: defaultInstructTemplate,
        systemPrompt: '',
        exampleSeparator: '<START>',
        stopStrings: ['<|im_end|>'],
        macros: {},
        isBuiltIn: true,
      ),
    ];
  }

  static const String defaultPresetId = 'playbook_default';
  static const String chatMlPresetId = 'playbook_chatml';

  static const String defaultInstructTemplate = '[{speaker}]: {message}';

  static const String defaultContextTemplate = '''
{base_system_prompt}

{preset_system_prompt}

{character_section}

{character_instructions_section}

## Critical Multi-Character / DM Rules
1. When generating a response, you can output dialogue/actions for characters, or scene narration as [DM].
2. Every block of content you output MUST start with a speaker label in brackets at the beginning of a line:
   - Use `[DM]: narration` for environment/scene description or action outcome.
   - Use `[Character Name]: content` for character dialogue and actions.
3. Not all characters must speak in every turn. Only generate output for characters who have something meaningful to say or react to in this context.
4. The user is named {user}. The user can also roleplay/speak as characters or as [DM]. Pay attention to who is speaking based on their `[Name]:` prefix in the history.
5. Do not include meta-commentary unless the user explicitly asks for explanation.

The user's description/role is: {user_description}
''';

  static const String chatMlContextTemplate = '''
You are operating inside a roleplay chat context. Treat each Playbook prompt section as canonical context and produce only the assistant turn.

{preset_system_prompt}

{character_section}

{character_instructions_section}

## Output Contract
- Write as [DM] for narration or [Character Name] for character dialogue/action.
- Preserve established story state, world-book facts, and the user's latest intent.
- User name: {user}
- User role: {user_description}
''';

  static List<String> _readStringList(Object? value) {
    if (value is List) {
      return value
          .whereType<String>()
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    if (value is String && value.trim().isNotEmpty) {
      return value
          .split('\n')
          .expand((line) => line.split(','))
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList();
    }
    return const [];
  }

  static Map<String, String> _readStringMap(Object? value) {
    if (value is! Map) return const {};
    return value.map(
      (key, val) => MapEntry(key.toString(), val?.toString() ?? ''),
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    description,
    contextTemplate,
    instructTemplate,
    systemPrompt,
    exampleSeparator,
    stopStrings,
    macros,
    isBuiltIn,
  ];
}
