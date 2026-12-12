/// Клієнт взаємодії із зовнішнім REST API за протоколом HTTP.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:support_service/src/models.dart';

/// Базова адреса відкритого тестового REST API (не потребує ключа автентифікації).
const String defaultExternalApiBaseUrl = 'https://jsonplaceholder.typicode.com';

/// Граничний час очікування відповіді від зовнішнього сервера.
const Duration defaultRequestTimeout = Duration(seconds: 10);

/// Мінімальний успішний код статусу HTTP.
const int httpOkMin = 200;

/// Максимальний успішний код статусу HTTP.
const int httpOkMax = 299;

/// Базовий виняток для помилок взаємодії із зовнішнім API.
sealed class ApiException implements Exception {
  /// Опис помилки для користувача або журналу.
  final String message;

  /// Створює виняток API з повідомленням [message].
  const ApiException(this.message);

  @override
  String toString() => '$runtimeType: $message';
}

/// Рівень 1: немає зв'язку з сервером або вийшов час очікування.
final class NetworkConnectionException extends ApiException {
  /// Оригінальна помилка з'єднання.
  final Object cause;

  /// Конструктор помилки мережі.
  const NetworkConnectionException(super.message, this.cause);
}

/// Рівень 2: сервер відповів кодом помилки (не 2xx).
final class HttpStatusException extends ApiException {
  /// Код стану HTTP.
  final int statusCode;

  /// Текст відповіді від сервера.
  final String responseBody;

  /// Конструктор помилкового статусу.
  const HttpStatusException(this.statusCode, this.responseBody)
    : super('Сервер повернув помилковий статус HTTP $statusCode');
}

/// Рівень 3: прийшов битий JSON або не ті типи полів.
final class InvalidResponseFormatException extends ApiException {
  /// Оригінальна помилка парсингу.
  final Object cause;

  /// Конструктор помилки формату відповіді.
  const InvalidResponseFormatException(super.message, this.cause);
}

/// Клієнт для завантаження звернень із зовнішнього REST-сервісу.
class ExternalTicketClient {
  final http.Client _client;
  final bool _ownsClient;

  /// Базовий URL зовнішнього API.
  final String baseUrl;

  /// Створює клієнт з можливістю підміни [client] у модульних тестах.
  ExternalTicketClient({
    http.Client? client,
    this.baseUrl = defaultExternalApiBaseUrl,
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null;

  /// Виконує GET-запит та перетворює отримані завдання з REST API у моделі [Ticket].
  /// Обробляє всі три рівні мережевих відмов: з'єднання, статус HTTP та формат JSON.
  Future<List<Ticket>> fetchExternalTickets({int limit = 5}) async {
    final uri = Uri.parse('$baseUrl/todos?_limit=$limit');
    final http.Response response;

    // Рівень 1: перевірка транспортного з'єднання
    try {
      response = await _client.get(uri).timeout(defaultRequestTimeout);
    } on SocketException catch (e) {
      throw NetworkConnectionException(
        'Немає з\'єднання із сервером: ${e.message}',
        e,
      );
    } on http.ClientException catch (e) {
      throw NetworkConnectionException('Помилка HTTP-клієнта: ${e.message}', e);
    } on TimeoutException catch (e) {
      throw NetworkConnectionException(
        'Перевищено час очікування відповіді',
        e,
      );
    }

    // Рівень 2: перевірка коду відповіді (має бути 2xx)
    if (response.statusCode < httpOkMin || response.statusCode > httpOkMax) {
      throw HttpStatusException(response.statusCode, response.body);
    }

    // Рівень 3: безпечний розбір тіла відповіді JSON та перетворення в моделі
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! List<Object?>) {
        throw const FormatException(
          'Очікувався JSON-масив об\'єктів у відповіді API',
        );
      }

      return decoded.map(_mapTodoToTicket).toList();
    } on FormatException catch (e) {
      throw InvalidResponseFormatException(
        'Некоректний формат JSON від сервера: ${e.message}',
        e,
      );
    } on TypeError catch (e) {
      throw InvalidResponseFormatException(
        'Невідповідність типів полів у відповіді API: $e',
        e,
      );
    }
  }

  Ticket _mapTodoToTicket(Object? item) {
    if (item is! Map<String, Object?>) {
      throw const FormatException('Елемент списку API не є JSON-об\'єктом');
    }

    final remoteId = item['id'] as int;
    final userId = item['userId'] as int;
    final title = (item['title'] as String).trim();
    final completed = item['completed'] as bool;

    return Ticket(
      id: 'EXT-$remoteId',
      client: 'api.user$userId@external.ua',
      topic: title,
      priority: completed ? Priority.low : Priority.high,
      status: completed ? TicketStatus.closed : TicketStatus.open,
      category: completed ? const ServiceRequest() : const Incident(),
      estimatedHours: completed ? 1 : 4,
      createdAt: DateTime.now().toUtc(),
      closedAt: completed ? DateTime.now().toUtc() : null,
    );
  }

  /// Закриває внутрішній [http.Client], якщо він був створений самим об'єктом.
  void close() {
    if (_ownsClient) {
      _client.close();
    }
  }
}
