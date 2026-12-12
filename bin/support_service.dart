/// Точка входу консольного застосунку реєстру звернень до підтримки.
library;

import 'dart:io';

import 'package:support_service/support_service.dart';

Future<void> main(List<String> arguments) async {
  exitCode = await runCli(arguments);
}
