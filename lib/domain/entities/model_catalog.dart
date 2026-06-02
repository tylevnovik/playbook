import 'package:equatable/equatable.dart';

import 'llm_config.dart';

class ModelCatalogEntry extends Equatable {
  final String id;
  final String? displayName;
  final int? contextWindow;
  final double? promptPricePerMillion;
  final double? completionPricePerMillion;
  final String? providerName;

  const ModelCatalogEntry({
    required this.id,
    this.displayName,
    this.contextWindow,
    this.promptPricePerMillion,
    this.completionPricePerMillion,
    this.providerName,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'display_name': displayName,
      'context_window': contextWindow,
      'prompt_price_per_million': promptPricePerMillion,
      'completion_price_per_million': completionPricePerMillion,
      'provider_name': providerName,
    };
  }

  static ModelCatalogEntry fromJson(Map<String, dynamic> json) {
    return ModelCatalogEntry(
      id: json['id'] as String? ?? '',
      displayName: json['display_name'] as String?,
      contextWindow: _readInt(json['context_window']),
      promptPricePerMillion: _readDouble(json['prompt_price_per_million']),
      completionPricePerMillion: _readDouble(
        json['completion_price_per_million'],
      ),
      providerName: json['provider_name'] as String?,
    );
  }

  @override
  List<Object?> get props => [
    id,
    displayName,
    contextWindow,
    promptPricePerMillion,
    completionPricePerMillion,
    providerName,
  ];
}

class ModelCatalogSnapshot extends Equatable {
  final String providerProfileId;
  final LlmProviderType providerType;
  final String baseUrl;
  final DateTime fetchedAt;
  final List<ModelCatalogEntry> entries;

  const ModelCatalogSnapshot({
    required this.providerProfileId,
    required this.providerType,
    required this.baseUrl,
    required this.fetchedAt,
    required this.entries,
  });

  Map<String, dynamic> toJson() {
    return {
      'provider_profile_id': providerProfileId,
      'provider_type': providerType.name,
      'base_url': baseUrl,
      'fetched_at': fetchedAt.toIso8601String(),
      'entries': entries.map((entry) => entry.toJson()).toList(),
    };
  }

  static ModelCatalogSnapshot fromJson(Map<String, dynamic> json) {
    final typeName = json['provider_type'] as String? ?? 'openai';
    return ModelCatalogSnapshot(
      providerProfileId: json['provider_profile_id'] as String? ?? '',
      providerType: LlmProviderType.values.firstWhere(
        (type) => type.name == typeName,
        orElse: () => LlmProviderType.openai,
      ),
      baseUrl: json['base_url'] as String? ?? '',
      fetchedAt:
          DateTime.tryParse(json['fetched_at'] as String? ?? '') ??
          DateTime.now(),
      entries: (json['entries'] as List? ?? const [])
          .whereType<Map>()
          .map(
            (entry) =>
                ModelCatalogEntry.fromJson(Map<String, dynamic>.from(entry)),
          )
          .where((entry) => entry.id.trim().isNotEmpty)
          .toList(),
    );
  }

  @override
  List<Object?> get props => [
    providerProfileId,
    providerType,
    baseUrl,
    fetchedAt,
    entries,
  ];
}

int? _readInt(Object? value) {
  if (value is int) return value;
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value);
  return null;
}

double? _readDouble(Object? value) {
  if (value is double) return value;
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value);
  return null;
}
