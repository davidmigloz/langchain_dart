import 'package:langchain_core/language_models.dart';
import 'package:langchain_ollama/src/llms/mappers.dart';
import 'package:ollama_dart/ollama_dart.dart';
import 'package:test/test.dart';

void main() {
  test('maps usage, finish reason and metadata of the final stream event', () {
    const event = GenerateStreamEvent(
      model: 'qwen3',
      response: '',
      done: true,
      doneReason: DoneReason.length,
      totalDuration: 100,
      loadDuration: 10,
      promptEvalCount: 5,
      promptEvalDuration: 20,
      evalCount: 7,
      evalDuration: 30,
    );

    final result = event.toLLMResult('response-1', streaming: true);

    expect(result.finishReason, FinishReason.length);
    expect(
      result.usage,
      const LanguageModelUsage(
        promptTokens: 5,
        responseTokens: 7,
        totalTokens: 12,
      ),
    );
    expect(result.metadata, {
      'model': 'qwen3',
      'created_at': null,
      'done': true,
      'total_duration': 100,
      'load_duration': 10,
      'prompt_eval_count': 5,
      'prompt_eval_duration': 20,
      'eval_count': 7,
      'eval_duration': 30,
    });
  });

  test('falls back to stop when the final event has no done reason', () {
    const event = GenerateStreamEvent(done: true);

    final result = event.toLLMResult('response-1', streaming: true);

    expect(result.finishReason, FinishReason.stop);
  });

  test('leaves finish reason and usage empty mid stream', () {
    const event = GenerateStreamEvent(response: 'Hello', done: false);

    final result = event.toLLMResult('response-1', streaming: true);

    expect(result.output, 'Hello');
    expect(result.finishReason, FinishReason.unspecified);
    expect(result.usage, const LanguageModelUsage());
  });
}
