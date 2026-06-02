import 'package:dio/dio.dart';

import '../../core/constants/app_constants.dart';
import '../../domain/entities/llm_config.dart';
import '../../domain/entities/model_catalog.dart';

class ApiDiagnosticsResult {
  final bool success;
  final String message;
  final List<String> models;
  final List<ModelCatalogEntry> modelCatalog;

  const ApiDiagnosticsResult({
    required this.success,
    required this.message,
    this.models = const [],
    this.modelCatalog = const [],
  });
}

class ApiDiagnosticsService {
  final Dio _dio;

  ApiDiagnosticsService({Dio? dio})
    : _dio =
          dio ??
          Dio(
            BaseOptions(
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 12),
              validateStatus: (status) => status != null && status < 500,
            ),
          );

  Future<ApiDiagnosticsResult> testConnection({
    required LlmProviderType providerType,
    required String apiKey,
    required String baseUrl,
    required String model,
  }) async {
    if (apiKey.trim().isEmpty) {
      return const ApiDiagnosticsResult(
        success: false,
        message: 'API Key is required.',
      );
    }
    if (model.trim().isEmpty) {
      return const ApiDiagnosticsResult(
        success: false,
        message: 'Model name is required.',
      );
    }

    try {
      final response = switch (providerType) {
        LlmProviderType.openai ||
        LlmProviderType.mimo ||
        LlmProviderType.tokenPlan ||
        LlmProviderType.deepseek => await _dio.get(
          _joinOpenAiCompatiblePath(baseUrl, 'models'),
          options: Options(headers: _openAiHeaders(apiKey)),
        ),
        LlmProviderType.anthropic => await _dio.get(
          _joinVersionedPath(
            baseUrl,
            '/v1/models/${Uri.encodeComponent(model)}',
          ),
          options: Options(headers: _anthropicHeaders(apiKey)),
        ),
        LlmProviderType.gemini => await _dio.get(
          _joinPath(
            baseUrl,
            '/${_geminiModelPath(model)}?key=${Uri.encodeComponent(apiKey)}',
          ),
        ),
      };

      if ((response.statusCode ?? 0) >= 200 &&
          (response.statusCode ?? 0) < 300) {
        return const ApiDiagnosticsResult(
          success: true,
          message: 'Connection OK.',
        );
      }

      return ApiDiagnosticsResult(
        success: false,
        message: _responseMessage(response),
      );
    } on DioException catch (e) {
      return ApiDiagnosticsResult(success: false, message: _dioMessage(e));
    } catch (e) {
      return ApiDiagnosticsResult(success: false, message: e.toString());
    }
  }

  Future<ApiDiagnosticsResult> discoverModels({
    required LlmProviderType providerType,
    required String apiKey,
    required String baseUrl,
  }) async {
    if (apiKey.trim().isEmpty) {
      return const ApiDiagnosticsResult(
        success: false,
        message: 'API Key is required.',
      );
    }

    try {
      final response = switch (providerType) {
        LlmProviderType.openai ||
        LlmProviderType.mimo ||
        LlmProviderType.tokenPlan ||
        LlmProviderType.deepseek => await _dio.get(
          _joinOpenAiCompatiblePath(baseUrl, 'models'),
          options: Options(headers: _openAiHeaders(apiKey)),
        ),
        LlmProviderType.anthropic => await _dio.get(
          _joinVersionedPath(baseUrl, '/v1/models'),
          options: Options(headers: _anthropicHeaders(apiKey)),
        ),
        LlmProviderType.gemini => await _dio.get(
          _joinPath(
            baseUrl,
            '/models?key=${Uri.encodeComponent(apiKey)}&pageSize=1000',
          ),
        ),
      };

      if ((response.statusCode ?? 0) < 200 ||
          (response.statusCode ?? 0) >= 300) {
        return ApiDiagnosticsResult(
          success: false,
          message: _responseMessage(response),
        );
      }

      final modelCatalog = parseModelCatalogForProvider(
        providerType,
        response.data,
      );
      final models = modelCatalog.isNotEmpty
          ? modelCatalog.map((entry) => entry.id).toSet().toList()
          : switch (providerType) {
              LlmProviderType.openai ||
              LlmProviderType.mimo ||
              LlmProviderType.tokenPlan ||
              LlmProviderType.deepseek => _parseOpenAiModels(response.data),
              LlmProviderType.anthropic => _parseAnthropicModels(response.data),
              LlmProviderType.gemini => _parseGeminiModels(response.data),
            };

      if (models.isEmpty) {
        return const ApiDiagnosticsResult(
          success: false,
          message: 'No compatible text models were returned.',
        );
      }

      return ApiDiagnosticsResult(
        success: true,
        message: 'Models discovered.',
        models: models,
        modelCatalog: modelCatalog,
      );
    } on DioException catch (e) {
      return ApiDiagnosticsResult(success: false, message: _dioMessage(e));
    } catch (e) {
      return ApiDiagnosticsResult(success: false, message: e.toString());
    }
  }

  static String fallbackBaseUrl(LlmProviderType providerType) {
    return switch (providerType) {
      LlmProviderType.openai => AppConstants.defaultOpenaiBaseUrl,
      LlmProviderType.anthropic => AppConstants.defaultAnthropicBaseUrl,
      LlmProviderType.gemini => AppConstants.defaultGeminiBaseUrl,
      LlmProviderType.mimo => AppConstants.defaultMimoBaseUrl,
      LlmProviderType.tokenPlan => AppConstants.defaultTokenPlanBaseUrl,
      LlmProviderType.deepseek => AppConstants.defaultDeepseekBaseUrl,
    };
  }

  static String fallbackModel(LlmProviderType providerType) {
    return switch (providerType) {
      LlmProviderType.openai => AppConstants.defaultOpenaiModel,
      LlmProviderType.anthropic => AppConstants.defaultAnthropicModel,
      LlmProviderType.gemini => AppConstants.defaultGeminiModel,
      LlmProviderType.mimo => AppConstants.defaultMimoModel,
      LlmProviderType.tokenPlan => AppConstants.defaultTokenPlanModel,
      LlmProviderType.deepseek => AppConstants.defaultDeepseekModel,
    };
  }

  static List<String> fallbackModels(LlmProviderType providerType) {
    return switch (providerType) {
      LlmProviderType.openai => const [
        'gpt-5.5',
        'gpt-5.4',
        'gpt-5.4-mini',
        'gpt-5.4-nano',
      ],
      LlmProviderType.anthropic => const [
        'claude-opus-4-7',
        'claude-sonnet-4-6',
        'claude-haiku-4-5',
      ],
      LlmProviderType.gemini => const [
        'gemini-3.5-flash',
        'gemini-3.1-pro',
        'gemini-3.1-flash',
      ],
      LlmProviderType.mimo => const [
        'mimo-v2.5-pro',
        'mimo-v2.5',
        'mimo-v2-pro',
        'mimo-v2-flash',
        'mimo-v2-omni',
      ],
      LlmProviderType.tokenPlan => const [
        'mimo-v2.5-pro',
        'mimo-v2.5',
        'mimo-v2-pro',
        'mimo-v2-flash',
        'mimo-v2-omni',
      ],
      LlmProviderType.deepseek => const [
        'deepseek-v4-pro',
        'deepseek-v4-flash',
      ],
    };
  }

  static int fallbackContextTokens(LlmProviderType providerType) {
    return switch (providerType) {
      LlmProviderType.openai => AppConstants.defaultOpenaiContextTokens,
      LlmProviderType.anthropic => AppConstants.defaultAnthropicContextTokens,
      LlmProviderType.gemini => AppConstants.defaultGeminiContextTokens,
      LlmProviderType.mimo => AppConstants.defaultMimoContextTokens,
      LlmProviderType.tokenPlan => AppConstants.defaultTokenPlanContextTokens,
      LlmProviderType.deepseek => AppConstants.defaultDeepseekContextTokens,
    };
  }

  static int fallbackResponseTokens(LlmProviderType providerType) {
    return switch (providerType) {
      LlmProviderType.openai => AppConstants.defaultOpenaiMaxResponseTokens,
      LlmProviderType.anthropic =>
        AppConstants.defaultAnthropicMaxResponseTokens,
      LlmProviderType.gemini => AppConstants.defaultGeminiMaxResponseTokens,
      LlmProviderType.mimo => AppConstants.defaultMimoMaxResponseTokens,
      LlmProviderType.tokenPlan =>
        AppConstants.defaultTokenPlanMaxResponseTokens,
      LlmProviderType.deepseek => AppConstants.defaultDeepseekMaxResponseTokens,
    };
  }

  static List<ModelCatalogEntry> parseModelCatalogForProvider(
    LlmProviderType providerType,
    dynamic data,
  ) {
    return switch (providerType) {
      LlmProviderType.openai ||
      LlmProviderType.mimo ||
      LlmProviderType.tokenPlan ||
      LlmProviderType.deepseek => _parseOpenAiModelCatalog(data),
      LlmProviderType.anthropic => _parseAnthropicModelCatalog(data),
      LlmProviderType.gemini => _parseGeminiModelCatalog(data),
    };
  }

  static String _joinVersionedPath(String baseUrl, String path) {
    final normalized = _withoutTrailingSlash(baseUrl);
    if (normalized.endsWith('/v1') && path.startsWith('/v1/')) {
      return '$normalized${path.substring(3)}';
    }
    return _joinPath(normalized, path);
  }

  static String _joinOpenAiCompatiblePath(String baseUrl, String path) {
    final normalized = _withoutTrailingSlash(baseUrl);
    final normalizedPath = path.startsWith('/') ? path.substring(1) : path;
    if (_looksOpenAiVersioned(normalized)) {
      return '$normalized/$normalizedPath';
    }
    return '$normalized/v1/$normalizedPath';
  }

  static String _joinPath(String baseUrl, String path) {
    final normalized = _withoutTrailingSlash(baseUrl);
    final normalizedPath = path.startsWith('/') ? path : '/$path';
    return '$normalized$normalizedPath';
  }

  static String _withoutTrailingSlash(String value) {
    final trimmed = value.trim();
    return trimmed.endsWith('/')
        ? trimmed.replaceFirst(RegExp(r'/+$'), '')
        : trimmed;
  }

  static bool _looksOpenAiVersioned(String baseUrl) {
    final uri = Uri.tryParse(baseUrl);
    final path = uri?.path.toLowerCase() ?? baseUrl.toLowerCase();
    return path.endsWith('/v1') ||
        path.contains('/v1/') ||
        path.endsWith('/openai') ||
        path.contains('/openai/');
  }

  static String _geminiModelPath(String model) {
    final trimmed = model.trim();
    return trimmed.startsWith('models/') ? trimmed : 'models/$trimmed';
  }

  static Map<String, String> _openAiHeaders(String apiKey) => {
    'Authorization': 'Bearer $apiKey',
    'Content-Type': 'application/json',
  };

  static Map<String, String> _anthropicHeaders(String apiKey) => {
    'x-api-key': apiKey,
    'anthropic-version': '2023-06-01',
    'Content-Type': 'application/json',
  };

  static List<String> _parseOpenAiModels(dynamic data) {
    if (data is! Map || data['data'] is! List) return const [];
    return (data['data'] as List)
        .whereType<Map>()
        .map((model) => model['id'])
        .whereType<String>()
        .where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList();
  }

  static List<ModelCatalogEntry> _parseOpenAiModelCatalog(dynamic data) {
    if (data is! Map || data['data'] is! List) return const [];
    return (data['data'] as List)
        .whereType<Map>()
        .map((model) {
          final id = _readString(model['id']);
          if (id == null || id.trim().isEmpty) return null;
          final pricing = model['pricing'];
          final pricingMap = pricing is Map ? pricing : const {};
          return ModelCatalogEntry(
            id: id.trim(),
            displayName: _firstString([
              model['name'],
              model['display_name'],
              model['displayName'],
            ]),
            contextWindow: _firstInt([
              model['context_length'],
              model['contextWindow'],
              model['context_window'],
              model['max_context_length'],
            ]),
            promptPricePerMillion: _pricePerMillion(
              _firstValue([pricingMap['prompt'], pricingMap['input']]),
            ),
            completionPricePerMillion: _pricePerMillion(
              _firstValue([
                pricingMap['completion'],
                pricingMap['output'],
                pricingMap['response'],
              ]),
            ),
            providerName: _firstString([
              model['provider_name'],
              model['provider'],
              model['owned_by'],
            ]),
          );
        })
        .whereType<ModelCatalogEntry>()
        .toList();
  }

  static List<String> _parseAnthropicModels(dynamic data) {
    if (data is! Map || data['data'] is! List) return const [];
    return (data['data'] as List)
        .whereType<Map>()
        .map((model) => model['id'])
        .whereType<String>()
        .where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList();
  }

  static List<ModelCatalogEntry> _parseAnthropicModelCatalog(dynamic data) {
    if (data is! Map || data['data'] is! List) return const [];
    return (data['data'] as List)
        .whereType<Map>()
        .map((model) {
          final id = _readString(model['id']);
          if (id == null || id.trim().isEmpty) return null;
          return ModelCatalogEntry(
            id: id.trim(),
            displayName: _firstString([
              model['display_name'],
              model['displayName'],
              model['name'],
            ]),
            contextWindow: _firstInt([
              model['context_length'],
              model['contextWindow'],
              model['context_window'],
            ]),
          );
        })
        .whereType<ModelCatalogEntry>()
        .toList();
  }

  static List<String> _parseGeminiModels(dynamic data) {
    if (data is! Map || data['models'] is! List) return const [];
    return (data['models'] as List)
        .whereType<Map>()
        .where((model) {
          final methods = model['supportedGenerationMethods'];
          return methods is List && methods.contains('generateContent');
        })
        .map((model) => model['baseModelId'] ?? model['name'])
        .whereType<String>()
        .map((id) => id.replaceFirst('models/', ''))
        .where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList();
  }

  static List<ModelCatalogEntry> _parseGeminiModelCatalog(dynamic data) {
    if (data is! Map || data['models'] is! List) return const [];
    return (data['models'] as List)
        .whereType<Map>()
        .where((model) {
          final methods = model['supportedGenerationMethods'];
          return methods is List && methods.contains('generateContent');
        })
        .map((model) {
          final id = _firstString([
            model['baseModelId'],
            model['name'],
          ])?.replaceFirst('models/', '');
          if (id == null || id.trim().isEmpty) return null;
          return ModelCatalogEntry(
            id: id.trim(),
            displayName: _firstString([
              model['displayName'],
              model['display_name'],
              model['name'],
            ]),
            contextWindow: _firstInt([
              model['inputTokenLimit'],
              model['input_token_limit'],
              model['context_length'],
              model['contextWindow'],
              model['context_window'],
            ]),
          );
        })
        .whereType<ModelCatalogEntry>()
        .toList();
  }

  static Object? _firstValue(List<Object?> values) {
    for (final value in values) {
      if (value == null) continue;
      if (value is String && value.trim().isEmpty) continue;
      return value;
    }
    return null;
  }

  static String? _firstString(List<Object?> values) {
    final value = _firstValue(values);
    return _readString(value);
  }

  static int? _firstInt(List<Object?> values) {
    for (final value in values) {
      final parsed = _readInt(value);
      if (parsed != null) return parsed;
    }
    return null;
  }

  static String? _readString(Object? value) {
    if (value is String) return value;
    if (value is num || value is bool) return value.toString();
    return null;
  }

  static int? _readInt(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    if (value is String) return int.tryParse(value);
    return null;
  }

  static double? _pricePerMillion(Object? value) {
    final parsed = _readDouble(value);
    if (parsed == null) return null;
    if (parsed == 0) return 0;
    return parsed.abs() < 1 ? parsed * 1000000 : parsed;
  }

  static double? _readDouble(Object? value) {
    if (value is double) return value;
    if (value is num) return value.toDouble();
    if (value is String) return double.tryParse(value);
    return null;
  }

  static String _responseMessage(Response<dynamic> response) {
    final status = response.statusCode ?? 0;
    final data = response.data;
    if (data is Map) {
      final error = data['error'];
      if (error is Map && error['message'] is String) {
        return 'HTTP $status: ${error['message']}';
      }
      if (data['message'] is String) {
        return 'HTTP $status: ${data['message']}';
      }
    }
    return 'HTTP $status';
  }

  static String _dioMessage(DioException error) {
    if (error.response != null) {
      return _responseMessage(error.response!);
    }
    return error.message ?? error.type.name;
  }
}
