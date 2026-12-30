import 'dart:convert';

import 'package:http/http.dart' as http;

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
      count = json['count'] as int,
      firstAt = DateTime.parse(json['first_at'] as String),
      lastAt = DateTime.parse(json['last_at'] as String);

  static String _houseId(dynamic value) =>
      value is String && RegExp(r'^[0-9a-f]{16}$').hasMatch(value)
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
    'image_decode': 'Ошибка обработки изображения',
    'retry_limit': 'Исчерпаны попытки',
    'house_unavailable': 'Здание недоступно',
  };
  static const _statuses = {
    'failed': 'Не получилось',
    'recovered': 'Исправлено при генерации',
    'unknown': 'Недостаточно сведений',
  };

  final String houseId, algorithm, stage, category, status;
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
