enum TokenizerProfile { general, openAi, anthropic, gemini, llama, cjkDense }

class TokenEstimate {
  final TokenizerProfile profile;
  final String label;
  final int tokens;

  const TokenEstimate({
    required this.profile,
    required this.label,
    required this.tokens,
  });
}

class TokenEstimator {
  /// Rough estimation: ~4 chars per token for English; CJK density varies by tokenizer.
  static int estimate(
    String text, {
    TokenizerProfile profile = TokenizerProfile.general,
  }) {
    final counts = _countCharacterClasses(text);
    final ratio = _ratioForProfile(profile);
    return (counts.asciiChars / ratio.asciiCharsPerToken).ceil() +
        (counts.cjkChars * ratio.cjkTokensPerChar).ceil();
  }

  static int estimateMessages(
    Iterable<String> messages, {
    TokenizerProfile profile = TokenizerProfile.general,
  }) {
    return messages.fold<int>(
      0,
      (sum, content) => sum + estimate(content, profile: profile),
    );
  }

  static TokenizerProfile profileFor({
    required String providerType,
    required String model,
  }) {
    final provider = providerType.toLowerCase();
    final normalizedModel = model.toLowerCase();
    if (provider.contains('anthropic') || normalizedModel.contains('claude')) {
      return TokenizerProfile.anthropic;
    }
    if (provider.contains('gemini') || normalizedModel.contains('gemini')) {
      return TokenizerProfile.gemini;
    }
    if (provider.contains('deepseek') ||
        provider.contains('mimo') ||
        provider.contains('tokenplan') ||
        provider.contains('token_plan') ||
        normalizedModel.contains('deepseek') ||
        normalizedModel.contains('qwen') ||
        normalizedModel.contains('mimo')) {
      return TokenizerProfile.cjkDense;
    }
    if (normalizedModel.contains('llama') ||
        normalizedModel.contains('mistral') ||
        normalizedModel.contains('mixtral') ||
        normalizedModel.contains('yi-') ||
        normalizedModel.contains('kobold')) {
      return TokenizerProfile.llama;
    }
    if (provider.contains('openai') ||
        normalizedModel.contains('gpt') ||
        normalizedModel.contains('o3') ||
        normalizedModel.contains('o4')) {
      return TokenizerProfile.openAi;
    }
    return TokenizerProfile.general;
  }

  static List<TokenEstimate> compareProfiles(Iterable<String> messages) {
    const profiles = [
      TokenizerProfile.openAi,
      TokenizerProfile.anthropic,
      TokenizerProfile.gemini,
      TokenizerProfile.llama,
      TokenizerProfile.cjkDense,
    ];
    return profiles
        .map(
          (profile) => TokenEstimate(
            profile: profile,
            label: labelForProfile(profile),
            tokens: estimateMessages(messages, profile: profile),
          ),
        )
        .toList();
  }

  static String labelForProfile(TokenizerProfile profile) {
    return switch (profile) {
      TokenizerProfile.general => 'General',
      TokenizerProfile.openAi => 'OpenAI',
      TokenizerProfile.anthropic => 'Claude',
      TokenizerProfile.gemini => 'Gemini',
      TokenizerProfile.llama => 'Llama',
      TokenizerProfile.cjkDense => 'CJK',
    };
  }

  static _TokenRatio _ratioForProfile(TokenizerProfile profile) {
    return switch (profile) {
      TokenizerProfile.general => const _TokenRatio(4.0, 1.0),
      TokenizerProfile.openAi => const _TokenRatio(4.0, 1.1),
      TokenizerProfile.anthropic => const _TokenRatio(3.8, 1.05),
      TokenizerProfile.gemini => const _TokenRatio(4.2, 0.95),
      TokenizerProfile.llama => const _TokenRatio(3.5, 1.25),
      TokenizerProfile.cjkDense => const _TokenRatio(3.6, 0.9),
    };
  }

  static _CharacterCounts _countCharacterClasses(String text) {
    var asciiChars = 0;
    var cjkChars = 0;
    for (final rune in text.runes) {
      if (_isCjk(rune)) {
        cjkChars++;
      } else {
        asciiChars++;
      }
    }
    return _CharacterCounts(asciiChars: asciiChars, cjkChars: cjkChars);
  }

  static bool _isCjk(int rune) {
    return (rune >= 0x4E00 && rune <= 0x9FFF) ||
        (rune >= 0x3400 && rune <= 0x4DBF) ||
        (rune >= 0x20000 && rune <= 0x2A6DF) ||
        (rune >= 0x2A700 && rune <= 0x2B73F) ||
        (rune >= 0x2B740 && rune <= 0x2B81F) ||
        (rune >= 0x2B820 && rune <= 0x2CEAF) ||
        (rune >= 0xF900 && rune <= 0xFAFF);
  }
}

class _CharacterCounts {
  final int asciiChars;
  final int cjkChars;

  const _CharacterCounts({required this.asciiChars, required this.cjkChars});
}

class _TokenRatio {
  final double asciiCharsPerToken;
  final double cjkTokensPerChar;

  const _TokenRatio(this.asciiCharsPerToken, this.cjkTokensPerChar);
}
