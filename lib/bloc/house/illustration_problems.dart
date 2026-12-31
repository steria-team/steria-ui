import 'dart:convert';

import 'package:steriaf/api/owner_http.dart' as http;

import 'house_repository.dart';

/// Only these fields are consumed from the private diagnostics endpoint.
class IllustrationProblem {
  IllustrationProblem.fromJson(Map<String, dynamic> json)
    : houseId = _houseId(json['house_id']),
      algorithm = json['algorithm'] == 'classic'
          ? 'classic'
          : json['algorithm'] == 'beta'
          ? 'beta'
          : '',
      stage = _stages[json['stage']] ?? 'Другой этап',
      category = _categories[json['category']] ?? 'Другая причина',
      status = _statuses[json['status']] ?? 'Неизвестно',
      httpStatus = _safeStatus(json['http_status']),
      providerCode = _safeCode(json['provider_code']),
      providerParameter = _safeParameter(json['provider_parameter']),
      promptRunes = _safeLength(json['prompt_runes']),
      promptUtf8Bytes = _safeLength(json['prompt_utf8_bytes']),
      promptUtf16Units = _safeLength(json['prompt_utf16_units']),
      operation = _operations[json['operation']],
      count = json['count'] as int,
      firstAt = DateTime.parse(json['first_at'] as String),
      lastAt = DateTime.parse(json['last_at'] as String);

  static String _houseId(dynamic value) =>
      value is String && RegExp(r'^(samui-)?[0-9a-f]{16}$').hasMatch(value)
      ? value
      : '—';

  static const _stages = {
    'queued': 'Очередь',
    'searching': 'Поиск фотографий',
    'photo_loading': 'Загрузка фотографий',
    'studying': 'Изучение фотографий',
    'researching': 'Поиск сведений',
    'reviewing': 'Проверка описания',
    'painting': 'Рисование',
    'image_decode': 'Обработка изображения',
    'storage': 'Сохранение',
  };
  static const _categories = {
    'refused': 'Отказ модели',
    'timeout': 'Истекло время ожидания',
    'cancelled': 'Операция отменена',
    'provider_auth': 'Ошибка авторизации сервиса',
    'rate_limited': 'Лимит запросов',
    'provider_unavailable': 'Сервис недоступен',
    'provider_request': 'Ошибка запроса к сервису',
    'invalid_response': 'Некорректный ответ модели',
    'storage': 'Ошибка хранения',
    'network': 'Ошибка сети',
    'photos_unavailable': 'Фотографии недоступны',
    'invalid_or_unusable_response': 'Неподходящий ответ модели',
    'insufficient_evidence': 'Недостаточно сведений',
    'beta_no_photo_candidates': 'Не найдено подходящих фотографий',
    'beta_no_observations': 'На фотографиях не найдено полезных признаков',
    'beta_no_shape_candidate': 'Не найдены признаки формы здания',
    'beta_review_no_accepted_facts': 'Проверка не приняла ни одного факта',
    'beta_review_no_verified_shape': 'Проверка не подтвердила форму здания',
    'beta_review_no_full_object': 'Проверка не подтвердила полный вид здания',
    'image_decode': 'Ошибка обработки изображения',
    'retry_limit': 'Исчерпаны попытки',
    'house_unavailable': 'Здание недоступно',
    'provider_empty_answer': 'Модель вернула пустой ответ',
    'provider_truncated_answer': 'Ответ модели обрезан',
    'provider_unexpected_finish': 'Модель завершила ответ неожиданно',
    'invalid_schema': 'Ответ не соответствует ожидаемой структуре',
    'invalid_prompt': 'Не удалось подготовить корректный промпт',
    'invalid_image_input': 'Ошибка входных фотографий',
    'interrupted_unknown': 'Прервано при перезапуске, исход неизвестен',
  };
  static const _statuses = {
    'failed': 'Не получилось',
    'recovered': 'Исправлено при генерации',
    'unknown': 'Недостаточно сведений',
  };

  static int? _safeStatus(dynamic value) =>
      value is int && value >= 100 && value <= 599 ? value : null;

  static const _operations = {
    'paint': 'Генерация изображения',
    'chat': 'Подготовка / проверка описания',
    'research': 'Поиск сведений',
    'photo_search': 'Поиск фото',
    'unknown': 'Неизвестная операция',
  };

  // Mirror the backend's fixed safe vocabulary, including synthetic
  // structured response issue codes. Never trust a free-form provider string.
  static const _providerCodes = {
    'cancelled',
    'unknown',
    'invalid_argument',
    'deadline_exceeded',
    'not_found',
    'already_exists',
    'permission_denied',
    'resource_exhausted',
    'failed_precondition',
    'aborted',
    'out_of_range',
    'unimplemented',
    'internal',
    'unavailable',
    'data_loss',
    'unauthenticated',
    'content_filter',
    'image_content_policy_violation',
    'content_policy_violation',
    'rate_limit_exceeded',
    'invalid_request_error',
    'invalid_prompt',
    'invalid_image',
    'invalid_image_format',
    'invalid_base64_image',
    'invalid_image_url',
    'image_too_large',
    'image_too_small',
    'image_parse_error',
    'image_file_too_large',
    'unsupported_image_media_type',
    'empty_image_file',
    'failed_to_download_image',
    'image_file_not_found',
    'insufficient_quota',
    'server_error',
    'empty_answer',
    'length',
    'unexpected_finish',
    'response_too_large',
    'invalid_json',
    'response_read_error',
  };
  static String? _safeCode(dynamic value) =>
      value is String && _providerCodes.contains(value) ? value : null;

  // The server only emits a fixed ART parameter vocabulary. Numeric metadata
  // is bounded to positive safe integers; the prompt itself is never read.
  static String? _safeParameter(dynamic value) =>
      value is String && const {'prompt', 'size', 'model'}.contains(value)
      ? value
      : null;
  static int? _safeLength(dynamic value) =>
      value is int && value > 0 && value <= 9007199254740991 ? value : null;

  final String houseId, algorithm, stage, category, status;
  final int? httpStatus;
  final String? providerCode, operation, providerParameter;
  final int? promptRunes, promptUtf8Bytes, promptUtf16Units;
  final int count;
  final DateTime firstAt, lastAt;
}

class IllustrationProblems {
  const IllustrationProblems(this.problems, this.total, this.nextOffset);

  static Future<IllustrationProblems?> fetch({
    required String session,
    String algorithm = '',
    String status = '',
    int offset = 0,
  }) async {
    final uri =
        Uri.parse('${HouseRepository.baseUrl}/v1/illustrations/problems')
            .replace(
              queryParameters: {
                if (algorithm.isNotEmpty) 'algorithm': algorithm,
                if (status.isNotEmpty) 'status': status,
                'offset': '$offset',
                'limit': '50',
              },
            );
    final res = await http
        .get(uri, headers: {'Authorization': 'Bearer $session'})
        .timeout(const Duration(seconds: 10));
    if (res.statusCode == 404) return null;
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw IllustrationProblemsAccessDenied(res.statusCode);
    }
    if (res.statusCode != 200)
      throw const FormatException('journal unavailable');
    final data = json.decode(res.body) as Map<String, dynamic>;
    return IllustrationProblems(
      [
        for (final item
            in (data['problems'] as List).cast<Map<String, dynamic>>())
          IllustrationProblem.fromJson(item),
      ],
      data['total'] as int,
      data['next_offset'] as int?,
    );
  }

  final List<IllustrationProblem> problems;
  final int total;
  final int? nextOffset;
}

class IllustrationProblemsAccessDenied implements Exception {
  const IllustrationProblemsAccessDenied(this.code);
  final int code;
}
