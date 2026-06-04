import 'package:dartz/dartz.dart';
import '../../core/error/failures.dart';
import '../entities/chat_visual_settings.dart';
import '../entities/llm_config.dart';
import '../entities/media_asset.dart';
import '../entities/model_catalog.dart';
import '../entities/persona.dart';
import '../entities/prompt_preset.dart';
import '../entities/quick_reply.dart';
import '../entities/sampler_preset.dart';
import '../entities/text_replacement_rule.dart';

abstract class SettingsRepository {
  Future<Either<Failure, String?>> getString(String key);
  Future<Either<Failure, void>> setString(String key, String value);
  Future<Either<Failure, int?>> getInt(String key);
  Future<Either<Failure, void>> setInt(String key, int value);
  Future<Either<Failure, double?>> getDouble(String key);
  Future<Either<Failure, void>> setDouble(String key, double value);
  Future<Either<Failure, bool?>> getBool(String key);
  Future<Either<Failure, void>> setBool(String key, bool value);
  Future<Either<Failure, LlmConfig>> getLlmConfig(LlmProviderType providerType);
  Future<Either<Failure, LlmConfig>> getDefaultLlmConfig();
  Future<Either<Failure, List<LlmProviderProfile>>> getProviderProfiles();
  Future<Either<Failure, void>> saveProviderProfiles(
    List<LlmProviderProfile> profiles,
  );
  Future<Either<Failure, String>> getDefaultProviderProfileId();
  Future<Either<Failure, void>> setDefaultProviderProfileId(String id);
  Future<Either<Failure, LlmProviderType>> getDefaultProvider();
  Future<Either<Failure, List<SamplerPreset>>> getSamplerPresets();
  Future<Either<Failure, void>> saveSamplerPresets(List<SamplerPreset> presets);
  Future<Either<Failure, List<UserPersona>>> getPersonas();
  Future<Either<Failure, void>> savePersonas(List<UserPersona> personas);
  Future<Either<Failure, String>> getDefaultPersonaId();
  Future<Either<Failure, void>> setDefaultPersonaId(String id);
  Future<Either<Failure, UserPersona>> getDefaultPersona();
  Future<Either<Failure, List<PromptPreset>>> getPromptPresets();
  Future<Either<Failure, void>> savePromptPresets(List<PromptPreset> presets);
  Future<Either<Failure, String>> getDefaultPromptPresetId();
  Future<Either<Failure, void>> setDefaultPromptPresetId(String id);
  Future<Either<Failure, PromptPreset>> getDefaultPromptPreset();
  Future<Either<Failure, List<QuickReply>>> getQuickReplies();
  Future<Either<Failure, void>> saveQuickReplies(List<QuickReply> replies);
  Future<Either<Failure, List<TextReplacementRule>>> getTextReplacementRules();
  Future<Either<Failure, void>> saveTextReplacementRules(
    List<TextReplacementRule> rules,
  );
  Future<Either<Failure, List<MediaAsset>>> getMediaAssets();
  Future<Either<Failure, void>> saveMediaAssets(List<MediaAsset> assets);
  Future<Either<Failure, List<ChatVisualSettings>>> getChatVisualSettings();
  Future<Either<Failure, void>> saveChatVisualSettings(
    List<ChatVisualSettings> settings,
  );
  Future<Either<Failure, List<ModelCatalogSnapshot>>>
  getModelCatalogSnapshots();
  Future<Either<Failure, void>> saveModelCatalogSnapshots(
    List<ModelCatalogSnapshot> snapshots,
  );
}
