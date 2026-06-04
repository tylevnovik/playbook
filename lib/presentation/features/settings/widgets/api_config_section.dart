import 'package:flutter/material.dart';
import 'package:collection/collection.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../data/services/api_diagnostics_service.dart';
import '../../../../domain/entities/llm_config.dart';
import '../../../../domain/entities/model_catalog.dart';
import '../../../../domain/entities/sampler_preset.dart';
import '../bloc/settings_bloc.dart';

class ApiConfigSection extends StatefulWidget {
  final List<LlmProviderProfile> providerProfiles;
  final String defaultProviderProfileId;
  final List<SamplerPreset> samplerPresets;
  final Map<String, ProviderDiagnostics> diagnostics;
  final Map<String, ModelCatalogSnapshot> modelCatalogSnapshots;
  final Function(LlmProviderProfile) onSaveProvider;
  final Function(LlmProviderProfile) onAddProvider;
  final Function(String) onDeleteProvider;
  final Function(String) onSetDefaultProvider;
  final Function(SamplerPreset) onAddSamplerPreset;
  final Function(String) onDeleteSamplerPreset;
  final Function(LlmProviderProfile) onTestProvider;
  final Function(LlmProviderProfile) onDiscoverModels;

  const ApiConfigSection({
    super.key,
    required this.providerProfiles,
    required this.defaultProviderProfileId,
    required this.samplerPresets,
    required this.diagnostics,
    required this.modelCatalogSnapshots,
    required this.onSaveProvider,
    required this.onAddProvider,
    required this.onDeleteProvider,
    required this.onSetDefaultProvider,
    required this.onAddSamplerPreset,
    required this.onDeleteSamplerPreset,
    required this.onTestProvider,
    required this.onDiscoverModels,
  });

  @override
  State<ApiConfigSection> createState() => _ApiConfigSectionState();
}

class _ApiConfigSectionState extends State<ApiConfigSection> {
  String? _editingProfileId;

  @override
  void didUpdateWidget(covariant ApiConfigSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_editingProfileId == null ||
        !widget.providerProfiles.any(
          (profile) => profile.id == _editingProfileId,
        )) {
      _editingProfileId = widget.defaultProviderProfileId;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final profiles = widget.providerProfiles;
    final editingId = _editingProfileId ?? widget.defaultProviderProfileId;
    final editingProfile = profiles.firstWhere(
      (profile) => profile.id == editingId,
      orElse: () => profiles.first,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    loc.get('apiConfigTitle'),
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                FilledButton.icon(
                  icon: const Icon(Icons.add),
                  label: Text(loc.get('addProvider')),
                  onPressed: _addProvider,
                ),
              ],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              key: ValueKey('default_${widget.defaultProviderProfileId}'),
              initialValue: widget.defaultProviderProfileId,
              decoration: InputDecoration(
                labelText: loc.get('defaultProvider'),
              ),
              items: profiles.map((profile) {
                return DropdownMenuItem(
                  value: profile.id,
                  child: Text(profile.name),
                );
              }).toList(),
              onChanged: (val) {
                if (val == null) return;
                widget.onSetDefaultProvider(val);
                setState(() => _editingProfileId = val);
              },
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: profiles.map((profile) {
                final selected = profile.id == editingProfile.id;
                return ChoiceChip(
                  selected: selected,
                  label: Text(profile.name),
                  avatar: Icon(
                    profile.id == widget.defaultProviderProfileId
                        ? Icons.star
                        : _formatIcon(profile.providerType),
                    size: 16,
                  ),
                  onSelected: (_) {
                    setState(() => _editingProfileId = profile.id);
                  },
                );
              }).toList(),
            ),
            const SizedBox(height: 16),
            _ProviderEditor(
              key: ValueKey(editingProfile.id),
              profile: editingProfile,
              isDefault: editingProfile.id == widget.defaultProviderProfileId,
              samplerPresets: widget.samplerPresets,
              diagnostics:
                  widget.diagnostics[editingProfile.id] ??
                  const ProviderDiagnostics(),
              modelCatalogSnapshot:
                  widget.modelCatalogSnapshots[editingProfile.id],
              onSaveProvider: widget.onSaveProvider,
              onDeleteProvider: editingProfile.isBuiltIn
                  ? null
                  : () => widget.onDeleteProvider(editingProfile.id),
              onSetDefault: () =>
                  widget.onSetDefaultProvider(editingProfile.id),
              onAddSamplerPreset: widget.onAddSamplerPreset,
              onDeleteSamplerPreset: widget.onDeleteSamplerPreset,
              onTestProvider: widget.onTestProvider,
              onDiscoverModels: widget.onDiscoverModels,
            ),
          ],
        ),
      ),
    );
  }

  void _addProvider() {
    final loc = AppLocalizations.of(context)!;
    final profile = LlmProviderProfile(
      id: 'custom_${DateTime.now().millisecondsSinceEpoch}',
      name: loc.get('customProvider'),
      providerType: LlmProviderType.openai,
      apiKey: '',
      baseUrl: AppConstants.defaultOpenaiBaseUrl,
      model: AppConstants.defaultOpenaiModel,
      contextWindow: AppConstants.defaultOpenaiContextTokens,
      maxTokens: AppConstants.defaultOpenaiMaxResponseTokens,
    );
    widget.onAddProvider(profile);
    setState(() => _editingProfileId = profile.id);
  }

  IconData _formatIcon(LlmProviderType type) {
    return switch (type) {
      LlmProviderType.openai => Icons.hub_outlined,
      LlmProviderType.anthropic => Icons.psychology_outlined,
      LlmProviderType.gemini => Icons.auto_awesome_outlined,
      LlmProviderType.mimo => Icons.bolt_outlined,
      LlmProviderType.tokenPlan => Icons.receipt_long_outlined,
      LlmProviderType.deepseek => Icons.explore_outlined,
    };
  }
}

class _ProviderEditor extends StatefulWidget {
  final LlmProviderProfile profile;
  final bool isDefault;
  final List<SamplerPreset> samplerPresets;
  final ProviderDiagnostics diagnostics;
  final ModelCatalogSnapshot? modelCatalogSnapshot;
  final Function(LlmProviderProfile) onSaveProvider;
  final VoidCallback? onDeleteProvider;
  final VoidCallback onSetDefault;
  final Function(SamplerPreset) onAddSamplerPreset;
  final Function(String) onDeleteSamplerPreset;
  final Function(LlmProviderProfile) onTestProvider;
  final Function(LlmProviderProfile) onDiscoverModels;

  const _ProviderEditor({
    super.key,
    required this.profile,
    required this.isDefault,
    required this.samplerPresets,
    required this.diagnostics,
    required this.modelCatalogSnapshot,
    required this.onSaveProvider,
    required this.onDeleteProvider,
    required this.onSetDefault,
    required this.onAddSamplerPreset,
    required this.onDeleteSamplerPreset,
    required this.onTestProvider,
    required this.onDiscoverModels,
  });

  @override
  State<_ProviderEditor> createState() => _ProviderEditorState();
}

class _ProviderEditorState extends State<_ProviderEditor> {
  late final TextEditingController _nameController;
  late final TextEditingController _apiKeyController;
  late final TextEditingController _baseUrlController;
  late final TextEditingController _modelController;
  late final TextEditingController _temperatureController;
  late final TextEditingController _topPController;
  late final TextEditingController _topKController;
  late final TextEditingController _minPController;
  late final TextEditingController _frequencyPenaltyController;
  late final TextEditingController _presencePenaltyController;
  late final TextEditingController _repetitionPenaltyController;
  late final TextEditingController _seedController;
  late final TextEditingController _logitBiasController;
  late final TextEditingController _topLogprobsController;
  late final TextEditingController _toolsJsonController;
  late bool _logprobsEnabled;
  late String _reasoningEffort;
  late String _toolChoice;
  late String _parallelToolCallsMode;
  String? _selectedSamplerPresetId;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.profile.name);
    _apiKeyController = TextEditingController(text: widget.profile.apiKey);
    _baseUrlController = TextEditingController(text: widget.profile.baseUrl);
    _modelController = TextEditingController(text: widget.profile.model);
    _temperatureController = TextEditingController(
      text: _formatOptional(widget.profile.temperature),
    );
    _topPController = TextEditingController(
      text: _formatOptional(widget.profile.topP),
    );
    _topKController = TextEditingController(
      text: _formatOptional(widget.profile.topK),
    );
    _minPController = TextEditingController(
      text: _formatOptional(widget.profile.minP),
    );
    _frequencyPenaltyController = TextEditingController(
      text: _formatOptional(widget.profile.frequencyPenalty),
    );
    _presencePenaltyController = TextEditingController(
      text: _formatOptional(widget.profile.presencePenalty),
    );
    _repetitionPenaltyController = TextEditingController(
      text: _formatOptional(widget.profile.repetitionPenalty),
    );
    _seedController = TextEditingController(
      text: _formatOptional(widget.profile.seed),
    );
    _logitBiasController = TextEditingController(
      text: _formatLogitBias(widget.profile.logitBias),
    );
    _topLogprobsController = TextEditingController(
      text: _formatOptional(widget.profile.topLogprobs),
    );
    _toolsJsonController = TextEditingController(
      text: widget.profile.toolsJson ?? '',
    );
    _logprobsEnabled = widget.profile.logprobs ?? false;
    _reasoningEffort = widget.profile.reasoningEffort ?? '';
    _toolChoice = widget.profile.toolChoice ?? '';
    _parallelToolCallsMode = _formatNullableBool(
      widget.profile.parallelToolCalls,
    );
  }

  @override
  void didUpdateWidget(covariant _ProviderEditor oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController(_nameController, widget.profile.name);
    _syncController(_apiKeyController, widget.profile.apiKey);
    _syncController(_baseUrlController, widget.profile.baseUrl);
    _syncController(_modelController, widget.profile.model);
    _syncController(
      _temperatureController,
      _formatOptional(widget.profile.temperature),
    );
    _syncController(_topPController, _formatOptional(widget.profile.topP));
    _syncController(_topKController, _formatOptional(widget.profile.topK));
    _syncController(_minPController, _formatOptional(widget.profile.minP));
    _syncController(
      _frequencyPenaltyController,
      _formatOptional(widget.profile.frequencyPenalty),
    );
    _syncController(
      _presencePenaltyController,
      _formatOptional(widget.profile.presencePenalty),
    );
    _syncController(
      _repetitionPenaltyController,
      _formatOptional(widget.profile.repetitionPenalty),
    );
    _syncController(_seedController, _formatOptional(widget.profile.seed));
    _syncController(
      _logitBiasController,
      _formatLogitBias(widget.profile.logitBias),
    );
    _syncController(
      _topLogprobsController,
      _formatOptional(widget.profile.topLogprobs),
    );
    _syncController(_toolsJsonController, widget.profile.toolsJson ?? '');
    _logprobsEnabled = widget.profile.logprobs ?? false;
    _reasoningEffort = widget.profile.reasoningEffort ?? '';
    _toolChoice = widget.profile.toolChoice ?? '';
    _parallelToolCallsMode = _formatNullableBool(
      widget.profile.parallelToolCalls,
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _apiKeyController.dispose();
    _baseUrlController.dispose();
    _modelController.dispose();
    _temperatureController.dispose();
    _topPController.dispose();
    _topKController.dispose();
    _minPController.dispose();
    _frequencyPenaltyController.dispose();
    _presencePenaltyController.dispose();
    _repetitionPenaltyController.dispose();
    _seedController.dispose();
    _logitBiasController.dispose();
    _topLogprobsController.dispose();
    _toolsJsonController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;
    final profile = widget.profile;
    final diagnostics = widget.diagnostics;
    final onDeleteProvider = widget.onDeleteProvider;
    final defaultBaseUrl = ApiDiagnosticsService.fallbackBaseUrl(
      profile.providerType,
    );
    final defaultModel = ApiDiagnosticsService.fallbackModel(
      profile.providerType,
    );
    final contextTokens = ApiDiagnosticsService.fallbackContextTokens(
      profile.providerType,
    );
    final responseTokens = ApiDiagnosticsService.fallbackResponseTokens(
      profile.providerType,
    );
    final supportsOpenAiSampler = switch (profile.providerType) {
      LlmProviderType.openai ||
      LlmProviderType.mimo ||
      LlmProviderType.tokenPlan ||
      LlmProviderType.deepseek => true,
      LlmProviderType.anthropic || LlmProviderType.gemini => false,
    };
    final supportsTopK =
        supportsOpenAiSampler ||
        profile.providerType == LlmProviderType.anthropic ||
        profile.providerType == LlmProviderType.gemini;
    final catalogEntries = diagnostics.modelCatalog.isNotEmpty
        ? diagnostics.modelCatalog
        : widget.modelCatalogSnapshot?.entries ?? const <ModelCatalogEntry>[];
    final showingCachedCatalog =
        diagnostics.modelCatalog.isEmpty && widget.modelCatalogSnapshot != null;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    profile.name,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (!widget.isDefault)
                  IconButton(
                    icon: const Icon(Icons.star_border),
                    tooltip: loc.get('setDefaultProvider'),
                    onPressed: widget.onSetDefault,
                  ),
                if (onDeleteProvider != null)
                  IconButton(
                    icon: const Icon(Icons.delete_outline),
                    tooltip: loc.get('delete'),
                    onPressed: onDeleteProvider,
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${loc.get('defaultEndpoint')}: $defaultBaseUrl\n'
              '${loc.get('defaultModel')}: $defaultModel · '
              '${loc.get('contextWindow')}: ${_formatTokens(contextTokens)} · '
              '${loc.get('responseTokens')}: ${_formatTokens(responseTokens)}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: ValueKey('name_${profile.id}'),
              controller: _nameController,
              decoration: InputDecoration(labelText: loc.get('providerName')),
              onChanged: (val) =>
                  widget.onSaveProvider(_currentProfile().copyWith(name: val)),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<LlmProviderType>(
              initialValue: profile.providerType,
              decoration: InputDecoration(labelText: loc.get('apiFormat')),
              items: LlmProviderType.values.map((type) {
                return DropdownMenuItem(
                  value: type,
                  child: Text(_formatLabel(context, type)),
                );
              }).toList(),
              onChanged: (type) {
                if (type == null) return;
                final updated = _currentProfile().copyWith(
                  providerType: type,
                  baseUrl: ApiDiagnosticsService.fallbackBaseUrl(type),
                  model: ApiDiagnosticsService.fallbackModel(type),
                  contextWindow: ApiDiagnosticsService.fallbackContextTokens(
                    type,
                  ),
                  maxTokens: ApiDiagnosticsService.fallbackResponseTokens(type),
                );
                _syncController(_baseUrlController, updated.baseUrl);
                _syncController(_modelController, updated.model);
                widget.onSaveProvider(updated);
              },
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('key_${profile.id}'),
              controller: _apiKeyController,
              decoration: InputDecoration(labelText: loc.get('apiKey')),
              obscureText: true,
              onChanged: (val) => widget.onSaveProvider(
                _currentProfile().copyWith(apiKey: val),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('endpoint_${profile.id}'),
              controller: _baseUrlController,
              decoration: InputDecoration(labelText: loc.get('endpointUrl')),
              onChanged: (val) => widget.onSaveProvider(
                _currentProfile().copyWith(baseUrl: val),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('model_${profile.id}'),
              controller: _modelController,
              decoration: InputDecoration(labelText: loc.get('modelName')),
              onChanged: (val) =>
                  widget.onSaveProvider(_currentProfile().copyWith(model: val)),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children:
                  ApiDiagnosticsService.fallbackModels(
                    profile.providerType,
                  ).map((model) {
                    return ActionChip(
                      label: Text(model),
                      tooltip: loc.get('applyModel'),
                      onPressed: () => _applyModel(model),
                    );
                  }).toList(),
            ),
            const SizedBox(height: 16),
            Text(
              loc.get('generationControls'),
              style: theme.textTheme.labelLarge,
            ),
            const SizedBox(height: 8),
            _buildSamplerPresetControls(theme, loc),
            const SizedBox(height: 8),
            TextFormField(
              key: ValueKey('temperature_${profile.id}'),
              controller: _temperatureController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: loc.get('temperature'),
                hintText: loc.get('providerDefault'),
              ),
              onChanged: (_) => widget.onSaveProvider(_currentProfile()),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    key: ValueKey('top_p_${profile.id}'),
                    controller: _topPController,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: loc.get('topP'),
                      hintText: loc.get('providerDefault'),
                    ),
                    onChanged: (_) => widget.onSaveProvider(_currentProfile()),
                  ),
                ),
                if (supportsTopK) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('top_k_${profile.id}'),
                      controller: _topKController,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: loc.get('topK'),
                        hintText: loc.get('providerDefault'),
                      ),
                      onChanged: (_) =>
                          widget.onSaveProvider(_currentProfile()),
                    ),
                  ),
                ],
              ],
            ),
            if (supportsOpenAiSampler) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('min_p_${profile.id}'),
                      controller: _minPController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: loc.get('minP'),
                        hintText: loc.get('providerDefault'),
                      ),
                      onChanged: (_) =>
                          widget.onSaveProvider(_currentProfile()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('repetition_penalty_${profile.id}'),
                      controller: _repetitionPenaltyController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: loc.get('repetitionPenalty'),
                        hintText: loc.get('providerDefault'),
                      ),
                      onChanged: (_) =>
                          widget.onSaveProvider(_currentProfile()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('frequency_penalty_${profile.id}'),
                      controller: _frequencyPenaltyController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: loc.get('frequencyPenalty'),
                        hintText: loc.get('providerDefault'),
                      ),
                      onChanged: (_) =>
                          widget.onSaveProvider(_currentProfile()),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextFormField(
                      key: ValueKey('presence_penalty_${profile.id}'),
                      controller: _presencePenaltyController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                        signed: true,
                      ),
                      decoration: InputDecoration(
                        labelText: loc.get('presencePenalty'),
                        hintText: loc.get('providerDefault'),
                      ),
                      onChanged: (_) =>
                          widget.onSaveProvider(_currentProfile()),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey('seed_${profile.id}'),
                controller: _seedController,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: loc.get('seed'),
                  hintText: loc.get('providerDefault'),
                ),
                onChanged: (_) => widget.onSaveProvider(_currentProfile()),
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey('logit_bias_${profile.id}'),
                controller: _logitBiasController,
                minLines: 2,
                maxLines: 4,
                decoration: InputDecoration(
                  labelText: loc.get('logitBias'),
                  hintText: loc.get('logitBiasHint'),
                ),
                onChanged: (_) => widget.onSaveProvider(_currentProfile()),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(loc.get('logprobs')),
                value: _logprobsEnabled,
                onChanged: (value) {
                  setState(() => _logprobsEnabled = value);
                  widget.onSaveProvider(_currentProfile());
                },
              ),
              if (_logprobsEnabled) ...[
                const SizedBox(height: 8),
                TextFormField(
                  key: ValueKey('top_logprobs_${profile.id}'),
                  controller: _topLogprobsController,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: loc.get('topLogprobs'),
                    hintText: loc.get('providerDefault'),
                  ),
                  onChanged: (_) => widget.onSaveProvider(_currentProfile()),
                ),
              ],
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _reasoningEffort.isEmpty
                    ? 'default'
                    : _reasoningEffort,
                decoration: InputDecoration(
                  labelText: loc.get('reasoningEffort'),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'default',
                    child: Text(loc.get('providerDefault')),
                  ),
                  DropdownMenuItem(
                    value: 'minimal',
                    child: Text(loc.get('reasoningEffortMinimal')),
                  ),
                  DropdownMenuItem(
                    value: 'low',
                    child: Text(loc.get('reasoningEffortLow')),
                  ),
                  DropdownMenuItem(
                    value: 'medium',
                    child: Text(loc.get('reasoningEffortMedium')),
                  ),
                  DropdownMenuItem(
                    value: 'high',
                    child: Text(loc.get('reasoningEffortHigh')),
                  ),
                ],
                onChanged: (value) {
                  setState(() {
                    _reasoningEffort = value == null || value == 'default'
                        ? ''
                        : value;
                  });
                  widget.onSaveProvider(_currentProfile());
                },
              ),
              const SizedBox(height: 12),
              Text(
                loc.get('toolCallingControls'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey('tool_choice_${profile.id}_$_toolChoice'),
                initialValue: _toolChoice.isEmpty ? 'default' : _toolChoice,
                decoration: InputDecoration(labelText: loc.get('toolChoice')),
                items: [
                  DropdownMenuItem(
                    value: 'default',
                    child: Text(loc.get('providerDefault')),
                  ),
                  DropdownMenuItem(
                    value: 'auto',
                    child: Text(loc.get('toolChoiceAuto')),
                  ),
                  DropdownMenuItem(
                    value: 'none',
                    child: Text(loc.get('toolChoiceNone')),
                  ),
                  DropdownMenuItem(
                    value: 'required',
                    child: Text(loc.get('toolChoiceRequired')),
                  ),
                ],
                onChanged: (value) {
                  setState(() {
                    _toolChoice = value == null || value == 'default'
                        ? ''
                        : value;
                  });
                  widget.onSaveProvider(_currentProfile());
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: ValueKey(
                  'parallel_tool_calls_${profile.id}_$_parallelToolCallsMode',
                ),
                initialValue: _parallelToolCallsMode.isEmpty
                    ? 'default'
                    : _parallelToolCallsMode,
                decoration: InputDecoration(
                  labelText: loc.get('parallelToolCalls'),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'default',
                    child: Text(loc.get('providerDefault')),
                  ),
                  DropdownMenuItem(
                    value: 'true',
                    child: Text(loc.get('enabled')),
                  ),
                  DropdownMenuItem(
                    value: 'false',
                    child: Text(loc.get('disabled')),
                  ),
                ],
                onChanged: (value) {
                  setState(() {
                    _parallelToolCallsMode = value == null || value == 'default'
                        ? ''
                        : value;
                  });
                  widget.onSaveProvider(_currentProfile());
                },
              ),
              const SizedBox(height: 8),
              TextFormField(
                key: ValueKey('tools_json_${profile.id}'),
                controller: _toolsJsonController,
                minLines: 3,
                maxLines: 8,
                decoration: InputDecoration(
                  labelText: loc.get('toolsJson'),
                  hintText: loc.get('toolsJsonHint'),
                ),
                onChanged: (_) => widget.onSaveProvider(_currentProfile()),
              ),
            ],
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  icon: diagnostics.isTesting
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.wifi_tethering_outlined),
                  label: Text(loc.get('testConnection')),
                  onPressed: diagnostics.isTesting
                      ? null
                      : () => widget.onTestProvider(_currentProfile()),
                ),
                OutlinedButton.icon(
                  icon: diagnostics.isDiscovering
                      ? const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.manage_search_outlined),
                  label: Text(loc.get('discoverModels')),
                  onPressed: diagnostics.isDiscovering
                      ? null
                      : () => widget.onDiscoverModels(_currentProfile()),
                ),
              ],
            ),
            if (diagnostics.connectionMessage != null) ...[
              const SizedBox(height: 8),
              _StatusText(
                ok: diagnostics.connectionOk,
                message: diagnostics.connectionMessage!,
              ),
            ],
            if (diagnostics.discoveryMessage != null) ...[
              const SizedBox(height: 8),
              _StatusText(
                ok: diagnostics.discoveryOk,
                message:
                    '${diagnostics.discoveryMessage!}'
                    '${diagnostics.models.isEmpty ? '' : ' (${diagnostics.models.length})'}',
              ),
            ],
            if (diagnostics.models.isNotEmpty && catalogEntries.isEmpty) ...[
              const SizedBox(height: 8),
              Text(
                loc.get('discoveredModels'),
                style: theme.textTheme.labelLarge,
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: diagnostics.models.take(16).map((model) {
                  return ActionChip(
                    label: Text(model),
                    avatar: const Icon(Icons.check_circle_outline, size: 16),
                    tooltip: loc.get('applyModel'),
                    onPressed: () => _applyModel(model),
                  );
                }).toList(),
              ),
            ],
            if (catalogEntries.isNotEmpty) ...[
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      showingCachedCatalog
                          ? loc.get('cachedModelCatalog')
                          : loc.get('discoveredModelCatalog'),
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  if (widget.modelCatalogSnapshot != null)
                    Text(
                      loc
                          .get('modelCatalogUpdated')
                          .replaceAll(
                            '{time}',
                            _formatDateTime(
                              widget.modelCatalogSnapshot!.fetchedAt,
                            ),
                          ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: catalogEntries.take(16).map((entry) {
                  return _ModelCatalogChip(
                    entry: entry,
                    onPressed: () => _applyCatalogEntry(entry),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildSamplerPresetControls(ThemeData theme, AppLocalizations loc) {
    final selectedPreset = widget.samplerPresets
        .where((preset) => preset.id == _selectedSamplerPresetId)
        .firstOrNull;
    final selectedValue = selectedPreset?.id ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          key: ValueKey(
            'sampler_${widget.profile.id}_${selectedValue}_${widget.samplerPresets.length}',
          ),
          initialValue: selectedValue,
          decoration: InputDecoration(labelText: loc.get('samplerPreset')),
          items: [
            DropdownMenuItem(
              value: '',
              child: Text(loc.get('selectSamplerPreset')),
            ),
            ...widget.samplerPresets.map(
              (preset) => DropdownMenuItem(
                value: preset.id,
                child: Text(preset.name, overflow: TextOverflow.ellipsis),
              ),
            ),
          ],
          onChanged: (value) {
            if (value == null || value.isEmpty) {
              setState(() => _selectedSamplerPresetId = null);
              return;
            }
            final preset = widget.samplerPresets.firstWhere(
              (item) => item.id == value,
              orElse: () => widget.samplerPresets.first,
            );
            _applySamplerPreset(preset);
          },
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.save_outlined),
              label: Text(loc.get('saveSamplerPreset')),
              onPressed: _saveCurrentAsSamplerPreset,
            ),
            if (selectedPreset != null && !selectedPreset.isBuiltIn)
              OutlinedButton.icon(
                icon: const Icon(Icons.delete_outline),
                label: Text(loc.get('deleteSamplerPreset')),
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                onPressed: () {
                  widget.onDeleteSamplerPreset(selectedPreset.id);
                  setState(() => _selectedSamplerPresetId = null);
                },
              ),
          ],
        ),
      ],
    );
  }

  LlmProviderProfile _currentProfile() {
    final topLogprobs = _logprobsEnabled
        ? _parseNullableInt(_topLogprobsController.text)
        : null;
    return LlmProviderProfile(
      id: widget.profile.id,
      name: _nameController.text,
      providerType: widget.profile.providerType,
      apiKey: _apiKeyController.text,
      baseUrl: _baseUrlController.text,
      model: _modelController.text,
      contextWindow: widget.profile.contextWindow,
      maxTokens: widget.profile.maxTokens,
      isBuiltIn: widget.profile.isBuiltIn,
      temperature: _parseNullableDouble(_temperatureController.text),
      topP: _parseNullableDouble(_topPController.text),
      topK: _parseNullableInt(_topKController.text),
      minP: _parseNullableDouble(_minPController.text),
      frequencyPenalty: _parseNullableDouble(_frequencyPenaltyController.text),
      presencePenalty: _parseNullableDouble(_presencePenaltyController.text),
      repetitionPenalty: _parseNullableDouble(
        _repetitionPenaltyController.text,
      ),
      seed: _parseNullableInt(_seedController.text),
      logitBias: _parseLogitBias(_logitBiasController.text),
      logprobs: _logprobsEnabled ? true : null,
      topLogprobs: topLogprobs?.clamp(0, 20).toInt(),
      reasoningEffort: _reasoningEffort.trim().isEmpty
          ? null
          : _reasoningEffort,
      toolChoice: _toolChoice.trim().isEmpty ? null : _toolChoice,
      parallelToolCalls: _parseNullableBool(_parallelToolCallsMode),
      toolsJson: _toolsJsonController.text.trim().isEmpty
          ? null
          : _toolsJsonController.text.trim(),
    );
  }

  Future<void> _saveCurrentAsSamplerPreset() async {
    final loc = AppLocalizations.of(context)!;
    final controller = TextEditingController(
      text: '${widget.profile.name} ${loc.get('samplerPreset')}',
    );
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(loc.get('saveSamplerPreset')),
          content: TextField(
            controller: controller,
            decoration: InputDecoration(
              labelText: loc.get('samplerPresetName'),
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(loc.get('cancel')),
            ),
            FilledButton(
              onPressed: () =>
                  Navigator.pop(dialogContext, controller.text.trim()),
              child: Text(loc.get('save')),
            ),
          ],
        );
      },
    ).whenComplete(controller.dispose);

    final trimmed = name?.trim();
    if (trimmed == null || trimmed.isEmpty || !mounted) return;
    final preset = SamplerPreset.fromProfile(
      _currentProfile(),
      id: 'sampler_${DateTime.now().millisecondsSinceEpoch}',
      name: trimmed,
    );
    widget.onAddSamplerPreset(preset);
    setState(() => _selectedSamplerPresetId = preset.id);
  }

  void _applySamplerPreset(SamplerPreset preset) {
    final updated = preset.applyToProfile(_currentProfile());
    _syncController(
      _temperatureController,
      _formatOptional(updated.temperature),
    );
    _syncController(_topPController, _formatOptional(updated.topP));
    _syncController(_topKController, _formatOptional(updated.topK));
    _syncController(_minPController, _formatOptional(updated.minP));
    _syncController(
      _frequencyPenaltyController,
      _formatOptional(updated.frequencyPenalty),
    );
    _syncController(
      _presencePenaltyController,
      _formatOptional(updated.presencePenalty),
    );
    _syncController(
      _repetitionPenaltyController,
      _formatOptional(updated.repetitionPenalty),
    );
    _syncController(_seedController, _formatOptional(updated.seed));
    _syncController(_logitBiasController, _formatLogitBias(updated.logitBias));
    _syncController(
      _topLogprobsController,
      _formatOptional(updated.topLogprobs),
    );
    setState(() {
      _selectedSamplerPresetId = preset.id;
      _logprobsEnabled = updated.logprobs ?? false;
      _reasoningEffort = updated.reasoningEffort ?? '';
    });
    widget.onSaveProvider(updated);
  }

  void _applyModel(String model) {
    _syncController(_modelController, model);
    widget.onSaveProvider(_currentProfile().copyWith(model: model));
  }

  void _applyCatalogEntry(ModelCatalogEntry entry) {
    _syncController(_modelController, entry.id);
    widget.onSaveProvider(
      _currentProfile().copyWith(
        model: entry.id,
        contextWindow: entry.contextWindow ?? widget.profile.contextWindow,
      ),
    );
  }

  void _syncController(TextEditingController controller, String value) {
    if (controller.text == value) return;
    controller.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: value.length),
    );
  }

  String _formatOptional(Object? value) => value?.toString() ?? '';

  String _formatNullableBool(bool? value) {
    if (value == null) return '';
    return value ? 'true' : 'false';
  }

  String _formatLogitBias(Map<String, double> value) {
    final entries = value.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return entries.map((entry) => '${entry.key}=${entry.value}').join('\n');
  }

  double? _parseNullableDouble(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return double.tryParse(trimmed);
  }

  int? _parseNullableInt(String value) {
    final trimmed = value.trim();
    if (trimmed.isEmpty) return null;
    return int.tryParse(trimmed);
  }

  bool? _parseNullableBool(String value) {
    final trimmed = value.trim().toLowerCase();
    if (trimmed.isEmpty) return null;
    if (trimmed == 'true') return true;
    if (trimmed == 'false') return false;
    return null;
  }

  Map<String, double> _parseLogitBias(String value) {
    final result = <String, double>{};
    for (final line in value.split(RegExp(r'\r?\n'))) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) continue;
      final separator = trimmed.contains('=') ? '=' : ':';
      final parts = trimmed.split(separator);
      if (parts.length < 2) continue;
      final token = parts.first.trim();
      final bias = double.tryParse(parts.sublist(1).join(separator).trim());
      if (token.isEmpty || bias == null) continue;
      result[token] = bias;
    }
    return result;
  }

  String _formatLabel(BuildContext context, LlmProviderType type) {
    final loc = AppLocalizations.of(context)!;
    return switch (type) {
      LlmProviderType.openai => loc.get('openaiCompatibleFormat'),
      LlmProviderType.anthropic => loc.get('anthropicCompatibleFormat'),
      LlmProviderType.gemini => loc.get('geminiCompatibleFormat'),
      LlmProviderType.mimo => loc.get('mimoCompatibleFormat'),
      LlmProviderType.tokenPlan => loc.get('tokenPlanCompatibleFormat'),
      LlmProviderType.deepseek => loc.get('deepseekCompatibleFormat'),
    };
  }

  String _formatTokens(int tokens) {
    if (tokens >= 1000000) {
      final millions = tokens / 1000000;
      return '${millions.toStringAsFixed(millions == millions.roundToDouble() ? 0 : 1)}M';
    }
    if (tokens >= 1000) {
      final thousands = tokens / 1000;
      return '${thousands.toStringAsFixed(thousands == thousands.roundToDouble() ? 0 : 1)}K';
    }
    return tokens.toString();
  }

  String _formatDateTime(DateTime value) {
    final local = value.toLocal();
    String two(int item) => item.toString().padLeft(2, '0');
    return '${local.year}-${two(local.month)}-${two(local.day)} '
        '${two(local.hour)}:${two(local.minute)}';
  }
}

class _ModelCatalogChip extends StatelessWidget {
  final ModelCatalogEntry entry;
  final VoidCallback onPressed;

  const _ModelCatalogChip({required this.entry, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context)!;
    final label = entry.displayName == null || entry.displayName == entry.id
        ? entry.id
        : '${entry.displayName} · ${entry.id}';
    final subtitle = _subtitle(context, entry);
    return ActionChip(
      avatar: const Icon(Icons.storage_outlined, size: 16),
      tooltip: loc.get('applyModel'),
      onPressed: onPressed,
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 260),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            if (subtitle.isNotEmpty)
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }

  String _subtitle(BuildContext context, ModelCatalogEntry entry) {
    final loc = AppLocalizations.of(context)!;
    final parts = <String>[];
    if (entry.contextWindow != null) {
      parts.add(
        loc
            .get('modelContextTokens')
            .replaceAll('{count}', _formatTokens(entry.contextWindow!)),
      );
    }
    if (entry.promptPricePerMillion != null) {
      parts.add(
        loc
            .get('modelPromptPrice')
            .replaceAll('{price}', _formatPrice(entry.promptPricePerMillion!)),
      );
    }
    if (entry.completionPricePerMillion != null) {
      parts.add(
        loc
            .get('modelCompletionPrice')
            .replaceAll(
              '{price}',
              _formatPrice(entry.completionPricePerMillion!),
            ),
      );
    }
    if (entry.providerName != null && entry.providerName!.trim().isNotEmpty) {
      parts.add(entry.providerName!.trim());
    }
    return parts.join(' · ');
  }

  String _formatTokens(int tokens) {
    if (tokens >= 1000000) {
      final millions = tokens / 1000000;
      return '${millions.toStringAsFixed(millions == millions.roundToDouble() ? 0 : 1)}M';
    }
    if (tokens >= 1000) {
      final thousands = tokens / 1000;
      return '${thousands.toStringAsFixed(thousands == thousands.roundToDouble() ? 0 : 1)}K';
    }
    return tokens.toString();
  }

  String _formatPrice(double value) {
    if (value == value.roundToDouble()) return value.toStringAsFixed(0);
    if (value >= 1) return value.toStringAsFixed(2);
    return value.toStringAsPrecision(2);
  }
}

class _StatusText extends StatelessWidget {
  final bool? ok;
  final String message;

  const _StatusText({required this.ok, required this.message});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = ok == true
        ? theme.colorScheme.primary
        : theme.colorScheme.error;
    final icon = ok == true ? Icons.check_circle_outline : Icons.error_outline;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            message,
            style: theme.textTheme.bodySmall?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
