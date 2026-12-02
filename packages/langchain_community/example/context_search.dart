import 'dart:io';

import 'package:langchain_community/langchain_community.dart';

Future<void> main() async {
  final tool = ContextSearchResultsTool(
    apiKey: Platform.environment['CONTEXT_DEV_API_KEY']!,
  );
  try {
    final result = await tool.invoke(
      'Dart asynchronous programming documentation',
    );
    stdout.writeln(result);
  } finally {
    tool.close();
  }
}
