# GreenPT

Use `ChatOpenAI` with the [GreenPT Chat Completions API](https://docs.greenpt.ai/get-started).
The EU base URL includes `/v1`. The client adds the chat route.

## Run a chat request

Add `langchain` and `langchain_openai` to your Dart project. Set `GREENPT_API_KEY` in
the environment of your Dart process and run this example on the server.

```dart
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
```

The response may contain multiple content blocks. Use `contentAsString` to
print the assistant’s text. The [Models API](https://docs.greenpt.ai/models)
lists the model IDs available to your key.

## Using Flutter

Keep the key on a server you control. A Flutter app can send the prompt to
your authenticated backend and receive the text it returns. Bundling a
provider key in a mobile or web build exposes it to clients.
