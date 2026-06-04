import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:file_picker/file_picker.dart';
import '../../../core/di/injection.dart';
import '../../../core/utils/file_saver/file_saver.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../data/datasources/local/export_service.dart';
import '../../../domain/entities/prompt_preset.dart';
import '../../common/widgets/responsive_layout.dart';
import '../home/bloc/home_bloc.dart';
import 'bloc/settings_bloc.dart';
import 'widgets/api_config_section.dart';
import 'widgets/theme_section.dart';
import 'widgets/data_section.dart';
import 'widgets/media_asset_section.dart';
import 'widgets/persona_section.dart';
import 'widgets/prompt_preset_section.dart';
import 'widgets/quick_reply_section.dart';
import 'widgets/text_replacement_section.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  void _clearDatabase(BuildContext context) async {
    final theme = Theme.of(context);
    final loc = AppLocalizations.of(context)!;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.get('clearDataConfirmTitle')),
        content: Text(loc.get('clearDataConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(loc.get('cancel')),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: theme.colorScheme.errorContainer,
            ),
            onPressed: () => Navigator.pop(context, true),
            child: Text(
              loc.get('delete'),
              style: TextStyle(color: theme.colorScheme.onErrorContainer),
            ),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      try {
        await getIt<ExportService>().clearAllData();
        if (context.mounted) {
          context.read<HomeBloc>().add(LoadCharacters());
          context.read<SettingsBloc>().add(LoadSettings());
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(loc.get('clearSuccess'))));
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${loc.get('clearDataFailed')}: $e')),
          );
        }
      }
    }
  }

  void _exportDatabase(BuildContext context) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final exportService = getIt<ExportService>();
      final json = await exportService.exportBackup();
      final fileName =
          'playbook_backup_${DateTime.now().millisecondsSinceEpoch}.json';
      await saveFileContent(json, fileName);
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(loc.get('exportSuccess'))));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${loc.get('exportBackupFailed')}: $e')),
        );
      }
    }
  }

  void _importDatabase(BuildContext context) async {
    final loc = AppLocalizations.of(context)!;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(loc.get('importConfirmTitle')),
        content: Text(loc.get('importConfirm')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(loc.get('cancel')),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(loc.get('importBackup')),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );

      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      String content;
      if (file.bytes != null) {
        content = utf8.decode(file.bytes!);
      } else if (file.path != null) {
        content = await File(file.path!).readAsString();
      } else {
        throw Exception(loc.get('fileReadFailed'));
      }

      final exportService = getIt<ExportService>();
      await exportService.importBackup(content);

      if (context.mounted) {
        context.read<HomeBloc>().add(LoadCharacters());
        context.read<SettingsBloc>().add(LoadSettings());

        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(loc.get('importSuccess'))));
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${loc.get('importBackupFailed')}: $e')),
        );
      }
    }
  }

  void _exportSettingsSnapshot(BuildContext context) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final exportService = getIt<ExportService>();
      final json = await exportService.exportSettingsSnapshot();
      final fileName =
          'playbook_settings_${DateTime.now().millisecondsSinceEpoch}.json';
      await saveFileContent(json, fileName);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(loc.get('exportSettingsSnapshotSuccess'))),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${loc.get('exportSettingsSnapshotFailed')}: $e'),
          ),
        );
      }
    }
  }

  void _importSettingsSnapshot(BuildContext context) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final content = file.bytes != null
          ? utf8.decode(file.bytes!)
          : file.path != null
          ? await File(file.path!).readAsString()
          : throw Exception(loc.get('fileReadFailed'));

      final exportService = getIt<ExportService>();
      await exportService.importSettingsSnapshot(content);

      if (context.mounted) {
        context.read<SettingsBloc>().add(LoadSettings());
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(loc.get('importSettingsSnapshotSuccess'))),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${loc.get('importSettingsSnapshotFailed')}: $e'),
          ),
        );
      }
    }
  }

  void _exportPromptPreset(BuildContext context, PromptPreset preset) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final fileName =
          'playbook_prompt_preset_${DateTime.now().millisecondsSinceEpoch}.json';
      await saveFileContent(preset.toPrettyJson(), fileName);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(loc.get('exportPromptPresetSuccess'))),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${loc.get('exportPromptPresetFailed')}: $e')),
        );
      }
    }
  }

  void _importPromptPreset(BuildContext context) async {
    final loc = AppLocalizations.of(context)!;
    try {
      final result = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json'],
      );
      if (result == null || result.files.isEmpty) return;

      final file = result.files.first;
      final content = file.bytes != null
          ? utf8.decode(file.bytes!)
          : file.path != null
          ? await File(file.path!).readAsString()
          : throw Exception(loc.get('fileReadFailed'));

      var preset = PromptPreset.fromJsonString(
        content,
      ).copyWith(isBuiltIn: false);
      if (!context.mounted) return;
      final state = context.read<SettingsBloc>().state;
      if (state is SettingsLoaded &&
          state.promptPresets.any((item) => item.id == preset.id)) {
        preset = preset.copyWith(
          id: 'prompt_${DateTime.now().millisecondsSinceEpoch}',
        );
      }

      context.read<SettingsBloc>().add(AddPromptPreset(preset));
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(loc.get('importPromptPresetSuccess'))),
      );
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('${loc.get('importPromptPresetFailed')}: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SettingsBloc, SettingsState>(
      builder: (context, state) {
        final theme = Theme.of(context);
        final loc = AppLocalizations.of(context)!;
        final bloc = context.read<SettingsBloc>();

        if (state is SettingsLoading) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }

        if (state is SettingsError) {
          return Scaffold(
            appBar: AppBar(title: Text(loc.get('settings'))),
            body: Center(
              child: Text(
                state.message,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          );
        }

        if (state is SettingsLoaded) {
          return ResponsiveLayout(
            mobileBody: _buildMobileBody(context, state, bloc, theme),
            desktopBody: _buildDesktopBody(context, state, bloc, theme),
          );
        }

        return Scaffold(body: Center(child: Text(loc.get('initialState'))));
      },
    );
  }

  Widget _buildMobileBody(
    BuildContext context,
    SettingsLoaded state,
    SettingsBloc bloc,
    ThemeData theme,
  ) {
    final loc = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(loc.get('settings'))),
      body: _buildSettingsList(context, state, bloc),
    );
  }

  Widget _buildDesktopBody(
    BuildContext context,
    SettingsLoaded state,
    SettingsBloc bloc,
    ThemeData theme,
  ) {
    final loc = AppLocalizations.of(context)!;
    return Scaffold(
      appBar: AppBar(title: Text(loc.get('settings'))),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: _buildSettingsList(context, state, bloc),
        ),
      ),
    );
  }

  Widget _buildSettingsList(
    BuildContext context,
    SettingsLoaded state,
    SettingsBloc bloc,
  ) {
    return ListView(
      padding: const EdgeInsets.all(16.0),
      children: [
        ApiConfigSection(
          providerProfiles: state.providerProfiles,
          defaultProviderProfileId: state.defaultProviderProfileId,
          samplerPresets: state.samplerPresets,
          diagnostics: state.diagnostics,
          modelCatalogSnapshots: state.modelCatalogSnapshots,
          onSaveProvider: (profile) {
            bloc.add(SaveProviderProfile(profile));
          },
          onAddProvider: (profile) {
            bloc.add(AddProviderProfile(profile));
          },
          onDeleteProvider: (id) {
            bloc.add(DeleteProviderProfile(id));
          },
          onSetDefaultProvider: (id) {
            bloc.add(SetDefaultProviderProfile(id));
          },
          onAddSamplerPreset: (preset) {
            bloc.add(AddSamplerPreset(preset));
          },
          onDeleteSamplerPreset: (id) {
            bloc.add(DeleteSamplerPreset(id));
          },
          onTestProvider: (profile) {
            bloc.add(TestProviderConnection(profile));
          },
          onDiscoverModels: (profile) {
            bloc.add(DiscoverProviderModels(profile));
          },
        ),
        const SizedBox(height: 16),
        PromptPresetSection(
          promptPresets: state.promptPresets,
          defaultPromptPresetId: state.defaultPromptPresetId,
          onSavePreset: (preset) {
            bloc.add(SavePromptPreset(preset));
          },
          onAddPreset: (preset) {
            bloc.add(AddPromptPreset(preset));
          },
          onDeletePreset: (id) {
            bloc.add(DeletePromptPreset(id));
          },
          onSetDefaultPreset: (id) {
            bloc.add(SetDefaultPromptPreset(id));
          },
          onExportPreset: (preset) => _exportPromptPreset(context, preset),
          onImportPreset: () => _importPromptPreset(context),
        ),
        const SizedBox(height: 16),
        QuickReplySection(
          quickReplies: state.quickReplies,
          onSaveReply: (reply) {
            bloc.add(SaveQuickReply(reply));
          },
          onAddReply: (reply) {
            bloc.add(AddQuickReply(reply));
          },
          onDeleteReply: (id) {
            bloc.add(DeleteQuickReply(id));
          },
        ),
        const SizedBox(height: 16),
        TextReplacementSection(
          rules: state.textReplacementRules,
          onSaveRule: (rule) {
            bloc.add(SaveTextReplacementRule(rule));
          },
          onAddRule: (rule) {
            bloc.add(AddTextReplacementRule(rule));
          },
          onDeleteRule: (id) {
            bloc.add(DeleteTextReplacementRule(id));
          },
        ),
        const SizedBox(height: 16),
        PersonaSection(
          personas: state.personas,
          defaultPersonaId: state.defaultPersonaId,
          onSavePersona: (persona) {
            bloc.add(SavePersona(persona));
          },
          onAddPersona: (persona) {
            bloc.add(AddPersona(persona));
          },
          onDeletePersona: (id) {
            bloc.add(DeletePersona(id));
          },
          onSetDefaultPersona: (id) {
            bloc.add(SetDefaultPersona(id));
          },
        ),
        const SizedBox(height: 16),
        MediaAssetSection(
          assets: state.mediaAssets,
          onAddAsset: (asset) {
            bloc.add(AddMediaAsset(asset));
          },
          onSaveAsset: (asset) {
            bloc.add(SaveMediaAsset(asset));
          },
          onDeleteAsset: (id) {
            bloc.add(DeleteMediaAsset(id));
          },
        ),
        const SizedBox(height: 16),
        ThemeSection(
          values: state.values,
          onUpdateSetting: (key, val) {
            bloc.add(UpdateStringSetting(key: key, value: val));
          },
        ),
        const SizedBox(height: 16),
        DataSection(
          values: state.values,
          onUpdateSetting: (key, val) {
            bloc.add(UpdateStringSetting(key: key, value: val));
          },
          onClearAllData: () => _clearDatabase(context),
          onExportData: () => _exportDatabase(context),
          onImportData: () => _importDatabase(context),
          onExportSettingsSnapshot: () => _exportSettingsSnapshot(context),
          onImportSettingsSnapshot: () => _importSettingsSnapshot(context),
        ),
      ],
    );
  }
}
