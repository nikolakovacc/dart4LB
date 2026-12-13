/// Точка входу HTTP-сервісу реєстру звернень на базі пакета shelf.
library;

import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shelf/shelf_io.dart' as io;
import 'package:support_service/support_service.dart';

Future<void> main(List<String> arguments) async {
  final portRaw = Platform.environment['PORT'];
  final port = portRaw != null
      ? int.tryParse(portRaw) ?? defaultServerPort
      : defaultServerPort;
  final dataDir = arguments.isNotEmpty
      ? arguments.first
      : p.join(Directory.current.path, defaultDataDirName);

  final repository = JsonTicketRepository(dataDirectory: dataDir);
  final handler = buildTicketServiceHandler(repository);

  final server = await io.serve(handler, InternetAddress.anyIPv4, port);
  stdout.writeln(
    'HTTP-сервіс support_service запущено на http://${server.address.host}:${server.port}',
  );
  stdout.writeln('Каталог даних: ${repository.dataDirectory}');
}
