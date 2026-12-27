// ignore_for_file: avoid_print
import 'dart:io';

import 'package:langchain/langchain.dart';
import 'package:langchain_openai/langchain_openai.dart';

Future<void> main() async {
  final key = Platform.environment['GREENPT_API_KEY'];
  if (key == null || key.isEmpty) {
    throw StateError('Set GREENPT_API_KEY before running this example.');
  }

  final chat = ChatOpenAI(
    apiKey: key,
    baseUrl: 'https://api.greenpt.ai/v1',
    // With API credits, you can also use 'glm-5.4'.
    defaultOptions: const ChatOpenAIOptions(model: 'deepseek-v4.1-flash-1214'),
  );
  try {
    final answer = await chat.invoke(
      PromptValue.string(
        'When would you use a Dart stream instead of a Future?',
      ),
    );
    print(answer.output.contentAsString);
  } finally {
    chat.close();
  }
}
