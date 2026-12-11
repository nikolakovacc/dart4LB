/// Моделі предметної області: реєстр звернень до служби підтримки.
library;

/// SLA для аварійних інцидентів (у годинах).
const int incidentSlaHours = 4;

/// SLA для звичайних запитів користувачів (у годинах).
const int serviceRequestSlaHours = 24;

/// SLA для помилок у програмі (у годинах).
const int bugReportSlaHours = 48;

/// Інтерфейс для сутностей, які мають рядковий id.
abstract interface class Identifiable {
  /// Унікальний id.
  String get id;
}

/// Базовий клас сутності з полем id.
abstract class BaseEntity implements Identifiable {
  @override
  final String id;

  /// Конструктор базової сутності.
  const BaseEntity({required this.id});
}

/// Пріоритет обробки звернення.
enum Priority {
  /// Низький пріоритет.
  low(1, 'Низький'),

  /// Середній пріоритет.
  medium(2, 'Середній'),

  /// Високий пріоритет.
  high(3, 'Високий'),

  /// Критичний пріоритет.
  critical(4, 'Критичний');

  /// Числова вага пріоритету для порівняння.
  final int weight;

  /// Назва пріоритету українською.
  final String label;

  /// Створює значення пріоритету з вагою та назвою.
  const Priority(this.weight, this.label);

  /// Знаходить пріоритет за назвою або кидає [FormatException].
  static Priority fromName(String name) {
    return switch (name.toLowerCase().trim()) {
      'low' => Priority.low,
      'medium' => Priority.medium,
      'high' => Priority.high,
      'critical' => Priority.critical,
      _ => throw FormatException('Невідомий пріоритет: $name'),
    };
  }
}

/// Життєвий стан звернення в системі підтримки.
enum TicketStatus {
  /// Звернення щойно відкрито.
  open('Відкрито'),

  /// Звернення взято в роботу інженером.
  inProgress('В роботі'),

  /// Проблему вирішено, очікується підтвердження.
  resolved('Вирішено'),

  /// Звернення остаточно закрито.
  closed('Закрито');

  /// Назва статусу українською.
  final String title;

  /// Створює статус із локалізованою назвою.
  const TicketStatus(this.title);

  /// Перевіряє, чи дозволений перехід у статус [next].
  bool canTransitionTo(TicketStatus next) {
    return switch ((this, next)) {
      (TicketStatus.open, TicketStatus.inProgress) => true,
      (TicketStatus.inProgress, TicketStatus.resolved) => true,
      (TicketStatus.resolved, TicketStatus.closed) => true,
      (TicketStatus.inProgress, TicketStatus.closed) => true,
      (TicketStatus.resolved, TicketStatus.inProgress) => true,
      _ => false,
    };
  }

  /// Перетворює рядок на значення [TicketStatus].
  static TicketStatus fromName(String name) {
    return switch (name.toLowerCase().trim()) {
      'open' => TicketStatus.open,
      'inprogress' || 'in_progress' || 'in progress' => TicketStatus.inProgress,
      'resolved' => TicketStatus.resolved,
      'closed' => TicketStatus.closed,
      _ => throw FormatException('Невідомий статус: $name'),
    };
  }
}

/// Запечатана ієрархія категорій звернень для перевірки вичерпності.
sealed class TicketCategory {
  /// Константний конструктор базової категорії.
  const TicketCategory();

  /// Граничний регламент обслуговування (SLA) у годинах.
  int get slaHours;

  /// Короткий код категорії.
  String get code;

  /// Відновлює категорію за текстовим кодом [code].
  static TicketCategory fromCode(String code) {
    return switch (code.toUpperCase().trim()) {
      'INC' || 'INCIDENT' => const Incident(),
      'REQ' || 'REQUEST' => const ServiceRequest(),
      'BUG' => const BugReport(),
      _ => throw FormatException('Невідома категорія: $code'),
    };
  }
}

/// Категорія: Аварійний інцидент.
final class Incident extends TicketCategory {
  /// Створює категорію інциденту.
  const Incident();

  @override
  int get slaHours => incidentSlaHours;

  @override
  String get code => 'INC';
}

/// Категорія: Стандартний запит на обслуговування.
final class ServiceRequest extends TicketCategory {
  /// Створює категорію стандартного запиту.
  const ServiceRequest();

  @override
  int get slaHours => serviceRequestSlaHours;

  @override
  String get code => 'REQ';
}

/// Категорія: Повідомлення про програмний дефект.
final class BugReport extends TicketCategory {
  /// Створює категорію звіту про помилку.
  const BugReport();

  @override
  int get slaHours => bugReportSlaHours;

  @override
  String get code => 'BUG';
}

/// Незмінний клас звернення до підтримки.
class Ticket extends BaseEntity {
  /// Пошта клієнта.
  final String client;

  /// Тема звернення.
  final String topic;

  /// Пріоритет.
  final Priority priority;

  /// Статус.
  final TicketStatus status;

  /// Категорія з часом SLA.
  final TicketCategory category;

  /// Оцінка часу на виконання в годинах.
  final int estimatedHours;

  /// Коли створено звернення.
  final DateTime createdAt;

  /// Коли закрито (null якщо ще в роботі).
  final DateTime? closedAt;

  /// Основний конструктор звернення.
  const Ticket({
    required super.id,
    required this.client,
    required this.topic,
    required this.priority,
    required this.status,
    required this.category,
    required this.estimatedHours,
    required this.createdAt,
    this.closedAt,
  });

  /// Розбір [Ticket] із JSON вручну з явним приведенням типів.
  factory Ticket.fromJson(Map<String, Object?> json) {
    try {
      final id = (json['id'] as String).trim();
      final client = (json['client'] as String).trim();
      final topic = (json['topic'] as String).trim();
      if (id.isEmpty || client.isEmpty || topic.isEmpty) {
        throw const FormatException(
          'Поля id, client і topic не можуть бути порожніми',
        );
      }

      final priorityRaw = json['priority'] as String;
      final statusRaw = json['status'] as String;
      final categoryRaw = json['category'] as String;
      final estimatedHours = json['estimatedHours'] as int;
      if (estimatedHours < 0) {
        throw const FormatException(
          'Поле estimatedHours не може бути від\'ємним',
        );
      }

      final createdAtRaw = json['createdAt'] as String;
      final closedAtRaw = json['closedAt'] as String?;

      return Ticket(
        id: id,
        client: client,
        topic: topic,
        priority: Priority.fromName(priorityRaw),
        status: TicketStatus.fromName(statusRaw),
        category: TicketCategory.fromCode(categoryRaw),
        estimatedHours: estimatedHours,
        createdAt: DateTime.parse(createdAtRaw),
        closedAt: closedAtRaw != null ? DateTime.parse(closedAtRaw) : null,
      );
    } on TypeError catch (e) {
      throw FormatException(
        'Невірний тип або відсутнє обов\'язкове поле JSON: $e',
      );
    }
  }

  /// Серіалізує звернення в JSON-сумісний словник.
  Map<String, Object?> toJson() {
    return {
      'id': id,
      'client': client,
      'topic': topic,
      'priority': priority.name,
      'status': status.name,
      'category': category.code,
      'estimatedHours': estimatedHours,
      'createdAt': createdAt.toIso8601String(),
      'closedAt': closedAt?.toIso8601String(),
    };
  }

  /// Створює копію звернення із заміною переданих властивостей.
  Ticket copyWith({
    TicketStatus? status,
    Priority? priority,
    DateTime? closedAt,
  }) {
    return Ticket(
      id: id,
      client: client,
      topic: topic,
      priority: priority ?? this.priority,
      status: status ?? this.status,
      category: category,
      estimatedHours: estimatedHours,
      createdAt: createdAt,
      closedAt: closedAt ?? this.closedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Ticket && runtimeType == other.runtimeType && id == other.id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() =>
      'Ticket(id: $id, client: $client, priority: ${priority.name}, status: ${status.title}, category: ${category.code}, hours: ${estimatedHours}h)';
}
