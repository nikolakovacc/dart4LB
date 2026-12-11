/// Файлове JSON-сховище та потокова обробка великих текстових файлів.
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:support_service/src/models.dart';

/// Назва JSON-файлу сховища за замовчуванням.
const String defaultStorageFileName = 'tickets.json';

/// Символ-роздільник колонок у CSV-файлах імпорту.
const String csvFieldSeparator = ';';

/// Кількість полів у коректному рядку CSV-файлу звернень.
const int expectedCsvFieldCount = 6;

/// Файлове сховище звернень до підтримки у форматі JSON.
class JsonTicketRepository {
  /// Каталог, у якому зберігається файл реєстру.
  final String dataDirectory;

  /// Ім'я файлу даних у каталозі [dataDirectory].
  final String fileName;

  /// Створює файлове сховище для заданого каталогу [dataDirectory].
  const JsonTicketRepository({
    required this.dataDirectory,
    this.fileName = defaultStorageFileName,
  });

  /// Повний переносний шлях до JSON-файлу сховища.
  String get filePath => p.join(dataDirectory, fileName);

  /// Завантажує всі збережені звернення з JSON-файлу.
  /// Якщо файл ще не створений, повертає порожній список.
  Future<List<Ticket>> loadAll() async {
    final file = File(filePath);
    if (!await file.exists()) {
      return [];
    }

    final rawContent = await file.readAsString(encoding: utf8);
    if (rawContent.trim().isEmpty) {
      return [];
    }

    final decoded = jsonDecode(rawContent);
    if (decoded is! List<Object?>) {
      throw const FormatException(
        'Очікувався JSON-масив звернень у файлі сховища',
      );
    }

    final tickets = <Ticket>[];
    for (final item in decoded) {
      if (item is! Map<String, Object?>) {
        throw const FormatException(
          'Кожен елемент масиву повинен бути JSON-об\'єктом',
        );
      }
      tickets.add(Ticket.fromJson(item));
    }
    return tickets;
  }

  /// Повертає звернення за його [id] або null, якщо такого запису немає.
  Future<Ticket?> findById(String id) async {
    final all = await loadAll();
    for (final ticket in all) {
      if (ticket.id == id) {
        return ticket;
      }
    }
    return null;
  }

  /// Зберігає переданий список звернень у JSON-файл з форматуванням.
  Future<void> saveAll(List<Ticket> tickets) async {
    final file = File(filePath);
    await file.parent.create(recursive: true);

    const encoder = JsonEncoder.withIndent('  ');
    final jsonString = encoder.convert(tickets.map((t) => t.toJson()).toList());
    await file.writeAsString(jsonString, encoding: utf8);
  }

  /// Додає нове звернення або оновлює існуюче за [Ticket.id] та зберігає файл.
  Future<Ticket> saveTicket(Ticket ticket) async {
    final current = await loadAll();
    final updated = <Ticket>[];
    var replaced = false;

    for (final existing in current) {
      if (existing.id == ticket.id) {
        updated.add(ticket);
        replaced = true;
      } else {
        updated.add(existing);
      }
    }
    if (!replaced) {
      updated.add(ticket);
    }

    await saveAll(updated);
    return ticket;
  }

  /// Читає великий CSV-файл потоково через [File.openRead], щоб не вантажити його в пам'ять цілком.
  /// Зберігає валідні записи і повертає статистику по рядках.
  Future<({int totalLines, int importedCount, int skippedCount})>
  importLargeCsv(String csvPath) async {
    final file = File(csvPath);
    if (!await file.exists()) {
      throw FileSystemException(
        'Файл для потокового імпорту не знайдено',
        csvPath,
      );
    }

    final lines = file
        .openRead()
        .transform(utf8.decoder)
        .transform(const LineSplitter());

    var totalLines = 0;
    var importedCount = 0;
    var skippedCount = 0;
    final current = await loadAll();
    final byId = {for (final t in current) t.id: t};

    await for (final line in lines) {
      totalLines++;
      final trimmed = line.trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('#') ||
          trimmed.startsWith('id;')) {
        skippedCount++;
        continue;
      }

      final parsed = _tryParseCsvLine(trimmed);
      if (parsed == null) {
        skippedCount++;
        continue;
      }

      byId[parsed.id] = parsed;
      importedCount++;
    }

    await saveAll(byId.values.toList());
    return (
      totalLines: totalLines,
      importedCount: importedCount,
      skippedCount: skippedCount,
    );
  }

  Ticket? _tryParseCsvLine(String line) {
    final parts = line.split(csvFieldSeparator);
    if (parts.length != expectedCsvFieldCount) {
      return null;
    }

    final id = parts[0].trim();
    final client = parts[1].trim();
    final topic = parts[2].trim();
    final hours = int.tryParse(parts[5].trim());
    if (id.isEmpty ||
        client.isEmpty ||
        topic.isEmpty ||
        hours == null ||
        hours < 0) {
      return null;
    }

    try {
      return Ticket(
        id: id,
        client: client,
        topic: topic,
        priority: Priority.fromName(parts[3].trim()),
        status: TicketStatus.fromName(parts[4].trim()),
        category: const ServiceRequest(),
        estimatedHours: hours,
        createdAt: DateTime.now(),
      );
    } on FormatException {
      return null;
    }
  }
}
