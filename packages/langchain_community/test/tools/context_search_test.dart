import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:http/testing.dart';
import 'package:langchain_community/langchain_community.dart';
import 'package:langchain_core/tools.dart';
import 'package:test/test.dart';

const _key = 'synthetic-context-key';

Map<String, Object?> _row({
  Object? highlights = const {
    'code': 'SUCCESS',
    'highlights': ['Relevant passage'],
  },
}) => {
  'title': '',
  'url': 'https://example.com/page',
  'description': 'Search description',
  'highlights': highlights,
};

http.Response _response(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

Future<String> _invoke(Object? body) {
  final client = MockClient((_) async => _response(body));
  final tool = ContextSearchResultsTool(apiKey: _key, client: client);
  addTearDown(client.close);
  return tool.invoke('Dart documentation');
}

void main() {
  test('native JSON tool input sends Highlights and options', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), 'https://api.context.dev/v1/web/search');
      expect(request.headers['Authorization'], 'Bearer $_key');
      expect(jsonDecode(request.body), {
        'query': 'Dart documentation',
        'numResults': 20,
        'highlightsOptions': {'enabled': true},
      });
      return _response({
        'results': [_row()],
      });
    });
    addTearDown(client.close);
    final tool = ContextSearchResultsTool(apiKey: _key, client: client);
    final result = await tool.invoke(
      tool.getInputFromJson({'query': 'Dart documentation'}),
      options: const ContextSearchResultsToolOptions(maxResults: 20),
    );
    expect(jsonDecode(result), [
      {
        'title': '',
        'url': 'https://example.com/page',
        'content': 'Relevant passage',
      },
    ]);
  });

  test('successful empty results are a JSON list', () async {
    expect(await _invoke({'results': <Object?>[]}), '[]');
  });

  for (final highlights in [
    null,
    {
      'code': 'FAILED',
      'highlights': ['Do not use'],
    },
    {
      'code': 'FUTURE_STATUS',
      'highlights': ['Do not use'],
    },
    {'code': 'SUCCESS', 'highlights': <String>[]},
  ]) {
    test(
      'unavailable Highlights fall back to description: $highlights',
      () async {
        final result = jsonDecode(
          await _invoke({
            'results': [_row(highlights: highlights)],
          }),
        );
        expect(
          ((result as List<dynamic>).single as Map<String, dynamic>)['content'],
          'Search description: Search description',
        );
      },
    );
  }

  final malformed = <Object?>[
    null,
    [],
    {},
    {'results': null},
    {'results': <String, Object?>{}, 'partial': false},
    {'results': <Object?>[], 'partial': true},
    {'results': <Object?>[], 'partial': 'false'},
    {
      'results': [null],
    },
    {
      'results': [
        {..._row(), 'title': null},
      ],
    },
    {
      'results': [
        {..._row(), 'description': <Object?>[]},
      ],
    },
    {
      'results': [
        _row(highlights: {'code': 'SUCCESS', 'highlights': 'bad'}),
      ],
    },
    {
      'results': [
        _row(
          highlights: {
            'code': 'SUCCESS',
            'highlights': [1],
          },
        ),
      ],
    },
    {
      'results': [_row(highlights: 'bad')],
    },
    for (final url in [
      'javascript:alert(1)',
      'https:///missing',
      'https://user:pass@example.com',
      'https://example.com:0',
      'https://example.com:bad',
    ])
      {
        'results': [
          {..._row(), 'url': url},
        ],
      },
  ];
  for (var index = 0; index < malformed.length; index++) {
    test('rejects malformed response $index', () async {
      await expectLater(
        _invoke(malformed[index]),
        throwsA(isA<ToolException>()),
      );
    });
  }

  test(
    'valid false partial and null Highlights preserve description',
    () async {
      expect(
        jsonDecode(
          await _invoke({
            'results': [_row(highlights: null)],
            'partial': false,
          }),
        ),
        isNotEmpty,
      );
    },
  );

  test(
    'validates key, query, Unicode length, count and timeout before HTTP',
    () async {
      var requests = 0;
      final client = MockClient((_) async {
        requests++;
        return _response({'results': <Object?>[]});
      });
      addTearDown(client.close);
      for (final key in ['', ' ', 'bad\nkey']) {
        final tool = ContextSearchResultsTool(apiKey: key, client: client);
        await expectLater(tool.invoke('query'), throwsA(isA<ToolException>()));
      }
      final tool = ContextSearchResultsTool(apiKey: _key, client: client);
      for (final query in ['', ' ', List.filled(501, '😀').join()]) {
        await expectLater(tool.invoke(query), throwsA(isA<ToolException>()));
      }
      for (final count in [0, -1, 101]) {
        await expectLater(
          tool.invoke(
            'query',
            options: ContextSearchResultsToolOptions(maxResults: count),
          ),
          throwsA(isA<ToolException>()),
        );
      }
      final invalid = ContextSearchResultsTool(
        apiKey: _key,
        client: client,
        timeout: Duration.zero,
      );
      await expectLater(invalid.invoke('query'), throwsA(isA<ToolException>()));
      expect(requests, 0);
      await tool.invoke(List.filled(500, '😀').join());
      expect(requests, 1);
    },
  );

  for (final status in [401, 402, 429, 500]) {
    test('status $status never reflects a provider payload', () async {
      final client = MockClient(
        (_) async => _response({'error': _key}, status),
      );
      addTearDown(client.close);
      final tool = ContextSearchResultsTool(apiKey: _key, client: client);
      try {
        await tool.invoke('query');
        fail('Expected an error');
      } catch (error, stack) {
        expect(error, isA<ToolException>());
        expect('$error\n$stack', isNot(contains(_key)));
      }
    });
  }

  test(
    'transport errors and invalid JSON do not leak raw or escaped keys',
    () async {
      for (final client in [
        MockClient(
          (_) async => throw http.ClientException(
            'secret $_key repr \\x73ynthetic-context-key',
          ),
        ),
        MockClient((_) async => http.Response('invalid $_key', 200)),
        MockClient(
          (_) async => http.Response('x' * (2 * 1024 * 1024 + 1), 200),
        ),
      ]) {
        addTearDown(client.close);
        final tool = ContextSearchResultsTool(apiKey: _key, client: client);
        try {
          await tool.invoke('query');
          fail('Expected an error');
        } catch (error, stack) {
          expect(error, isA<ToolException>());
          expect('$error\n$stack', isNot(contains(_key)));
          expect('$error\n$stack', isNot(contains(r'\x73ynthetic')));
        }
      }
    },
  );

  for (final stallBody in [false, true]) {
    test(
      'deadline aborts stalled ${stallBody ? 'body' : 'headers'} and preserves shared client',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final sockets = <HttpResponse>[];
        final subscription = server.listen((request) async {
          await request.drain<void>();
          sockets.add(request.response);
          if (request.uri.path == '/health') {
            request.response.write('healthy');
            await request.response.close();
          } else if (stallBody) {
            request.response.contentLength = 10000;
            request.response.write('{');
            await request.response.flush();
          }
        });
        final client = _LocalClient(
          Uri.parse('http://127.0.0.1:${server.port}'),
        );
        addTearDown(() async {
          client.close();
          for (final response in sockets) {
            try {
              await response.close();
            } catch (_) {}
          }
          await subscription.cancel();
          await server.close(force: true);
        });
        final tool = ContextSearchResultsTool(
          apiKey: _key,
          client: client,
          timeout: const Duration(milliseconds: 100),
        );
        await expectLater(tool.invoke('query'), throwsA(isA<ToolException>()));
        await expectLater(
          client.aborted.future.timeout(const Duration(seconds: 2)),
          completes,
        );
        tool.close();
        expect(client.closed, isFalse);
        final health = await client.get(
          Uri.parse('https://api.context.dev/health'),
        );
        expect(health.body, 'healthy');
      },
    );
  }
}

final class _LocalClient extends http.BaseClient {
  _LocalClient(this.base);
  final Uri base;
  final http.Client _client = IOClient();
  final Completer<void> aborted = Completer<void>();
  bool closed = false;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final abort = request is http.AbortableRequest
        ? request.abortTrigger
        : null;
    final local =
        http.AbortableRequest(
            request.method,
            base.resolve(request.url.path),
            abortTrigger: abort,
          )
          ..headers.addAll(request.headers)
          ..bodyBytes = await request.finalize().toBytes();
    try {
      final response = await _client.send(local);
      return http.StreamedResponse(
        response.stream.handleError((Object error, StackTrace stack) {
          if (error is http.RequestAbortedException && !aborted.isCompleted) {
            aborted.complete();
          }
          Error.throwWithStackTrace(error, stack);
        }),
        response.statusCode,
      );
    } on http.RequestAbortedException {
      if (!aborted.isCompleted) aborted.complete();
      rethrow;
    }
  }

  @override
  void close() {
    closed = true;
    _client.close();
  }
}
