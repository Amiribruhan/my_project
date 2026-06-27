import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;
import 'dart:convert';

class ApiException implements Exception {
  final String message;
  final String? code;

  ApiException({required this.message, this.code});

  @override
  String toString() =>
      'ApiException: $message${code != null ? ' (Code: $code)' : ''}';
}

class ChatApiService {
  String _apiKey = '';
  String _apiEndpoint = 'https://api.openai.com/v1/chat/completions';
  String _model = 'gpt-3.5-turbo';
  Duration _timeout = const Duration(seconds: 30);

  ChatApiService() {
    _initializeFromEnv();
  }

  void _initializeFromEnv() {
    _apiKey = dotenv.get('OPENAI_API_KEY', fallback: '');
    final apiBaseUrl = dotenv.get('API_BASE_URL', fallback: '');
    _apiEndpoint = apiBaseUrl.isNotEmpty
        ? apiBaseUrl
        : dotenv.get(
            'OPENAI_API_ENDPOINT',
            fallback: 'https://api.openai.com/v1/chat/completions',
          );
    _model = dotenv.get('OPENAI_MODEL', fallback: 'gpt-3.5-turbo');
    final timeoutSeconds =
        int.tryParse(dotenv.get('API_TIMEOUT_SECONDS', fallback: '30')) ?? 30;
    _timeout = Duration(seconds: timeoutSeconds);

    if (_apiKey.isEmpty) {
      throw ApiException(
        message: 'OPENAI_API_KEY is not configured in .env file',
        code: 'CONFIG_ERROR',
      );
    }
  }

  Future<String> sendMessage(
    String userMessage, {
    List<Map<String, dynamic>>? conversationHistory,
  }) async {
    try {
      final messages = _buildMessageList(userMessage, conversationHistory);

      final response = await http
          .post(
            Uri.parse(_apiEndpoint),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $_apiKey',
            },
            body: jsonEncode({
              'model': _model,
              'messages': messages,
              'temperature': 0.7,
              'max_tokens': 2000,
              'top_p': 1.0,
              'frequency_penalty': 0.0,
              'presence_penalty': 0.0,
            }),
          )
          .timeout(
            _timeout,
            onTimeout: () {
              throw ApiException(
                message:
                    'API request timed out after ${_timeout.inSeconds} seconds',
                code: 'TIMEOUT',
              );
            },
          );

      return _parseResponse(response);
    } catch (e) {
      if (e is ApiException) {
        rethrow;
      }
      throw ApiException(
        message: 'Failed to send message: ${e.toString()}',
        code: 'REQUEST_ERROR',
      );
    }
  }

  List<Map<String, dynamic>> _buildMessageList(
    String userMessage,
    List<Map<String, dynamic>>? conversationHistory,
  ) {
    final messages = <Map<String, dynamic>>[
      {
        'role': 'system',
        'content':
            'You are CyberGuard, a helpful cybersecurity awareness chatbot. You provide expert advice on cybersecurity topics including phishing prevention, password security, malware protection, data privacy, and secure practices. Keep responses concise, practical, and actionable.',
      },
    ];

    // Add conversation history
    if (conversationHistory != null && conversationHistory.isNotEmpty) {
      messages.addAll(conversationHistory);
    }

    // Add current user message
    messages.add({'role': 'user', 'content': userMessage});

    return messages;
  }

  String _parseResponse(http.Response response) {
    if (response.statusCode == 200) {
      try {
        final jsonResponse = jsonDecode(response.body) as Map<String, dynamic>;
        final choices = jsonResponse['choices'] as List<dynamic>?;

        if (choices != null && choices.isNotEmpty) {
          final message = choices[0]['message'] as Map<String, dynamic>?;
          if (message != null) {
            return message['content'] as String? ?? 'No response received';
          }
        }

        throw ApiException(
          message: 'Invalid response format from API',
          code: 'PARSE_ERROR',
        );
      } catch (e) {
        if (e is ApiException) rethrow;
        throw ApiException(
          message: 'Failed to parse API response: ${e.toString()}',
          code: 'PARSE_ERROR',
        );
      }
    } else if (response.statusCode == 401) {
      throw ApiException(
        message: 'Invalid or expired API key',
        code: 'AUTH_ERROR',
      );
    } else if (response.statusCode == 429) {
      throw ApiException(
        message: 'API rate limit exceeded. Please try again later.',
        code: 'RATE_LIMIT',
      );
    } else if (response.statusCode == 500) {
      throw ApiException(
        message: 'API server error. Please try again later.',
        code: 'SERVER_ERROR',
      );
    } else {
      throw ApiException(
        message: 'API request failed with status code ${response.statusCode}',
        code: 'HTTP_ERROR',
      );
    }
  }
}
