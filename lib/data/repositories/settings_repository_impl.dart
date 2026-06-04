import 'package:dartz/dartz.dart';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/constants/app_constants.dart';
import '../../../core/error/failures.dart';
import '../../../domain/entities/chat_visual_settings.dart';
import '../../../domain/entities/llm_config.dart';
import '../../../domain/entities/media_asset.dart';
import '../../../domain/entities/model_catalog.dart';
import '../../../domain/entities/persona.dart';
import '../../../domain/entities/prompt_preset.dart';
import '../../../domain/entities/quick_reply.dart';
import '../../../domain/entities/sampler_preset.dart';
import '../../../domain/entities/text_replacement_rule.dart';
import '../../../domain/repositories/settings_repository.dart';

class SettingsRepositoryImpl implements SettingsRepository {
  final SharedPreferences _prefs;

  SettingsRepositoryImpl(this._prefs);

  @override
  Future<Either<Failure, String?>> getString(String key) async {
    try {
      return Right(_prefs.getString(key));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> setString(String key, String value) async {
    try {
      await _prefs.setString(key, value);
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, int?>> getInt(String key) async {
    try {
      return Right(_prefs.getInt(key));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> setInt(String key, int value) async {
    try {
      await _prefs.setInt(key, value);
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, double?>> getDouble(String key) async {
    try {
      return Right(_prefs.getDouble(key));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> setDouble(String key, double value) async {
    try {
      await _prefs.setDouble(key, value);
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, bool?>> getBool(String key) async {
    try {
      return Right(_prefs.getBool(key));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> setBool(String key, bool value) async {
    try {
      await _prefs.setBool(key, value);
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, LlmConfig>> getLlmConfig(
    LlmProviderType providerType,
  ) async {
    try {
      final profiles = _loadProfiles();
      final profile = profiles.firstWhere(
        (item) => item.providerType == providerType,
        orElse: () => _defaultProfileFor(providerType),
      );
      return Right(profile.toConfig());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, LlmConfig>> getDefaultLlmConfig() async {
    try {
      final profiles = _loadProfiles();
      final defaultId = _defaultProfileId(profiles);
      final profile = profiles.firstWhere(
        (item) => item.id == defaultId,
        orElse: () => profiles.first,
      );
      return Right(profile.toConfig());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<LlmProviderProfile>>>
  getProviderProfiles() async {
    try {
      return Right(_loadProfiles());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveProviderProfiles(
    List<LlmProviderProfile> profiles,
  ) async {
    try {
      final normalized = profiles.isEmpty ? _defaultProfiles() : profiles;
      await _prefs.setString(
        AppConstants.keyProviderProfiles,
        jsonEncode(normalized.map((profile) => profile.toJson()).toList()),
      );

      final defaultId = _defaultProfileId(normalized);
      if (!normalized.any((profile) => profile.id == defaultId)) {
        await _prefs.setString(
          AppConstants.keyDefaultProviderProfileId,
          normalized.first.id,
        );
      }
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, String>> getDefaultProviderProfileId() async {
    try {
      return Right(_defaultProfileId(_loadProfiles()));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> setDefaultProviderProfileId(String id) async {
    try {
      await _prefs.setString(AppConstants.keyDefaultProviderProfileId, id);
      final profiles = _loadProfiles();
      final selected = profiles.firstWhere(
        (profile) => profile.id == id,
        orElse: () => profiles.first,
      );
      await _prefs.setString(
        AppConstants.keyDefaultProvider,
        selected.providerType.name,
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, LlmProviderType>> getDefaultProvider() async {
    try {
      final profiles = _loadProfiles();
      final defaultId = _defaultProfileId(profiles);
      final selected = profiles.firstWhere(
        (profile) => profile.id == defaultId,
        orElse: () => profiles.first,
      );
      return Right(selected.providerType);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<SamplerPreset>>> getSamplerPresets() async {
    try {
      return Right(_loadSamplerPresets());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveSamplerPresets(
    List<SamplerPreset> presets,
  ) async {
    try {
      final normalized = presets.isEmpty
          ? SamplerPreset.builtInPresets()
          : presets;
      await _prefs.setString(
        AppConstants.keySamplerPresets,
        jsonEncode(normalized.map((preset) => preset.toJson()).toList()),
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<UserPersona>>> getPersonas() async {
    try {
      return Right(_loadPersonas());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> savePersonas(List<UserPersona> personas) async {
    try {
      UserPersona? savedDefaultPersona;
      for (final persona in personas) {
        if (persona.id == UserPersona.defaultPersonaId) {
          savedDefaultPersona = persona;
          break;
        }
      }
      if (savedDefaultPersona != null) {
        await _prefs.setString(
          AppConstants.keyUsername,
          savedDefaultPersona.name,
        );
        await _prefs.setString(
          AppConstants.keyUserDescription,
          savedDefaultPersona.description,
        );
      }

      final normalized = _normalizePersonas(personas);
      await _prefs.setString(
        AppConstants.keyPersonas,
        jsonEncode(normalized.map((persona) => persona.toJson()).toList()),
      );
      final defaultId = _defaultPersonaId(normalized);
      if (!normalized.any((persona) => persona.id == defaultId)) {
        await _prefs.setString(
          AppConstants.keyDefaultPersonaId,
          normalized.first.id,
        );
      }
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, String>> getDefaultPersonaId() async {
    try {
      return Right(_defaultPersonaId(_loadPersonas()));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> setDefaultPersonaId(String id) async {
    try {
      await _prefs.setString(AppConstants.keyDefaultPersonaId, id);
      final persona = _loadPersonas().firstWhere(
        (item) => item.id == id,
        orElse: () => _defaultPersonaFromLegacySettings(),
      );
      await _prefs.setString(AppConstants.keyUsername, persona.name);
      await _prefs.setString(
        AppConstants.keyUserDescription,
        persona.description,
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, UserPersona>> getDefaultPersona() async {
    try {
      final personas = _loadPersonas();
      final defaultId = _defaultPersonaId(personas);
      return Right(
        personas.firstWhere(
          (persona) => persona.id == defaultId,
          orElse: () => personas.first,
        ),
      );
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<PromptPreset>>> getPromptPresets() async {
    try {
      return Right(_loadPromptPresets());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> savePromptPresets(
    List<PromptPreset> presets,
  ) async {
    try {
      final normalized = presets.isEmpty
          ? PromptPreset.builtInPresets()
          : presets;
      await _prefs.setString(
        AppConstants.keyPromptPresets,
        jsonEncode(normalized.map((preset) => preset.toJson()).toList()),
      );

      final defaultId = _defaultPromptPresetId(normalized);
      if (!normalized.any((preset) => preset.id == defaultId)) {
        await _prefs.setString(
          AppConstants.keyDefaultPromptPresetId,
          normalized.first.id,
        );
      }
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, String>> getDefaultPromptPresetId() async {
    try {
      return Right(_defaultPromptPresetId(_loadPromptPresets()));
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> setDefaultPromptPresetId(String id) async {
    try {
      await _prefs.setString(AppConstants.keyDefaultPromptPresetId, id);
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, PromptPreset>> getDefaultPromptPreset() async {
    try {
      final presets = _loadPromptPresets();
      final defaultId = _defaultPromptPresetId(presets);
      return Right(
        presets.firstWhere(
          (preset) => preset.id == defaultId,
          orElse: () => presets.first,
        ),
      );
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  String _stringOrDefault(String key, String fallback) {
    final value = _prefs.getString(key);
    if (value == null || value.trim().isEmpty) return fallback;
    return value.trim();
  }

  @override
  Future<Either<Failure, List<QuickReply>>> getQuickReplies() async {
    try {
      return Right(_loadQuickReplies());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveQuickReplies(
    List<QuickReply> replies,
  ) async {
    try {
      final normalized = replies.isEmpty
          ? QuickReply.builtInReplies()
          : replies;
      await _prefs.setString(
        AppConstants.keyQuickReplies,
        jsonEncode(normalized.map((reply) => reply.toJson()).toList()),
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<TextReplacementRule>>>
  getTextReplacementRules() async {
    try {
      return Right(_loadTextReplacementRules());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveTextReplacementRules(
    List<TextReplacementRule> rules,
  ) async {
    try {
      await _prefs.setString(
        AppConstants.keyTextReplacementRules,
        jsonEncode(rules.map((rule) => rule.toJson()).toList()),
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<MediaAsset>>> getMediaAssets() async {
    try {
      return Right(_loadMediaAssets());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveMediaAssets(List<MediaAsset> assets) async {
    try {
      await _prefs.setString(
        AppConstants.keyMediaAssets,
        jsonEncode(assets.map((asset) => asset.toJson()).toList()),
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<ChatVisualSettings>>>
  getChatVisualSettings() async {
    try {
      return Right(_loadChatVisualSettings());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveChatVisualSettings(
    List<ChatVisualSettings> settings,
  ) async {
    try {
      final normalized = <String, ChatVisualSettings>{};
      for (final setting in settings) {
        final chatId = setting.chatId.trim();
        final backgroundAssetId = setting.backgroundAssetId?.trim();
        final spriteAssetIdsByCharacterId = _normalizeStringMap(
          setting.spriteAssetIdsByCharacterId,
        );
        if (chatId.isEmpty ||
            ((backgroundAssetId == null || backgroundAssetId.isEmpty) &&
                spriteAssetIdsByCharacterId.isEmpty)) {
          continue;
        }
        normalized[chatId] = ChatVisualSettings(
          chatId: chatId,
          backgroundAssetId:
              backgroundAssetId == null || backgroundAssetId.isEmpty
              ? null
              : backgroundAssetId,
          spriteAssetIdsByCharacterId: spriteAssetIdsByCharacterId,
        );
      }

      await _prefs.setString(
        AppConstants.keyChatVisualSettings,
        jsonEncode(
          normalized.values.map((setting) => setting.toJson()).toList(),
        ),
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, List<ModelCatalogSnapshot>>>
  getModelCatalogSnapshots() async {
    try {
      return Right(_loadModelCatalogSnapshots());
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  @override
  Future<Either<Failure, void>> saveModelCatalogSnapshots(
    List<ModelCatalogSnapshot> snapshots,
  ) async {
    try {
      await _prefs.setString(
        AppConstants.keyModelCatalogSnapshots,
        jsonEncode(snapshots.map((snapshot) => snapshot.toJson()).toList()),
      );
      return const Right(null);
    } catch (e) {
      return Left(DatabaseFailure(e.toString()));
    }
  }

  List<LlmProviderProfile> _loadProfiles() {
    final encoded = _prefs.getString(AppConstants.keyProviderProfiles);
    if (encoded == null || encoded.trim().isEmpty) {
      return _defaultProfiles();
    }

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return _defaultProfiles();
    final profiles = decoded
        .whereType<Map>()
        .map(
          (item) =>
              LlmProviderProfile.fromJson(Map<String, dynamic>.from(item)),
        )
        .toList();
    if (profiles.isEmpty) return _defaultProfiles();

    final defaultProfiles = _defaultProfiles();
    final builtInIds = profiles.map((profile) => profile.id).toSet();
    for (final builtIn in defaultProfiles) {
      if (!builtInIds.contains(builtIn.id)) {
        profiles.add(builtIn);
      }
    }
    return profiles.map((profile) {
      LlmProviderProfile? builtIn;
      for (final item in defaultProfiles) {
        if (item.id == profile.id && profile.isBuiltIn) {
          builtIn = item;
          break;
        }
      }
      if (builtIn == null) return profile;

      final shouldRefreshModel =
          profile.model.trim().isEmpty ||
          _isKnownBadBuiltInModel(profile.model);
      return profile.copyWith(
        name: builtIn.name,
        providerType: builtIn.providerType,
        baseUrl: profile.baseUrl.trim().isEmpty
            ? builtIn.baseUrl
            : profile.baseUrl,
        model: shouldRefreshModel ? builtIn.model : profile.model,
        contextWindow: shouldRefreshModel
            ? builtIn.contextWindow
            : profile.contextWindow,
        maxTokens: shouldRefreshModel ? builtIn.maxTokens : profile.maxTokens,
        isBuiltIn: true,
      );
    }).toList();
  }

  List<PromptPreset> _loadPromptPresets() {
    final encoded = _prefs.getString(AppConstants.keyPromptPresets);
    final builtIns = PromptPreset.builtInPresets();
    if (encoded == null || encoded.trim().isEmpty) {
      return builtIns;
    }

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return builtIns;
    final presets = decoded
        .whereType<Map>()
        .map((item) => PromptPreset.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    if (presets.isEmpty) return builtIns;

    final byId = {for (final preset in presets) preset.id: preset};
    for (final builtIn in builtIns) {
      byId[builtIn.id] = builtIn;
    }
    return byId.values.toList();
  }

  List<QuickReply> _loadQuickReplies() {
    final builtIns = QuickReply.builtInReplies();
    final encoded = _prefs.getString(AppConstants.keyQuickReplies);
    if (encoded == null || encoded.trim().isEmpty) return builtIns;

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return builtIns;
    final replies = decoded
        .whereType<Map>()
        .map((item) => QuickReply.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    if (replies.isEmpty) return builtIns;

    final byId = {for (final reply in replies) reply.id: reply};
    for (final builtIn in builtIns) {
      byId[builtIn.id] = builtIn;
    }
    return byId.values.toList();
  }

  List<SamplerPreset> _loadSamplerPresets() {
    final builtIns = SamplerPreset.builtInPresets();
    final encoded = _prefs.getString(AppConstants.keySamplerPresets);
    if (encoded == null || encoded.trim().isEmpty) return builtIns;

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return builtIns;
    final presets = decoded
        .whereType<Map>()
        .map((item) => SamplerPreset.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    if (presets.isEmpty) return builtIns;

    final byId = {for (final preset in presets) preset.id: preset};
    for (final builtIn in builtIns) {
      byId[builtIn.id] = builtIn;
    }
    return byId.values.toList();
  }

  List<TextReplacementRule> _loadTextReplacementRules() {
    final encoded = _prefs.getString(AppConstants.keyTextReplacementRules);
    if (encoded == null || encoded.trim().isEmpty) return const [];

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map(
          (item) =>
              TextReplacementRule.fromJson(Map<String, dynamic>.from(item)),
        )
        .where((rule) => rule.pattern.trim().isNotEmpty)
        .toList();
  }

  List<MediaAsset> _loadMediaAssets() {
    final encoded = _prefs.getString(AppConstants.keyMediaAssets);
    if (encoded == null || encoded.trim().isEmpty) return const [];

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map((item) => MediaAsset.fromJson(Map<String, dynamic>.from(item)))
        .where((asset) => asset.dataUri.trim().isNotEmpty)
        .toList();
  }

  List<ChatVisualSettings> _loadChatVisualSettings() {
    final encoded = _prefs.getString(AppConstants.keyChatVisualSettings);
    if (encoded == null || encoded.trim().isEmpty) return const [];

    final decoded = jsonDecode(encoded);
    final settings = <ChatVisualSettings>[];
    if (decoded is List) {
      settings.addAll(
        decoded.whereType<Map>().map(
          (item) =>
              ChatVisualSettings.fromJson(Map<String, dynamic>.from(item)),
        ),
      );
    } else if (decoded is Map) {
      for (final entry in decoded.entries) {
        final chatId = entry.key.toString();
        final value = entry.value;
        if (value is String) {
          settings.add(
            ChatVisualSettings(chatId: chatId, backgroundAssetId: value),
          );
        } else if (value is Map) {
          settings.add(
            ChatVisualSettings.fromJson({
              ...Map<String, dynamic>.from(value),
              'chat_id': value['chat_id'] ?? chatId,
            }),
          );
        }
      }
    }

    final byChat = <String, ChatVisualSettings>{};
    for (final setting in settings) {
      if (setting.chatId.trim().isEmpty) continue;
      if (!setting.hasVisualData) {
        continue;
      }
      byChat[setting.chatId] = setting;
    }
    return byChat.values.toList();
  }

  Map<String, String> _normalizeStringMap(Map<String, String> values) {
    final normalized = <String, String>{};
    for (final entry in values.entries) {
      final key = entry.key.trim();
      final value = entry.value.trim();
      if (key.isEmpty || value.isEmpty) continue;
      normalized[key] = value;
    }
    return normalized;
  }

  List<ModelCatalogSnapshot> _loadModelCatalogSnapshots() {
    final encoded = _prefs.getString(AppConstants.keyModelCatalogSnapshots);
    if (encoded == null || encoded.trim().isEmpty) return const [];

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return const [];
    return decoded
        .whereType<Map>()
        .map(
          (item) =>
              ModelCatalogSnapshot.fromJson(Map<String, dynamic>.from(item)),
        )
        .where(
          (snapshot) =>
              snapshot.providerProfileId.trim().isNotEmpty &&
              snapshot.entries.isNotEmpty,
        )
        .toList();
  }

  List<UserPersona> _loadPersonas() {
    final encoded = _prefs.getString(AppConstants.keyPersonas);
    if (encoded == null || encoded.trim().isEmpty) {
      return [_defaultPersonaFromLegacySettings()];
    }

    final decoded = jsonDecode(encoded);
    if (decoded is! List) return [_defaultPersonaFromLegacySettings()];
    final personas = decoded
        .whereType<Map>()
        .map((item) => UserPersona.fromJson(Map<String, dynamic>.from(item)))
        .toList();
    return _normalizePersonas(personas);
  }

  List<UserPersona> _normalizePersonas(List<UserPersona> personas) {
    final defaultPersona = _defaultPersonaFromLegacySettings();
    final byId = <String, UserPersona>{
      defaultPersona.id: defaultPersona,
      for (final persona in personas)
        if (persona.id != defaultPersona.id) persona.id: persona,
    };
    return byId.values.toList();
  }

  UserPersona _defaultPersonaFromLegacySettings() {
    final name = _prefs.getString(AppConstants.keyUsername);
    final description = _prefs.getString(AppConstants.keyUserDescription);
    return UserPersona(
      id: UserPersona.defaultPersonaId,
      name: name == null || name.trim().isEmpty ? 'User' : name.trim(),
      description: description?.trim() ?? '',
      isBuiltIn: true,
    );
  }

  bool _isKnownBadBuiltInModel(String model) {
    return {
      'gpt-5.5',
      'claude-opus-4-7',
      'gemini-3.5-flash',
      'deepseek-v4-pro',
    }.contains(model.trim());
  }

  List<LlmProviderProfile> _defaultProfiles() {
    return [
      LlmProviderProfile(
        id: AppConstants.profileOpenaiOfficial,
        name: 'OpenAI',
        providerType: LlmProviderType.openai,
        apiKey: _prefs.getString(AppConstants.keyOpenaiApiKey) ?? '',
        baseUrl: _stringOrDefault(
          AppConstants.keyOpenaiBaseUrl,
          AppConstants.defaultOpenaiBaseUrl,
        ),
        model: _stringOrDefault(
          AppConstants.keyOpenaiModel,
          AppConstants.defaultOpenaiModel,
        ),
        contextWindow: AppConstants.defaultOpenaiContextTokens,
        maxTokens: AppConstants.defaultOpenaiMaxResponseTokens,
        isBuiltIn: true,
      ),
      LlmProviderProfile(
        id: AppConstants.profileAnthropicOfficial,
        name: 'Anthropic',
        providerType: LlmProviderType.anthropic,
        apiKey: _prefs.getString(AppConstants.keyAnthropicApiKey) ?? '',
        baseUrl: _stringOrDefault(
          AppConstants.keyAnthropicBaseUrl,
          AppConstants.defaultAnthropicBaseUrl,
        ),
        model: _stringOrDefault(
          AppConstants.keyAnthropicModel,
          AppConstants.defaultAnthropicModel,
        ),
        contextWindow: AppConstants.defaultAnthropicContextTokens,
        maxTokens: AppConstants.defaultAnthropicMaxResponseTokens,
        isBuiltIn: true,
      ),
      LlmProviderProfile(
        id: AppConstants.profileGeminiOfficial,
        name: 'Google Gemini',
        providerType: LlmProviderType.gemini,
        apiKey: _prefs.getString(AppConstants.keyGeminiApiKey) ?? '',
        baseUrl: _stringOrDefault(
          AppConstants.keyGeminiBaseUrl,
          AppConstants.defaultGeminiBaseUrl,
        ),
        model: _stringOrDefault(
          AppConstants.keyGeminiModel,
          AppConstants.defaultGeminiModel,
        ),
        contextWindow: AppConstants.defaultGeminiContextTokens,
        maxTokens: AppConstants.defaultGeminiMaxResponseTokens,
        isBuiltIn: true,
      ),
      LlmProviderProfile(
        id: AppConstants.profileMimoOfficial,
        name: 'Xiaomi Mimo',
        providerType: LlmProviderType.mimo,
        apiKey: _prefs.getString(AppConstants.keyMimoApiKey) ?? '',
        baseUrl: _stringOrDefault(
          AppConstants.keyMimoBaseUrl,
          AppConstants.defaultMimoBaseUrl,
        ),
        model: _stringOrDefault(
          AppConstants.keyMimoModel,
          AppConstants.defaultMimoModel,
        ),
        contextWindow: AppConstants.defaultMimoContextTokens,
        maxTokens: AppConstants.defaultMimoMaxResponseTokens,
        isBuiltIn: true,
      ),
      LlmProviderProfile(
        id: AppConstants.profileTokenPlanOfficial,
        name: 'Xiaomi Token Plan',
        providerType: LlmProviderType.tokenPlan,
        apiKey: _prefs.getString(AppConstants.keyTokenPlanApiKey) ?? '',
        baseUrl: _stringOrDefault(
          AppConstants.keyTokenPlanBaseUrl,
          AppConstants.defaultTokenPlanBaseUrl,
        ),
        model: _stringOrDefault(
          AppConstants.keyTokenPlanModel,
          AppConstants.defaultTokenPlanModel,
        ),
        contextWindow: AppConstants.defaultTokenPlanContextTokens,
        maxTokens: AppConstants.defaultTokenPlanMaxResponseTokens,
        isBuiltIn: true,
      ),
      LlmProviderProfile(
        id: AppConstants.profileDeepseekOfficial,
        name: 'DeepSeek',
        providerType: LlmProviderType.deepseek,
        apiKey: _prefs.getString(AppConstants.keyDeepseekApiKey) ?? '',
        baseUrl: _stringOrDefault(
          AppConstants.keyDeepseekBaseUrl,
          AppConstants.defaultDeepseekBaseUrl,
        ),
        model: _stringOrDefault(
          AppConstants.keyDeepseekModel,
          AppConstants.defaultDeepseekModel,
        ),
        contextWindow: AppConstants.defaultDeepseekContextTokens,
        maxTokens: AppConstants.defaultDeepseekMaxResponseTokens,
        isBuiltIn: true,
      ),
    ];
  }

  LlmProviderProfile _defaultProfileFor(LlmProviderType type) {
    return _defaultProfiles().firstWhere(
      (profile) => profile.providerType == type,
      orElse: () => _defaultProfiles().first,
    );
  }

  String _defaultProfileId(List<LlmProviderProfile> profiles) {
    final stored = _prefs.getString(AppConstants.keyDefaultProviderProfileId);
    if (stored != null && profiles.any((profile) => profile.id == stored)) {
      return stored;
    }

    final legacy = _prefs.getString(AppConstants.keyDefaultProvider);
    final legacyType = LlmProviderType.values.firstWhere(
      (type) => type.name == legacy,
      orElse: () => LlmProviderType.openai,
    );
    return profiles
        .firstWhere(
          (profile) => profile.providerType == legacyType,
          orElse: () => profiles.first,
        )
        .id;
  }

  String _defaultPromptPresetId(List<PromptPreset> presets) {
    final stored = _prefs.getString(AppConstants.keyDefaultPromptPresetId);
    if (stored != null && presets.any((preset) => preset.id == stored)) {
      return stored;
    }
    final builtInDefault = presets.firstWhere(
      (preset) => preset.id == PromptPreset.defaultPresetId,
      orElse: () => presets.first,
    );
    return builtInDefault.id;
  }

  String _defaultPersonaId(List<UserPersona> personas) {
    final stored = _prefs.getString(AppConstants.keyDefaultPersonaId);
    if (stored != null && personas.any((persona) => persona.id == stored)) {
      return stored;
    }
    return UserPersona.defaultPersonaId;
  }
}
