import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/error/failures.dart';
import '../../../../data/services/api_diagnostics_service.dart';
import '../../../../domain/entities/llm_config.dart';
import '../../../../domain/entities/media_asset.dart';
import '../../../../domain/entities/model_catalog.dart';
import '../../../../domain/entities/persona.dart';
import '../../../../domain/entities/prompt_preset.dart';
import '../../../../domain/entities/quick_reply.dart';
import '../../../../domain/entities/sampler_preset.dart';
import '../../../../domain/entities/text_replacement_rule.dart';
import '../../../../domain/repositories/settings_repository.dart';

abstract class SettingsEvent extends Equatable {
  @override
  List<Object?> get props => [];
}

class LoadSettings extends SettingsEvent {}

class UpdateStringSetting extends SettingsEvent {
  final String key;
  final String value;

  UpdateStringSetting({required this.key, required this.value});

  @override
  List<Object?> get props => [key, value];
}

class SaveProviderProfile extends SettingsEvent {
  final LlmProviderProfile profile;

  SaveProviderProfile(this.profile);

  @override
  List<Object?> get props => [profile];
}

class AddProviderProfile extends SettingsEvent {
  final LlmProviderProfile profile;

  AddProviderProfile(this.profile);

  @override
  List<Object?> get props => [profile];
}

class DeleteProviderProfile extends SettingsEvent {
  final String id;

  DeleteProviderProfile(this.id);

  @override
  List<Object?> get props => [id];
}

class SetDefaultProviderProfile extends SettingsEvent {
  final String id;

  SetDefaultProviderProfile(this.id);

  @override
  List<Object?> get props => [id];
}

class SaveSamplerPreset extends SettingsEvent {
  final SamplerPreset preset;

  SaveSamplerPreset(this.preset);

  @override
  List<Object?> get props => [preset];
}

class AddSamplerPreset extends SettingsEvent {
  final SamplerPreset preset;

  AddSamplerPreset(this.preset);

  @override
  List<Object?> get props => [preset];
}

class DeleteSamplerPreset extends SettingsEvent {
  final String id;

  DeleteSamplerPreset(this.id);

  @override
  List<Object?> get props => [id];
}

class TestProviderConnection extends SettingsEvent {
  final LlmProviderProfile profile;

  TestProviderConnection(this.profile);

  @override
  List<Object?> get props => [profile];
}

class DiscoverProviderModels extends SettingsEvent {
  final LlmProviderProfile profile;

  DiscoverProviderModels(this.profile);

  @override
  List<Object?> get props => [profile];
}

class SavePersona extends SettingsEvent {
  final UserPersona persona;

  SavePersona(this.persona);

  @override
  List<Object?> get props => [persona];
}

class AddPersona extends SettingsEvent {
  final UserPersona persona;

  AddPersona(this.persona);

  @override
  List<Object?> get props => [persona];
}

class DeletePersona extends SettingsEvent {
  final String id;

  DeletePersona(this.id);

  @override
  List<Object?> get props => [id];
}

class SetDefaultPersona extends SettingsEvent {
  final String id;

  SetDefaultPersona(this.id);

  @override
  List<Object?> get props => [id];
}

class SavePromptPreset extends SettingsEvent {
  final PromptPreset preset;

  SavePromptPreset(this.preset);

  @override
  List<Object?> get props => [preset];
}

class AddPromptPreset extends SettingsEvent {
  final PromptPreset preset;

  AddPromptPreset(this.preset);

  @override
  List<Object?> get props => [preset];
}

class DeletePromptPreset extends SettingsEvent {
  final String id;

  DeletePromptPreset(this.id);

  @override
  List<Object?> get props => [id];
}

class SetDefaultPromptPreset extends SettingsEvent {
  final String id;

  SetDefaultPromptPreset(this.id);

  @override
  List<Object?> get props => [id];
}

class SaveQuickReply extends SettingsEvent {
  final QuickReply reply;

  SaveQuickReply(this.reply);

  @override
  List<Object?> get props => [reply];
}

class AddQuickReply extends SettingsEvent {
  final QuickReply reply;

  AddQuickReply(this.reply);

  @override
  List<Object?> get props => [reply];
}

class DeleteQuickReply extends SettingsEvent {
  final String id;

  DeleteQuickReply(this.id);

  @override
  List<Object?> get props => [id];
}

class SaveTextReplacementRule extends SettingsEvent {
  final TextReplacementRule rule;

  SaveTextReplacementRule(this.rule);

  @override
  List<Object?> get props => [rule];
}

class AddTextReplacementRule extends SettingsEvent {
  final TextReplacementRule rule;

  AddTextReplacementRule(this.rule);

  @override
  List<Object?> get props => [rule];
}

class DeleteTextReplacementRule extends SettingsEvent {
  final String id;

  DeleteTextReplacementRule(this.id);

  @override
  List<Object?> get props => [id];
}

class AddMediaAsset extends SettingsEvent {
  final MediaAsset asset;

  AddMediaAsset(this.asset);

  @override
  List<Object?> get props => [asset];
}

class SaveMediaAsset extends SettingsEvent {
  final MediaAsset asset;

  SaveMediaAsset(this.asset);

  @override
  List<Object?> get props => [asset];
}

class DeleteMediaAsset extends SettingsEvent {
  final String id;

  DeleteMediaAsset(this.id);

  @override
  List<Object?> get props => [id];
}

abstract class SettingsState extends Equatable {
  @override
  List<Object?> get props => [];
}

class SettingsInitial extends SettingsState {}

class SettingsLoading extends SettingsState {}

class ProviderDiagnostics extends Equatable {
  final bool isTesting;
  final bool isDiscovering;
  final bool? connectionOk;
  final String? connectionMessage;
  final bool? discoveryOk;
  final String? discoveryMessage;
  final List<String> models;
  final List<ModelCatalogEntry> modelCatalog;

  const ProviderDiagnostics({
    this.isTesting = false,
    this.isDiscovering = false,
    this.connectionOk,
    this.connectionMessage,
    this.discoveryOk,
    this.discoveryMessage,
    this.models = const [],
    this.modelCatalog = const [],
  });

  ProviderDiagnostics copyWith({
    bool? isTesting,
    bool? isDiscovering,
    bool? connectionOk,
    String? connectionMessage,
    bool? discoveryOk,
    String? discoveryMessage,
    List<String>? models,
    List<ModelCatalogEntry>? modelCatalog,
  }) {
    return ProviderDiagnostics(
      isTesting: isTesting ?? this.isTesting,
      isDiscovering: isDiscovering ?? this.isDiscovering,
      connectionOk: connectionOk ?? this.connectionOk,
      connectionMessage: connectionMessage ?? this.connectionMessage,
      discoveryOk: discoveryOk ?? this.discoveryOk,
      discoveryMessage: discoveryMessage ?? this.discoveryMessage,
      models: models ?? this.models,
      modelCatalog: modelCatalog ?? this.modelCatalog,
    );
  }

  @override
  List<Object?> get props => [
    isTesting,
    isDiscovering,
    connectionOk,
    connectionMessage,
    discoveryOk,
    discoveryMessage,
    models,
    modelCatalog,
  ];
}

class SettingsLoaded extends SettingsState {
  final Map<String, String> values;
  final List<LlmProviderProfile> providerProfiles;
  final String defaultProviderProfileId;
  final List<UserPersona> personas;
  final String defaultPersonaId;
  final List<SamplerPreset> samplerPresets;
  final List<PromptPreset> promptPresets;
  final String defaultPromptPresetId;
  final List<QuickReply> quickReplies;
  final List<TextReplacementRule> textReplacementRules;
  final List<MediaAsset> mediaAssets;
  final Map<String, ModelCatalogSnapshot> modelCatalogSnapshots;
  final Map<String, ProviderDiagnostics> diagnostics;

  SettingsLoaded({
    required this.values,
    required this.providerProfiles,
    required this.defaultProviderProfileId,
    required this.personas,
    required this.defaultPersonaId,
    required this.samplerPresets,
    required this.promptPresets,
    required this.defaultPromptPresetId,
    required this.quickReplies,
    required this.textReplacementRules,
    required this.mediaAssets,
    this.modelCatalogSnapshots = const {},
    this.diagnostics = const {},
  });

  LlmProviderProfile get defaultProviderProfile {
    return providerProfiles.firstWhere(
      (profile) => profile.id == defaultProviderProfileId,
      orElse: () => providerProfiles.first,
    );
  }

  SettingsLoaded copyWith({
    Map<String, String>? values,
    List<LlmProviderProfile>? providerProfiles,
    String? defaultProviderProfileId,
    List<UserPersona>? personas,
    String? defaultPersonaId,
    List<SamplerPreset>? samplerPresets,
    List<PromptPreset>? promptPresets,
    String? defaultPromptPresetId,
    List<QuickReply>? quickReplies,
    List<TextReplacementRule>? textReplacementRules,
    List<MediaAsset>? mediaAssets,
    Map<String, ModelCatalogSnapshot>? modelCatalogSnapshots,
    Map<String, ProviderDiagnostics>? diagnostics,
  }) {
    return SettingsLoaded(
      values: values ?? this.values,
      providerProfiles: providerProfiles ?? this.providerProfiles,
      defaultProviderProfileId:
          defaultProviderProfileId ?? this.defaultProviderProfileId,
      personas: personas ?? this.personas,
      defaultPersonaId: defaultPersonaId ?? this.defaultPersonaId,
      samplerPresets: samplerPresets ?? this.samplerPresets,
      promptPresets: promptPresets ?? this.promptPresets,
      defaultPromptPresetId:
          defaultPromptPresetId ?? this.defaultPromptPresetId,
      quickReplies: quickReplies ?? this.quickReplies,
      textReplacementRules: textReplacementRules ?? this.textReplacementRules,
      mediaAssets: mediaAssets ?? this.mediaAssets,
      modelCatalogSnapshots:
          modelCatalogSnapshots ?? this.modelCatalogSnapshots,
      diagnostics: diagnostics ?? this.diagnostics,
    );
  }

  @override
  List<Object?> get props => [
    values,
    providerProfiles,
    defaultProviderProfileId,
    personas,
    defaultPersonaId,
    samplerPresets,
    promptPresets,
    defaultPromptPresetId,
    quickReplies,
    textReplacementRules,
    mediaAssets,
    modelCatalogSnapshots,
    diagnostics,
  ];
}

class SettingsError extends SettingsState {
  final String message;

  SettingsError(this.message);

  @override
  List<Object?> get props => [message];
}

class SettingsBloc extends Bloc<SettingsEvent, SettingsState> {
  final SettingsRepository _repository;
  final ApiDiagnosticsService _diagnosticsService;

  SettingsBloc(this._repository, {ApiDiagnosticsService? diagnosticsService})
    : _diagnosticsService = diagnosticsService ?? ApiDiagnosticsService(),
      super(SettingsInitial()) {
    on<LoadSettings>(_onLoadSettings);
    on<UpdateStringSetting>(_onUpdateString);
    on<SaveProviderProfile>(_onSaveProviderProfile);
    on<AddProviderProfile>(_onAddProviderProfile);
    on<DeleteProviderProfile>(_onDeleteProviderProfile);
    on<SetDefaultProviderProfile>(_onSetDefaultProviderProfile);
    on<SaveSamplerPreset>(_onSaveSamplerPreset);
    on<AddSamplerPreset>(_onAddSamplerPreset);
    on<DeleteSamplerPreset>(_onDeleteSamplerPreset);
    on<TestProviderConnection>(_onTestConnection);
    on<DiscoverProviderModels>(_onDiscoverModels);
    on<SavePersona>(_onSavePersona);
    on<AddPersona>(_onAddPersona);
    on<DeletePersona>(_onDeletePersona);
    on<SetDefaultPersona>(_onSetDefaultPersona);
    on<SavePromptPreset>(_onSavePromptPreset);
    on<AddPromptPreset>(_onAddPromptPreset);
    on<DeletePromptPreset>(_onDeletePromptPreset);
    on<SetDefaultPromptPreset>(_onSetDefaultPromptPreset);
    on<SaveQuickReply>(_onSaveQuickReply);
    on<AddQuickReply>(_onAddQuickReply);
    on<DeleteQuickReply>(_onDeleteQuickReply);
    on<SaveTextReplacementRule>(_onSaveTextReplacementRule);
    on<AddTextReplacementRule>(_onAddTextReplacementRule);
    on<DeleteTextReplacementRule>(_onDeleteTextReplacementRule);
    on<AddMediaAsset>(_onAddMediaAsset);
    on<SaveMediaAsset>(_onSaveMediaAsset);
    on<DeleteMediaAsset>(_onDeleteMediaAsset);
  }

  Future<void> _onLoadSettings(
    LoadSettings event,
    Emitter<SettingsState> emit,
  ) async {
    final previousDiagnostics = state is SettingsLoaded
        ? (state as SettingsLoaded).diagnostics
        : const <String, ProviderDiagnostics>{};
    emit(SettingsLoading());

    final valuesResult = await _loadValues();
    final profilesResult = await _repository.getProviderProfiles();
    final defaultIdResult = await _repository.getDefaultProviderProfileId();
    final personasResult = await _repository.getPersonas();
    final defaultPersonaIdResult = await _repository.getDefaultPersonaId();
    final samplerPresetsResult = await _repository.getSamplerPresets();
    final promptPresetsResult = await _repository.getPromptPresets();
    final defaultPromptPresetIdResult = await _repository
        .getDefaultPromptPresetId();
    final quickRepliesResult = await _repository.getQuickReplies();
    final replacementRulesResult = await _repository.getTextReplacementRules();
    final mediaAssetsResult = await _repository.getMediaAssets();
    final modelCatalogResult = await _repository.getModelCatalogSnapshots();

    final failure =
        valuesResult.$1 ??
        profilesResult.fold((f) => f, (_) => null) ??
        defaultIdResult.fold((f) => f, (_) => null) ??
        personasResult.fold((f) => f, (_) => null) ??
        defaultPersonaIdResult.fold((f) => f, (_) => null) ??
        samplerPresetsResult.fold((f) => f, (_) => null) ??
        promptPresetsResult.fold((f) => f, (_) => null) ??
        defaultPromptPresetIdResult.fold((f) => f, (_) => null) ??
        quickRepliesResult.fold((f) => f, (_) => null) ??
        replacementRulesResult.fold((f) => f, (_) => null) ??
        mediaAssetsResult.fold((f) => f, (_) => null) ??
        modelCatalogResult.fold((f) => f, (_) => null);
    if (failure != null) {
      emit(SettingsError(failure.message));
      return;
    }

    final values = valuesResult.$2;
    final profiles = profilesResult.getOrElse(() => const []);
    final defaultId = defaultIdResult.getOrElse(
      () => profiles.isNotEmpty
          ? profiles.first.id
          : AppConstants.profileOpenaiOfficial,
    );
    final personas = personasResult.getOrElse(
      () => const [UserPersona(id: UserPersona.defaultPersonaId, name: 'User')],
    );
    final defaultPersonaId = defaultPersonaIdResult.getOrElse(
      () => UserPersona.defaultPersonaId,
    );
    final samplerPresets = samplerPresetsResult.getOrElse(
      SamplerPreset.builtInPresets,
    );
    final promptPresets = promptPresetsResult.getOrElse(
      PromptPreset.builtInPresets,
    );
    final defaultPromptPresetId = defaultPromptPresetIdResult.getOrElse(
      () => PromptPreset.defaultPresetId,
    );
    final quickReplies = quickRepliesResult.getOrElse(
      QuickReply.builtInReplies,
    );
    final textReplacementRules = replacementRulesResult.getOrElse(
      () => const <TextReplacementRule>[],
    );
    final mediaAssets = mediaAssetsResult.getOrElse(() => const []);
    final modelCatalogSnapshots = {
      for (final snapshot in modelCatalogResult.getOrElse(() => const []))
        snapshot.providerProfileId: snapshot,
    };

    emit(
      SettingsLoaded(
        values: values,
        providerProfiles: profiles,
        defaultProviderProfileId: defaultId,
        personas: personas,
        defaultPersonaId: defaultPersonaId,
        samplerPresets: samplerPresets,
        promptPresets: promptPresets,
        defaultPromptPresetId: defaultPromptPresetId,
        quickReplies: quickReplies,
        textReplacementRules: textReplacementRules,
        mediaAssets: mediaAssets,
        modelCatalogSnapshots: modelCatalogSnapshots,
        diagnostics: previousDiagnostics,
      ),
    );
  }

  Future<void> _onUpdateString(
    UpdateStringSetting event,
    Emitter<SettingsState> emit,
  ) async {
    final result = await _repository.setString(event.key, event.value);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      final current = state;
      if (current is SettingsLoaded) {
        final values = Map<String, String>.from(current.values)
          ..[event.key] = event.value;
        final personas = _syncDefaultPersonaFromValues(
          current.personas,
          values,
        );
        emit(current.copyWith(values: values, personas: personas));
      } else {
        add(LoadSettings());
      }
    });
  }

  Future<void> _onSaveProviderProfile(
    SaveProviderProfile event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final profiles = current.providerProfiles.map((profile) {
      return profile.id == event.profile.id ? event.profile : profile;
    }).toList();

    final result = await _repository.saveProviderProfiles(profiles);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(providerProfiles: profiles));
    });
  }

  Future<void> _onAddProviderProfile(
    AddProviderProfile event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final profiles = [...current.providerProfiles, event.profile];
    final result = await _repository.saveProviderProfiles(profiles);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(providerProfiles: profiles));
    });
  }

  Future<void> _onDeleteProviderProfile(
    DeleteProviderProfile event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    final target = current.providerProfiles
        .where((profile) => profile.id == event.id)
        .firstOrNull;
    if (target == null || target.isBuiltIn) return;

    final profiles = current.providerProfiles
        .where((profile) => profile.id != event.id)
        .toList();
    final nextDefaultId = current.defaultProviderProfileId == event.id
        ? profiles.first.id
        : current.defaultProviderProfileId;
    final saveResult = await _repository.saveProviderProfiles(profiles);
    final defaultResult = await _repository.setDefaultProviderProfileId(
      nextDefaultId,
    );

    final failure =
        saveResult.fold((f) => f, (_) => null) ??
        defaultResult.fold((f) => f, (_) => null);
    if (failure != null) {
      emit(SettingsError(failure.message));
      return;
    }

    emit(
      current.copyWith(
        providerProfiles: profiles,
        defaultProviderProfileId: nextDefaultId,
      ),
    );
  }

  Future<void> _onSetDefaultProviderProfile(
    SetDefaultProviderProfile event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    if (!current.providerProfiles.any((profile) => profile.id == event.id)) {
      return;
    }

    final result = await _repository.setDefaultProviderProfileId(event.id);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(defaultProviderProfileId: event.id));
    });
  }

  Future<void> _onSaveSamplerPreset(
    SaveSamplerPreset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    if (event.preset.isBuiltIn) return;

    final presets = current.samplerPresets.map((preset) {
      return preset.id == event.preset.id ? event.preset : preset;
    }).toList();
    final result = await _repository.saveSamplerPresets(presets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(samplerPresets: presets));
    });
  }

  Future<void> _onAddSamplerPreset(
    AddSamplerPreset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final presets = [...current.samplerPresets, event.preset];
    final result = await _repository.saveSamplerPresets(presets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(samplerPresets: presets));
    });
  }

  Future<void> _onDeleteSamplerPreset(
    DeleteSamplerPreset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    final target = current.samplerPresets
        .where((preset) => preset.id == event.id)
        .firstOrNull;
    if (target == null || target.isBuiltIn) return;

    final presets = current.samplerPresets
        .where((preset) => preset.id != event.id)
        .toList();
    final result = await _repository.saveSamplerPresets(presets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(samplerPresets: presets));
    });
  }

  Future<void> _onTestConnection(
    TestProviderConnection event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    emit(
      current.copyWith(
        diagnostics: _updateDiagnostics(
          current,
          event.profile.id,
          (existing) => existing.copyWith(isTesting: true),
        ),
      ),
    );

    final result = await _diagnosticsService.testConnection(
      providerType: event.profile.providerType,
      apiKey: event.profile.apiKey,
      baseUrl: event.profile.baseUrl,
      model: event.profile.model,
    );

    final latest = state;
    if (latest is! SettingsLoaded) return;
    emit(
      latest.copyWith(
        diagnostics: _updateDiagnostics(
          latest,
          event.profile.id,
          (existing) => existing.copyWith(
            isTesting: false,
            connectionOk: result.success,
            connectionMessage: result.message,
          ),
        ),
      ),
    );
  }

  Future<void> _onDiscoverModels(
    DiscoverProviderModels event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    emit(
      current.copyWith(
        diagnostics: _updateDiagnostics(
          current,
          event.profile.id,
          (existing) => existing.copyWith(isDiscovering: true),
        ),
      ),
    );

    final result = await _diagnosticsService.discoverModels(
      providerType: event.profile.providerType,
      apiKey: event.profile.apiKey,
      baseUrl: event.profile.baseUrl,
    );

    final latest = state;
    if (latest is! SettingsLoaded) return;
    var snapshots = latest.modelCatalogSnapshots;
    if (result.success && result.models.isNotEmpty) {
      final entries = result.modelCatalog.isNotEmpty
          ? result.modelCatalog
          : result.models.map((model) => ModelCatalogEntry(id: model)).toList();
      final snapshot = ModelCatalogSnapshot(
        providerProfileId: event.profile.id,
        providerType: event.profile.providerType,
        baseUrl: event.profile.baseUrl,
        fetchedAt: DateTime.now(),
        entries: entries,
      );
      snapshots = Map<String, ModelCatalogSnapshot>.from(snapshots)
        ..[event.profile.id] = snapshot;
      final saveResult = await _repository.saveModelCatalogSnapshots(
        snapshots.values.toList(),
      );
      final failure = saveResult.fold((failure) => failure, (_) => null);
      if (failure != null) {
        emit(SettingsError(failure.message));
        return;
      }
    }

    emit(
      latest.copyWith(
        modelCatalogSnapshots: snapshots,
        diagnostics: _updateDiagnostics(
          latest,
          event.profile.id,
          (existing) => existing.copyWith(
            isDiscovering: false,
            discoveryOk: result.success,
            discoveryMessage: result.message,
            models: result.success ? result.models : existing.models,
            modelCatalog: result.success
                ? result.modelCatalog
                : existing.modelCatalog,
          ),
        ),
      ),
    );
  }

  Future<void> _onSavePersona(
    SavePersona event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final personas = current.personas.map((persona) {
      return persona.id == event.persona.id ? event.persona : persona;
    }).toList();

    final result = await _repository.savePersonas(personas);
    final syncResult = event.persona.id == current.defaultPersonaId
        ? await _repository.setDefaultPersonaId(event.persona.id)
        : null;
    final failure =
        result.fold((f) => f, (_) => null) ??
        syncResult?.fold((f) => f, (_) => null);
    if (failure != null) {
      emit(SettingsError(failure.message));
      return;
    }

    final values = Map<String, String>.from(current.values);
    if (event.persona.id == current.defaultPersonaId) {
      values[AppConstants.keyUsername] = event.persona.name;
      values[AppConstants.keyUserDescription] = event.persona.description;
    }
    emit(current.copyWith(personas: personas, values: values));
  }

  Future<void> _onAddPersona(
    AddPersona event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final personas = [...current.personas, event.persona];
    final result = await _repository.savePersonas(personas);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(personas: personas));
    });
  }

  Future<void> _onDeletePersona(
    DeletePersona event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    final target = current.personas
        .where((persona) => persona.id == event.id)
        .firstOrNull;
    if (target == null || target.isBuiltIn) return;

    final personas = current.personas
        .where((persona) => persona.id != event.id)
        .toList();
    final nextDefaultId = current.defaultPersonaId == event.id
        ? UserPersona.defaultPersonaId
        : current.defaultPersonaId;

    final saveResult = await _repository.savePersonas(personas);
    final defaultResult = await _repository.setDefaultPersonaId(nextDefaultId);
    final failure =
        saveResult.fold((f) => f, (_) => null) ??
        defaultResult.fold((f) => f, (_) => null);
    if (failure != null) {
      emit(SettingsError(failure.message));
      return;
    }

    emit(current.copyWith(personas: personas, defaultPersonaId: nextDefaultId));
  }

  Future<void> _onSetDefaultPersona(
    SetDefaultPersona event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    if (!current.personas.any((persona) => persona.id == event.id)) return;

    final result = await _repository.setDefaultPersonaId(event.id);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      final selected = current.personas.firstWhere(
        (persona) => persona.id == event.id,
      );
      final values = Map<String, String>.from(current.values)
        ..[AppConstants.keyUsername] = selected.name
        ..[AppConstants.keyUserDescription] = selected.description;
      emit(current.copyWith(defaultPersonaId: event.id, values: values));
    });
  }

  Future<void> _onSavePromptPreset(
    SavePromptPreset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final presets = current.promptPresets.map((preset) {
      return preset.id == event.preset.id ? event.preset : preset;
    }).toList();

    final result = await _repository.savePromptPresets(presets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(promptPresets: presets));
    });
  }

  Future<void> _onAddPromptPreset(
    AddPromptPreset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final presets = [...current.promptPresets, event.preset];
    final result = await _repository.savePromptPresets(presets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(promptPresets: presets));
    });
  }

  Future<void> _onDeletePromptPreset(
    DeletePromptPreset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    final target = current.promptPresets
        .where((preset) => preset.id == event.id)
        .firstOrNull;
    if (target == null || target.isBuiltIn) return;

    final presets = current.promptPresets
        .where((preset) => preset.id != event.id)
        .toList();
    final nextDefaultId = current.defaultPromptPresetId == event.id
        ? presets.first.id
        : current.defaultPromptPresetId;

    final saveResult = await _repository.savePromptPresets(presets);
    final defaultResult = await _repository.setDefaultPromptPresetId(
      nextDefaultId,
    );
    final failure =
        saveResult.fold((f) => f, (_) => null) ??
        defaultResult.fold((f) => f, (_) => null);
    if (failure != null) {
      emit(SettingsError(failure.message));
      return;
    }

    emit(
      current.copyWith(
        promptPresets: presets,
        defaultPromptPresetId: nextDefaultId,
      ),
    );
  }

  Future<void> _onSetDefaultPromptPreset(
    SetDefaultPromptPreset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    if (!current.promptPresets.any((preset) => preset.id == event.id)) return;

    final result = await _repository.setDefaultPromptPresetId(event.id);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(defaultPromptPresetId: event.id));
    });
  }

  Future<void> _onSaveQuickReply(
    SaveQuickReply event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    if (event.reply.isBuiltIn) return;

    final replies = current.quickReplies.map((reply) {
      return reply.id == event.reply.id ? event.reply : reply;
    }).toList();
    final result = await _repository.saveQuickReplies(replies);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(quickReplies: replies));
    });
  }

  Future<void> _onAddQuickReply(
    AddQuickReply event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final replies = [...current.quickReplies, event.reply];
    final result = await _repository.saveQuickReplies(replies);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(quickReplies: replies));
    });
  }

  Future<void> _onDeleteQuickReply(
    DeleteQuickReply event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    final target = current.quickReplies
        .where((reply) => reply.id == event.id)
        .firstOrNull;
    if (target == null || target.isBuiltIn) return;

    final replies = current.quickReplies
        .where((reply) => reply.id != event.id)
        .toList();
    final result = await _repository.saveQuickReplies(replies);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(quickReplies: replies));
    });
  }

  Future<void> _onSaveTextReplacementRule(
    SaveTextReplacementRule event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    if (event.rule.isBuiltIn) return;

    final rules = current.textReplacementRules.map((rule) {
      return rule.id == event.rule.id ? event.rule : rule;
    }).toList();
    final result = await _repository.saveTextReplacementRules(rules);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(textReplacementRules: rules));
    });
  }

  Future<void> _onAddTextReplacementRule(
    AddTextReplacementRule event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final rules = [...current.textReplacementRules, event.rule];
    final result = await _repository.saveTextReplacementRules(rules);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(textReplacementRules: rules));
    });
  }

  Future<void> _onDeleteTextReplacementRule(
    DeleteTextReplacementRule event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;
    final target = current.textReplacementRules
        .where((rule) => rule.id == event.id)
        .firstOrNull;
    if (target == null || target.isBuiltIn) return;

    final rules = current.textReplacementRules
        .where((rule) => rule.id != event.id)
        .toList();
    final result = await _repository.saveTextReplacementRules(rules);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(textReplacementRules: rules));
    });
  }

  Future<void> _onAddMediaAsset(
    AddMediaAsset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final assets = [...current.mediaAssets, event.asset];
    final result = await _repository.saveMediaAssets(assets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(mediaAssets: assets));
    });
  }

  Future<void> _onSaveMediaAsset(
    SaveMediaAsset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final assets = current.mediaAssets.map((asset) {
      return asset.id == event.asset.id ? event.asset : asset;
    }).toList();
    final result = await _repository.saveMediaAssets(assets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(mediaAssets: assets));
    });
  }

  Future<void> _onDeleteMediaAsset(
    DeleteMediaAsset event,
    Emitter<SettingsState> emit,
  ) async {
    final current = state;
    if (current is! SettingsLoaded) return;

    final assets = current.mediaAssets
        .where((asset) => asset.id != event.id)
        .toList();
    final result = await _repository.saveMediaAssets(assets);
    result.fold((failure) => emit(SettingsError(failure.message)), (_) {
      emit(current.copyWith(mediaAssets: assets));
    });
  }

  Future<(Failure?, Map<String, String>)> _loadValues() async {
    final keys = [
      AppConstants.keyThemeMode,
      AppConstants.keyLanguage,
      AppConstants.keyUsername,
      AppConstants.keyUserDescription,
    ];

    final values = <String, String>{};
    for (final key in keys) {
      final res = await _repository.getString(key);
      final failure = res.fold((failure) => failure, (_) => null);
      if (failure != null) return (failure, values);
      values[key] = res.getOrElse(() => '') ?? '';
    }
    return (null, values);
  }

  Map<String, ProviderDiagnostics> _updateDiagnostics(
    SettingsLoaded state,
    String profileId,
    ProviderDiagnostics Function(ProviderDiagnostics existing) update,
  ) {
    final updated = Map<String, ProviderDiagnostics>.from(state.diagnostics);
    updated[profileId] = update(
      updated[profileId] ?? const ProviderDiagnostics(),
    );
    return updated;
  }

  List<UserPersona> _syncDefaultPersonaFromValues(
    List<UserPersona> personas,
    Map<String, String> values,
  ) {
    final username = values[AppConstants.keyUsername];
    final description = values[AppConstants.keyUserDescription];
    if (username == null && description == null) return personas;

    return personas.map((persona) {
      if (persona.id != UserPersona.defaultPersonaId) return persona;
      return persona.copyWith(
        name: username ?? persona.name,
        description: description ?? persona.description,
      );
    }).toList();
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull {
    final iterator = this.iterator;
    if (iterator.moveNext()) return iterator.current;
    return null;
  }
}
