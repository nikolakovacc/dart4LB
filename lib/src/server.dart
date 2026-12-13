/// HTTP-сервіс реєстру звернень до підтримки на базі пакета shelf.
library;

import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:support_service/src/models.dart';
import 'package:support_service/src/repository.dart';

/// Порт HTTP-сервера за замовчуванням.
const int defaultServerPort = 8080;

/// Заголовок типу вмісту з явним зазначенням кодування UTF-8.
const Map<String, String> jsonUtf8Headers = {
  'content-type': 'application/json; charset=utf-8',
};

/// Middleware для запису логів по кожному HTTP-запиту та часу його виконання.
Middleware createRequestLogger({void Function(String line)? logSink}) {
  final void Function(String line) sink = logSink ?? stdout.writeln;
  return (Handler innerHandler) {
    return (Request request) async {
      final stopwatch = Stopwatch()..start();
      final response = await innerHandler(request);
      stopwatch.stop();
      sink(
        '[HTTP] ${DateTime.now().toIso8601String()} '
        '${request.method} /${request.url.path} '
        '-> ${response.statusCode} (${stopwatch.elapsedMilliseconds} ms)',
      );
      return response;
    };
  };
}

/// Створює повністю налаштований [Handler] з маршрутизацією та middleware журналювання.
Handler buildTicketServiceHandler(
  JsonTicketRepository repository, {
  void Function(String line)? logSink,
}) {
  final router = buildTicketRouter(repository);
  return const Pipeline()
      .addMiddleware(createRequestLogger(logSink: logSink))
      .addHandler(router.call);
}

/// Створює маршрутизатор [Router] для роботи зі зверненнями реєстру підтримки.
Router buildTicketRouter(JsonTicketRepository repository) {
  final router = Router();

  Future<Response> handleList(Request request) async {
    final all = await repository.loadAll();
    final priorityParam = request.url.queryParameters['priority'];
    final statusParam = request.url.queryParameters['status'];

    var filtered = all.where((_) => true);
    if (priorityParam != null && priorityParam.trim().isNotEmpty) {
      try {
        final targetPriority = Priority.fromName(priorityParam);
        filtered = filtered.where((t) => t.priority == targetPriority);
      } on FormatException catch (e) {
        return _jsonError(HttpStatus.badRequest, e.message);
      }
    }

    if (statusParam != null && statusParam.trim().isNotEmpty) {
      try {
        final targetStatus = TicketStatus.fromName(statusParam);
        filtered = filtered.where((t) => t.status == targetStatus);
      } on FormatException catch (e) {
        return _jsonError(HttpStatus.badRequest, e.message);
      }
    }

    final payload = filtered.map((t) => t.toJson()).toList();
    return Response.ok(jsonEncode(payload), headers: jsonUtf8Headers);
  }

  Future<Response> handleGetById(Request request, String id) async {
    final ticket = await repository.findById(id);
    if (ticket == null) {
      return _jsonError(
        HttpStatus.notFound,
        'Звернення з id "$id" не знайдено',
      );
    }
    return Response.ok(jsonEncode(ticket.toJson()), headers: jsonUtf8Headers);
  }

  Future<Response> handleCreate(Request request) async {
    final rawBody = await request.readAsString(utf8);
    if (rawBody.trim().isEmpty) {
      return _jsonError(
        HttpStatus.badRequest,
        'Тіло запиту не може бути порожнім',
      );
    }

    try {
      final decoded = jsonDecode(rawBody);
      if (decoded is! Map<String, Object?>) {
        return _jsonError(
          HttpStatus.badRequest,
          'Очікувався JSON-об\'єкт у тілі запиту',
        );
      }

      final ticket = Ticket.fromJson(decoded);
      final saved = await repository.saveTicket(ticket);
      return Response(
        HttpStatus.created,
        body: jsonEncode(saved.toJson()),
        headers: jsonUtf8Headers,
      );
    } on FormatException catch (e) {
      return _jsonError(
        HttpStatus.badRequest,
        'Некоректні дані запиту: ${e.message}',
      );
    }
  }

  // Основні маршрути предметної області та сумісні маршрути /items з методичних вказівок
  router.get('/items', handleList);
  router.get('/items/<id>', handleGetById);
  router.post('/items', handleCreate);

  router.get('/tickets', handleList);
  router.get('/tickets/<id>', handleGetById);
  router.post('/tickets', handleCreate);

  router.get('/health', (Request request) {
    return Response.ok(
      jsonEncode({'status': 'ok', 'service': 'support_service'}),
      headers: jsonUtf8Headers,
    );
  });

  return router;
}

Response _jsonError(int statusCode, String message) {
  return Response(
    statusCode,
    body: jsonEncode({'error': message, 'statusCode': statusCode}),
    headers: jsonUtf8Headers,
  );
}
