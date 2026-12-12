/// Розбір аргументів командного рядка та виконання команд консольного застосунку.
library;

import 'dart:io';

import 'package:args/args.dart';
import 'package:path/path.dart' as p;
import 'package:support_service/src/api_client.dart';
import 'package:support_service/src/models.dart';
import 'package:support_service/src/repository.dart';

/// Код успішного завершення програми.
const int exitSuccess = 0;

/// Код завершення при помилці виконання (файли, мережа).
const int exitFailure = 1;

/// Код завершення при некоректних аргументах командного рядка.
const int exitUsageError = 64;

/// Назва каталогу даних за замовчуванням.
const String defaultDataDirName = 'data';

/// Конфігурує парсер командного рядка з командами та глобальними опціями.
ArgParser buildCliParser() {
  final parser = ArgParser()
    ..addFlag(
      'help',
      abbr: 'h',
      negatable: false,
      help: 'Вивести довідку щодо доступних команд та опцій.',
    )
    ..addOption(
      'data-dir',
      abbr: 'd',
      defaultsTo: p.join(Directory.current.path, defaultDataDirName),
      help: 'Шлях до каталогу з JSON-файлом сховища.',
    )
    ..addOption(
      'priority',
      abbr: 'p',
      help: 'Фільтр або пріоритет для команди (low, medium, high, critical).',
    )
    ..addOption(
      'status',
      abbr: 's',
      help: 'Фільтр або статус звернення (open, inProgress, resolved, closed).',
    );

  parser.addCommand('list');

  final addParser = parser.addCommand('add')
    ..addOption('id', help: 'Унікальний ідентифікатор звернення.')
    ..addOption('client', help: 'Електронна пошта клієнта.')
    ..addOption('topic', help: 'Тема або опис проблеми.')
    ..addOption(
      'category',
      defaultsTo: 'REQ',
      help: 'Категорія (INC, REQ, BUG).',
    )
    ..addOption('hours', defaultsTo: '2', help: 'Оцінка часу в годинах.');
  // Додаємо локальний прапор help для підкоманди add
  addParser.addFlag(
    'help',
    abbr: 'h',
    negatable: false,
    help: 'Довідка для команди add.',
  );

  final importParser = parser.addCommand('import')
    ..addOption(
      'file',
      abbr: 'f',
      help: 'Шлях до великого CSV-файлу для потокового імпорту.',
    );
  importParser.addFlag(
    'help',
    abbr: 'h',
    negatable: false,
    help: 'Довідка для команди import.',
  );

  final syncParser = parser.addCommand('sync')
    ..addOption(
      'limit',
      abbr: 'l',
      defaultsTo: '5',
      help: 'Кількість записів для завантаження з REST API.',
    );
  syncParser.addFlag(
    'help',
    abbr: 'h',
    negatable: false,
    help: 'Довідка для команди sync.',
  );

  return parser;
}

/// Виконує консольний застосунок із переданими [arguments].
/// Повертає код завершення для передачі у [exitCode].
Future<int> runCli(
  List<String> arguments, {
  StringSink? outSink,
  StringSink? errSink,
  ExternalTicketClient? externalClient,
}) async {
  final out = outSink ?? stdout;
  final err = errSink ?? stderr;
  final parser = buildCliParser();

  final ArgResults results;
  try {
    results = parser.parse(arguments);
  } on FormatException catch (e) {
    err.writeln('Помилка аргументів командного рядка: ${e.message}');
    err.writeln();
    _printUsage(out, parser);
    return exitUsageError;
  }

  if (results['help'] as bool || results.command == null) {
    _printUsage(out, parser);
    return exitSuccess;
  }

  final dataDir = results['data-dir'] as String;
  final repository = JsonTicketRepository(dataDirectory: dataDir);
  final command = results.command;
  if (command == null) {
    _printUsage(out, parser);
    return exitSuccess;
  }

  switch (command.name) {
    case 'list':
      return _handleList(results, repository, out, err);
    case 'add':
      return _handleAdd(results, command, repository, out, err);
    case 'import':
      return _handleImport(command, repository, out, err);
    case 'sync':
      return _handleSync(command, repository, out, err, externalClient);
    default:
      err.writeln('Невідома команда: ${command.name}');
      return exitUsageError;
  }
}

void _printUsage(StringSink out, ArgParser parser) {
  out.writeln('Реєстр звернень до підтримки (CLI)');
  out.writeln(
    'Використання: dart run bin/support_service.dart [опції] <команда>',
  );
  out.writeln();
  out.writeln('Доступні команди:');
  out.writeln(
    '  list     Показати збережені звернення з можливістю фільтрації',
  );
  out.writeln('  add      Додати нове звернення у JSON-сховище');
  out.writeln(
    '  import   Потоково імпортувати великий CSV-файл через openRead()',
  );
  out.writeln('  sync     Завантажити звернення із зовнішнього REST API');
  out.writeln();
  out.writeln('Опції:');
  out.writeln(parser.usage);
}

Future<int> _handleList(
  ArgResults globalResults,
  JsonTicketRepository repository,
  StringSink out,
  StringSink err,
) async {
  try {
    var tickets = await repository.loadAll();
    final priorityOpt = globalResults['priority'] as String?;
    final statusOpt = globalResults['status'] as String?;

    if (priorityOpt != null) {
      final pFilter = Priority.fromName(priorityOpt);
      tickets = tickets.where((t) => t.priority == pFilter).toList();
    }
    if (statusOpt != null) {
      final sFilter = TicketStatus.fromName(statusOpt);
      tickets = tickets.where((t) => t.status == sFilter).toList();
    }

    if (tickets.isEmpty) {
      out.writeln('За заданими критеріями звернень не знайдено.');
      return exitSuccess;
    }

    for (final t in tickets) {
      out.writeln(t.toString());
    }
    return exitSuccess;
  } on FormatException catch (e) {
    err.writeln('Помилка формату: ${e.message}');
    return exitFailure;
  } on FileSystemException catch (e) {
    err.writeln('Помилка файлової системи: ${e.message}');
    return exitFailure;
  }
}

Future<int> _handleAdd(
  ArgResults globalResults,
  ArgResults command,
  JsonTicketRepository repository,
  StringSink out,
  StringSink err,
) async {
  if (command['help'] as bool) {
    out.writeln('Опції команди add:');
    out.writeln(command.parserUsageOrEmpty);
    return exitSuccess;
  }

  final id = (command['id'] as String?)?.trim() ?? '';
  final client = (command['client'] as String?)?.trim() ?? '';
  final topic = (command['topic'] as String?)?.trim() ?? '';

  if (id.isEmpty || client.isEmpty || topic.isEmpty) {
    err.writeln(
      'Помилка: для команди add обов\'язкові опції --id, --client та --topic.',
    );
    return exitUsageError;
  }

  final hoursRaw = command['hours'] as String;
  final hours = int.tryParse(hoursRaw);
  if (hours == null || hours < 0) {
    err.writeln('Помилка: некоректне значення годин "$hoursRaw".');
    return exitUsageError;
  }

  try {
    final priority = Priority.fromName(
      (globalResults['priority'] as String?) ?? 'medium',
    );
    final status = TicketStatus.fromName(
      (globalResults['status'] as String?) ?? 'open',
    );
    final category = TicketCategory.fromCode(command['category'] as String);

    final ticket = Ticket(
      id: id,
      client: client,
      topic: topic,
      priority: priority,
      status: status,
      category: category,
      estimatedHours: hours,
      createdAt: DateTime.now().toUtc(),
    );

    await repository.saveTicket(ticket);
    out.writeln('Успішно збережено: $ticket');
    return exitSuccess;
  } on FormatException catch (e) {
    err.writeln('Помилка валідації параметрів: ${e.message}');
    return exitUsageError;
  } on FileSystemException catch (e) {
    err.writeln('Помилка запису у файл: ${e.message}');
    return exitFailure;
  }
}

Future<int> _handleImport(
  ArgResults command,
  JsonTicketRepository repository,
  StringSink out,
  StringSink err,
) async {
  final filePath = (command['file'] as String?)?.trim() ?? '';
  if (filePath.isEmpty) {
    err.writeln('Помилка: вкажіть шлях до файлу через опцію --file (-f).');
    return exitUsageError;
  }

  try {
    final stats = await repository.importLargeCsv(filePath);
    out.writeln(
      'Потоковий імпорт завершено: рядків=${stats.totalLines}, '
      'імпортовано=${stats.importedCount}, пропущено=${stats.skippedCount}.',
    );
    return exitSuccess;
  } on FileSystemException catch (e) {
    err.writeln('Помилка читання файлу (${e.path}): ${e.message}');
    return exitFailure;
  }
}

Future<int> _handleSync(
  ArgResults command,
  JsonTicketRepository repository,
  StringSink out,
  StringSink err,
  ExternalTicketClient? providedClient,
) async {
  final limitRaw = command['limit'] as String;
  final limit = int.tryParse(limitRaw);
  if (limit == null || limit <= 0) {
    err.writeln('Помилка: параметр --limit має бути додатним цілим числом.');
    return exitUsageError;
  }

  final client = providedClient ?? ExternalTicketClient();
  try {
    final fetched = await client.fetchExternalTickets(limit: limit);
    for (final ticket in fetched) {
      await repository.saveTicket(ticket);
    }
    out.writeln(
      'Синхронізовано ${fetched.length} звернень із зовнішнього REST API.',
    );
    return exitSuccess;
  } on ApiException catch (e) {
    err.writeln('Помилка синхронізації з API: ${e.message}');
    return exitFailure;
  } finally {
    if (providedClient == null) {
      client.close();
    }
  }
}

extension on ArgResults {
  String get parserUsageOrEmpty =>
      '--id <ID> --client <EMAIL> --topic <ТЕМА> [--category INC|REQ|BUG] [--hours N]';
}
