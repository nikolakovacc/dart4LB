# Changelog

Усі помітні зміни в проєкті `support_service` документуються в цьому файлі.

## 1.0.0 - 2026-12-11

### Added
- Перебудовано структуру проєкту за канонічною схемою Dart (`bin/`, `lib/`, `lib/src/`, `test/`).
- Створено публічний фасад `lib/support_service.dart` з директивами `export`.
- Додано моделі предметної області (`Ticket`, `TicketCategory`, `Priority`, `TicketStatus`) із ручною серіалізацією `toJson` та `fromJson`.
- Реалізовано файлове сховище `JsonTicketRepository` з використанням `package:path` (`p.join`) та потоковий імпорт великих CSV-файлів через `openRead()`.
- Додано клієнт зовнішнього REST API `ExternalTicketClient` (`package:http`) із класифікацією трьох рівнів мережевих збоїв.
- Реалізовано CLI-застосунок (`package:args`) з командами `list`, `add`, `import`, `sync`, опціями фільтрації, виведенням помилок у `stderr` і встановленням `exitCode`.
- Реалізовано HTTP-сервіс на базі `shelf` і `shelf_router` (`GET /items`, `GET /items/<id>`, `POST /items`, `GET /tickets`, `GET /tickets/<id>`, `POST /tickets`, `GET /health`) та middleware журналювання.
- Написано 11 модульних тестів (`package:test`), що охоплюють усі шари застосунку з підміною `http.Client`.
