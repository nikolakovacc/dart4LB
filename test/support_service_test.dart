/// Модульні тести для перевірки моделей, сховища, CLI, HTTP-клієнта та HTTP-сервісу.
library;

import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart' as shelf;
import 'package:support_service/support_service.dart';
import 'package:test/test.dart';

void main() {
  group('Серіалізація моделей (Ticket.toJson / fromJson)', () {
    test('1. Коректно виконує туди-назад серіалізацію з усіма полями', () {
      final original = Ticket(
        id: 'TICK-101',
        client: 'ivan@enterprise.ua',
        topic: 'Відмова диска на сервері',
        priority: Priority.critical,
        status: TicketStatus.inProgress,
        category: const Incident(),
        estimatedHours: 6,
        createdAt: DateTime.utc(2026, 12, 1, 9, 30),
        closedAt: DateTime.utc(2026, 12, 1, 14, 0),
      );

      final map = original.toJson();
      final decoded = Ticket.fromJson(map);

      expect(decoded.id, equals(original.id));
      expect(decoded.client, equals(original.client));
      expect(decoded.priority, equals(Priority.critical));
      expect(decoded.status, equals(TicketStatus.inProgress));
      expect(decoded.category, isA<Incident>());
      expect(decoded.estimatedHours, equals(6));
      expect(decoded.closedAt, equals(original.closedAt));
    });

    test('2. Коректно десеріалізує звернення без closedAt та відхиляє невалідні типи', () {
      final validJson = <String, Object?>{
        'id': 'TICK-102',
        'client': 'olena@company.ua',
        'topic': 'Оновити сертифікат SSL',
        'priority': 'medium',
        'status': 'open',
        'category': 'REQ',
        'estimatedHours': 2,
        'createdAt': '2026-12-01T10:00:00.000Z',
        'closedAt': null,
      };
      final ticket = Ticket.fromJson(validJson);
      expect(ticket.closedAt, isNull);
      expect(ticket.category, isA<ServiceRequest>());

      final brokenJson = <String, Object?>{
        'id': 'TICK-ERR',
        'client': 'bad@test.ua',
        'topic': 'Невалідний тип годин',
        'priority': 'high',
        'status': 'open',
        'category': 'BUG',
        'estimatedHours': 'not_an_int',
        'createdAt': '2026-12-01T10:00:00.000Z',
      };
      expect(
        () => Ticket.fromJson(brokenJson),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Файлове сховище (JsonTicketRepository)', () {
    late Directory tempDir;
    late JsonTicketRepository repo;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('support_repo_test_');
      repo = JsonTicketRepository(dataDirectory: tempDir.path);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      '3. Зберігає та завантажує звернення з JSON-файлу через p.join',
      () async {
        final t1 = Ticket(
          id: 'TICK-201',
          client: 'user1@test.ua',
          topic: 'Налаштування пошти',
          priority: Priority.low,
          status: TicketStatus.open,
          category: const ServiceRequest(),
          estimatedHours: 1,
          createdAt: DateTime.utc(2026, 12, 2),
        );

        await repo.saveTicket(t1);
        final loaded = await repo.loadAll();

        expect(File(repo.filePath).existsSync(), isTrue);
        expect(loaded.length, equals(1));
        expect(loaded.first.id, equals('TICK-201'));

        final found = await repo.findById('TICK-201');
        expect(found, isNotNull);
        expect(await repo.findById('MISSING'), isNull);
      },
    );

    test('4. Потоково імпортує великий CSV-файл через openRead()', () async {
      final csvPath = p.join(tempDir.path, 'bulk_tickets.csv');
      final csvContent = [
        'id;client;topic;priority;status;hours',
        'TICK-301;a@ua.com;Проблема з мережею;high;open;4',
        'TICK-302;b@ua.com;Помилка в меню;low;resolved;2',
        'BROKEN_LINE_WITHOUT_FIELDS',
        'TICK-303;c@ua.com;Невірні години;medium;open;abc',
      ].join('\n');
      await File(csvPath).writeAsString(csvContent, encoding: utf8);

      final stats = await repo.importLargeCsv(csvPath);
      final all = await repo.loadAll();

      expect(stats.totalLines, equals(5));
      expect(stats.importedCount, equals(2));
      expect(stats.skippedCount, equals(3));
      expect(all.length, equals(2));
    });
  });

  group(
    'Зовнішній HTTP-клієнт (ExternalTicketClient з підміною http.Client)',
    () {
      test(
        '5. Успішно завантажує та перетворює JSON-відповідь у моделі Ticket',
        () async {
          final mockClient = MockClient((request) async {
            expect(request.url.path, equals('/todos'));
            return http.Response(
              jsonEncode([
                {
                  'userId': 1,
                  'id': 10,
                  'title': 'Перевірити резервне копіювання',
                  'completed': false,
                },
                {
                  'userId': 2,
                  'id': 11,
                  'title': 'Оновити налаштування фаєрволу',
                  'completed': true,
                },
              ]),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          });

          final client = ExternalTicketClient(client: mockClient);
          final tickets = await client.fetchExternalTickets(limit: 2);

          expect(tickets.length, equals(2));
          expect(tickets[0].id, equals('EXT-10'));
          expect(tickets[0].priority, equals(Priority.high));
          expect(tickets[0].status, equals(TicketStatus.open));
          expect(tickets[1].id, equals('EXT-11'));
          expect(tickets[1].status, equals(TicketStatus.closed));
        },
      );

      test('6. Коректно класифікує всі три рівні відмов мережі', () async {
        // Рівень 1: помилка з'єднання (SocketException)
        final noNetClient = ExternalTicketClient(
          client: MockClient(
            (_) async => throw const SocketException('Host unreachable'),
          ),
        );
        await expectLater(
          noNetClient.fetchExternalTickets(),
          throwsA(isA<NetworkConnectionException>()),
        );

        // Рівень 2: неуспішний статус HTTP (500)
        final badStatusClient = ExternalTicketClient(
          client: MockClient((_) async => http.Response('Server error', 500)),
        );
        await expectLater(
          badStatusClient.fetchExternalTickets(),
          throwsA(isA<HttpStatusException>()),
        );

        // Рівень 3: пошкоджений JSON у тілі відповіді
        final badBodyClient = ExternalTicketClient(
          client: MockClient(
            (_) async => http.Response('{not valid json', 200),
          ),
        );
        await expectLater(
          badBodyClient.fetchExternalTickets(),
          throwsA(isA<InvalidResponseFormatException>()),
        );
      });
    },
  );

  group('Розбір аргументів командного рядка (CLI)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('support_cli_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test(
      '7. Команди add і list зберігають та фільтрують звернення за опціями',
      () async {
        final outAdd = StringBuffer();
        final errAdd = StringBuffer();
        final addCode = await runCli(
          [
            '-d',
            tempDir.path,
            '-p',
            'critical',
            'add',
            '--id',
            'TICK-CLI-1',
            '--client',
            'cli@test.ua',
            '--topic',
            'Падіння сервісу оплати',
            '--category',
            'INC',
            '--hours',
            '5',
          ],
          outSink: outAdd,
          errSink: errAdd,
        );

        expect(addCode, equals(exitSuccess));
        expect(errAdd.toString(), isEmpty);
        expect(outAdd.toString(), contains('TICK-CLI-1'));

        final outList = StringBuffer();
        final listCode = await runCli([
          '-d',
          tempDir.path,
          '-p',
          'critical',
          'list',
        ], outSink: outList);
        expect(listCode, equals(exitSuccess));
        expect(outList.toString(), contains('TICK-CLI-1'));
      },
    );

    test('8. Прапор --help показує довідку, а помилкові аргументи повертають код 64', () async {
      final helpOut = StringBuffer();
      final helpCode = await runCli(['--help'], outSink: helpOut);
      expect(helpCode, equals(exitSuccess));
      expect(helpOut.toString(), contains('Доступні команди:'));

      final errBuf = StringBuffer();
      final badCode = await runCli(
        ['--unknown-flag'],
        outSink: StringBuffer(),
        errSink: errBuf,
      );
      expect(badCode, equals(exitUsageError));
      expect(errBuf.toString(), contains('Помилка аргументів'));
    });
  });

  group('HTTP-сервіс (shelf + shelf_router)', () {
    late Directory tempDir;
    late JsonTicketRepository repo;
    late List<String> logLines;
    late shelf.Handler handler;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('support_http_test_');
      repo = JsonTicketRepository(dataDirectory: tempDir.path);
      logLines = [];
      handler = buildTicketServiceHandler(repo, logSink: logLines.add);

      await repo.saveAll([
        Ticket(
          id: 'TICK-HTTP-1',
          client: 'client1@ua.com',
          topic: 'Аварія БД',
          priority: Priority.critical,
          status: TicketStatus.open,
          category: const Incident(),
          estimatedHours: 4,
          createdAt: DateTime.utc(2026, 12, 5),
        ),
        Ticket(
          id: 'TICK-HTTP-2',
          client: 'client2@ua.com',
          topic: 'Надати доступ',
          priority: Priority.low,
          status: TicketStatus.closed,
          category: const ServiceRequest(),
          estimatedHours: 1,
          createdAt: DateTime.utc(2026, 12, 5),
        ),
      ]);
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    test('9. GET /items підтримує фільтрацію за query-параметром і повертає UTF-8 JSON', () async {
      final req = shelf.Request(
        'GET',
        Uri.parse('http://localhost/items?priority=critical'),
      );
      final res = await handler(req);

      expect(res.statusCode, equals(HttpStatus.ok));
      expect(res.headers['content-type'], contains('application/json'));
      expect(res.headers['content-type'], contains('charset=utf-8'));

      final list = jsonDecode(await res.readAsString()) as List<Object?>;
      expect(list.length, equals(1));
      expect((list.first as Map<String, Object?>)['id'], equals('TICK-HTTP-1'));
      expect(logLines.single, contains('GET /items -> 200'));
    });

    test('10. GET /items/<id> повертає 200 для існуючого і 404 для відсутнього запису', () async {
      final okReq = shelf.Request(
        'GET',
        Uri.parse('http://localhost/items/TICK-HTTP-2'),
      );
      final okRes = await handler(okReq);
      expect(okRes.statusCode, equals(HttpStatus.ok));

      final missingReq = shelf.Request(
        'GET',
        Uri.parse('http://localhost/items/NO-SUCH-ID'),
      );
      final missingRes = await handler(missingReq);
      expect(missingRes.statusCode, equals(HttpStatus.notFound));
      final errBody =
          jsonDecode(await missingRes.readAsString()) as Map<String, Object?>;
      expect(errBody['statusCode'], equals(404));
    });

    test(
      '11. POST /items створює звернення (201) і відхиляє невалідне тіло (400)',
      () async {
        final validBody = jsonEncode({
          'id': 'TICK-HTTP-3',
          'client': 'new@ua.com',
          'topic': 'Кирилична тема звернення UTF-8',
          'priority': 'high',
          'status': 'open',
          'category': 'BUG',
          'estimatedHours': 3,
          'createdAt': '2026-12-06T12:00:00.000Z',
        });

        final createReq = shelf.Request(
          'POST',
          Uri.parse('http://localhost/items'),
          body: validBody,
          headers: {'content-type': 'application/json'},
        );
        final createRes = await handler(createReq);
        expect(createRes.statusCode, equals(HttpStatus.created));
        expect(await repo.findById('TICK-HTTP-3'), isNotNull);

        final badReq = shelf.Request(
          'POST',
          Uri.parse('http://localhost/items'),
          body: '{"id": "ONLY_ID"}',
          headers: {'content-type': 'application/json'},
        );
        final badRes = await handler(badReq);
        expect(badRes.statusCode, equals(HttpStatus.badRequest));
      },
    );
  });
}
