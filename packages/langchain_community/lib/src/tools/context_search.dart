import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:langchain_core/tools.dart';

/// Searches Context.dev and returns a JSON list of titles, URLs and content.
///
/// Query-relevant Highlights are requested by default. When a page has no
/// available Highlights, its search description is returned with a `Search description:` label.
final class ContextSearchResultsTool
    extends Tool<String, ContextSearchResultsToolOptions, String> {
  /// Creates a search tool using a Context.dev API key.
  ///
  /// [timeout] covers both the request and response body. A supplied [client]
  /// remains owned by its caller; [close] only closes an internally created one.
  ContextSearchResultsTool({
    required this.apiKey,
    http.Client? client,
    this.timeout = const Duration(seconds: 30),
    super.defaultOptions = const ContextSearchResultsToolOptions(),
  }) : _client = client ?? http.Client(),
       _ownsClient = client == null,
       super(
         name: 'context_search',
         description:
             'Search the web for current information. Returns a JSON '
             'list of titles, source URLs and query-relevant content.',
         inputJsonSchema: {
           'type': 'object',
           'properties': {
             'query': {'type': 'string', 'description': 'The search query.'},
           },
           'required': ['query'],
         },
       );

  /// API key from https://context.dev.
  final String apiKey;

  /// Maximum duration of the complete HTTP exchange.
  final Duration timeout;

  final http.Client _client;
  final bool _ownsClient;
  static const int _maxResponseBytes = 2 * 1024 * 1024;

  @override
  String getInputFromJson(Map<String, dynamic> json) {
    final query = json['query'];
    if (query is! String) {
      throw const ToolException(message: 'Context search requires a query.');
    }
    return query;
  }

  @override
  Future<String> invokeInternal(
    String input, {
    ContextSearchResultsToolOptions? options,
  }) async {
    final count = (options ?? defaultOptions).maxResults;
    if (apiKey.trim().isEmpty || RegExp(r'[\x00-\x20\x7f]').hasMatch(apiKey)) {
      throw const ToolException(
        message: 'A valid Context API key is required.',
      );
    }
    if (input.trim().isEmpty ||
        input.runes.length > 500 ||
        count < 1 ||
        count > 100 ||
        timeout <= Duration.zero) {
      throw const ToolException(
        message:
            'Context search requires a query of '
            '1–500 characters, 1–100 results and a positive timeout.',
      );
    }
    final abort = Completer<void>();
    void cancel() {
      if (!abort.isCompleted) abort.complete();
    }

    final timer = Timer(timeout, cancel);
    try {
      return await _search(input, count, abort.future).timeout(timeout);
    } catch (_) {
      throw const ToolException(message: 'Context search request failed.');
    } finally {
      timer.cancel();
      cancel();
    }
  }

  Future<String> _search(String query, int count, Future<void> abort) async {
    final request =
        http.AbortableRequest(
            'POST',
            Uri.https('api.context.dev', '/v1/web/search'),
            abortTrigger: abort,
          )
          ..followRedirects = false
          ..headers.addAll({
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          })
          ..body = jsonEncode({
            'query': query,
            'numResults': count,
            'highlightsOptions': {'enabled': true},
          });
    final response = await _client.send(request);
    if (response.statusCode != 200) {
      await response.stream.listen(null).cancel();
      throw ToolException(
        message:
            'Context search returned HTTP '
            '${response.statusCode}.',
      );
    }
    final bytes = <int>[];
    await for (final chunk in response.stream) {
      if (bytes.length + chunk.length > _maxResponseBytes) {
        throw const ToolException(
          message: 'Context search response is too large.',
        );
      }
      bytes.addAll(chunk);
    }
    final data = jsonDecode(utf8.decode(bytes));
    if (data is! Map<String, dynamic> ||
        data['results'] is! List ||
        (data.containsKey('partial') && data['partial'] != false)) {
      throw const ToolException(message: 'Invalid Context search response.');
    }
    return jsonEncode(
      (data['results'] as List).take(count).map(_result).toList(),
    );
  }

  Map<String, String> _result(dynamic row) {
    if (row is! Map<String, dynamic> ||
        row['title'] is! String ||
        row['url'] is! String ||
        (row['description'] != null && row['description'] is! String)) {
      throw const ToolException(message: 'Invalid Context search result.');
    }
    final rawUrl = row['url'] as String;
    final url = Uri.tryParse(rawUrl);
    if (url == null ||
        !['https', 'http'].contains(url.scheme) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty ||
        RegExp(
          r'[\x00-\x20\x7f/\\?#@]',
        ).hasMatch(Uri.decodeComponent(url.host)) ||
        RegExp(r'[\x00-\x20\x7f\\]').hasMatch(rawUrl) ||
        url.authority.endsWith(':') ||
        (url.hasPort && (url.port < 1 || url.port > 65535))) {
      throw const ToolException(message: 'Invalid Context search result URL.');
    }
    var content =
        'Search description: ${(row['description'] as String?) ?? ''}';
    final highlights = row['highlights'];
    if (highlights != null) {
      if (highlights is! Map<String, dynamic> ||
          highlights['code'] is! String) {
        throw const ToolException(
          message: 'Invalid Context search Highlights.',
        );
      }
      if (highlights['code'] == 'SUCCESS') {
        final passages = highlights['highlights'];
        if (passages is! List ||
            passages.any((dynamic text) => text is! String)) {
          throw const ToolException(
            message: 'Invalid Context search Highlights.',
          );
        }
        final nonEmpty = passages.cast<String>().where(
          (text) => text.trim().isNotEmpty,
        );
        if (nonEmpty.isNotEmpty) content = nonEmpty.join('\n\n');
      }
    }
    return {
      'title': row['title'] as String,
      'url': row['url'] as String,
      'content': content,
    };
  }

  @override
  void close() {
    if (_ownsClient) _client.close();
  }
}

/// Options for [ContextSearchResultsTool].
class ContextSearchResultsToolOptions extends ToolOptions {
  /// Creates search options. Highlights are always requested.
  const ContextSearchResultsToolOptions({this.maxResults = 10});

  /// Maximum number of results, from 1 to 100.
  final int maxResults;
}
