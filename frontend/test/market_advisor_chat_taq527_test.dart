// TAQ-527: the AI market advisor is a real Gemini conversation. The user's own question and the earlier
// turns reach the model, the badge names the model the server answered with, a failure is an error with
// a retry (never canned text), and the suggestions are not tied to one city.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/core/services/gemini_gateway.dart';
import 'package:tashil_real_estate/features/market_index/services/ai_market_index_service.dart';
import 'package:tashil_real_estate/features/market_index/services/market_advisor_chat.dart';
import 'package:tashil_real_estate/features/market_index/widgets/ai_market_analyst_chat_dialog.dart';

Widget _app(Locale locale) => MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('ar'), Locale('en'), Locale('hi')],
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      home: const Scaffold(body: Center(child: AiMarketAnalystChatDialog())),
    );

Map<String, dynamic> _answer(String text, {String model = 'gemini-3.8-flash', List<Map<String, dynamic>> chunks = const []}) => {
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {'text': text}
            ]
          },
          'finishReason': 'STOP',
          if (chunks.isNotEmpty) 'groundingMetadata': {'groundingChunks': chunks},
        }
      ],
      'modelVersion': model,
    };

String _lastText(Map<String, dynamic> payload) {
  final contents = (payload['request'] as Map)['contents'] as List;
  return ((contents.last as Map)['parts'] as List).first['text'] as String;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    CountryController.setCountry('EG');
    LocaleController.currentLocale.value = const Locale('ar');
  });
  tearDown(() {
    GeminiGateway.callOverride = null;
    GeminiGateway.servedModel.value = null;
  });

  group('request', () {
    test('sends the user question, the history, a system prompt and Google Search grounding', () {
      final request = MarketAdvisorChat.buildRequest(
        question: 'عاوز التسمر في الإسكندرية',
        countryCode: 'EG',
        langCode: 'ar',
        history: const [
          MarketAdvisorTurn(fromUser: true, text: 'first'),
          MarketAdvisorTurn(fromUser: false, text: 'answer'),
        ],
        now: DateTime(2026, 12, 14),
      );
      final contents = request['contents'] as List;
      expect(contents.map((c) => (c as Map)['role']), ['user', 'model', 'user']);
      expect(((contents.last as Map)['parts'] as List).first['text'], 'عاوز التسمر في الإسكندرية');
      expect(request['tools'], [
        {'google_search': {}}
      ]);
      final system = (((request['system_instruction'] as Map)['parts'] as List).first as Map)['text'] as String;
      expect(system, contains('Tashil Aqar'));
      expect(system, contains('Google Search'));
      expect(system, contains('2026-12-14'));
      expect(system, contains('Never invent'));
      expect(jsonEncode(request), isNot(contains('Gemini 1.5')));
    });

    test('keeps only the recent turns, starts with the user and clips long turns', () {
      final history = [
        for (var i = 0; i < 20; i++) MarketAdvisorTurn(fromUser: i.isEven, text: 'turn $i ${'x' * 5000}'),
      ];
      final request = MarketAdvisorChat.buildRequest(question: 'next', countryCode: 'AE', langCode: 'en', history: history);
      final contents = request['contents'] as List;
      expect(contents.length, lessThanOrEqualTo(MarketAdvisorChat.maxHistoryTurns + 1));
      expect((contents.first as Map)['role'], 'user');
      for (final c in contents) {
        expect((((c as Map)['parts'] as List).first['text'] as String).length, lessThanOrEqualTo(MarketAdvisorChat.maxQuestionChars));
      }
      // well inside the server's 24 contents and 40000 characters
      final total = contents.fold<int>(0, (sum, c) => sum + (((c as Map)['parts'] as List).first['text'] as String).length);
      expect(total, lessThanOrEqualTo(MarketAdvisorChat.maxHistoryTurns * MarketAdvisorChat.maxTurnChars + MarketAdvisorChat.maxQuestionChars));
      final system = MarketAdvisorChat.systemPrompt(countryCode: 'AE', langCode: 'en', now: DateTime(2026, 12, 14));
      expect(total + system.length, lessThan(40000)); // the server's text cap
    });
  });

  group('response', () {
    http.Response ok(Map<String, dynamic> data) =>
        http.Response(jsonEncode(data), 200, headers: const {'content-type': 'application/json; charset=utf-8'});

    test('reads the text, the served model and the Google Search sources', () {
      final reply = MarketAdvisorChat.parseResponse(ok(_answer('جواب', chunks: [
        {'web': {'uri': 'https://example.com/a', 'title': 'example.com'}},
        {'web': {'uri': 'https://example.com/b', 'title': 'Example.com'}},
        {'web': {'uri': 'javascript:alert(1)', 'title': 'bad'}},
        {'web': {'uri': 'https://other.org/x'}},
      ])));
      expect(reply.text, 'جواب');
      expect(reply.model, 'gemini-3.8-flash');
      expect(reply.sources.map((s) => s.title), ['example.com', 'other.org']);
    });

    test('drops thought parts', () {
      final data = jsonDecode(jsonEncode(_answer('x'))) as Map<String, dynamic>;
      ((data['candidates'] as List).first['content']['parts'] as List).insert(0, {'text': 'thinking...', 'thought': true});
      expect(MarketAdvisorChat.parseResponse(ok(data)).text, 'x');
    });

    test('names each failure and never returns text for them', () {
      MarketAdvisorFailure failure(http.Response r) {
        try {
          MarketAdvisorChat.parseResponse(r);
        } on MarketAdvisorException catch (e) {
          return e.failure;
        }
        fail('expected a MarketAdvisorException');
      }

      expect(failure(http.Response('{}', 429)), MarketAdvisorFailure.rateLimited);
      expect(failure(http.Response('{}', 504)), MarketAdvisorFailure.timeout);
      expect(failure(http.Response('{}', 503)), MarketAdvisorFailure.unavailable);
      expect(failure(http.Response('not json', 200)), MarketAdvisorFailure.unavailable);
      expect(failure(ok({'candidates': []})), MarketAdvisorFailure.empty);
      expect(failure(ok({'promptFeedback': {'blockReason': 'SAFETY'}})), MarketAdvisorFailure.blocked);
      expect(
        failure(ok({
          'candidates': [
            {'finishReason': 'SAFETY'}
          ]
        })),
        MarketAdvisorFailure.blocked,
      );
    });
  });

  test('the service does not fall back to canned text when Gemini fails', () async {
    GeminiGateway.callOverride = (_) async => throw Exception('network down');
    await expectLater(
      AiMarketIndexService().askMarketAnalyst(userQuery: 'q', countryCode: 'EG', langCode: 'ar'),
      throwsA(isA<MarketAdvisorException>().having((e) => e.failure, 'failure', MarketAdvisorFailure.unavailable)),
    );
  });

  test('markdown from Gemini is shown as bold and bullets, not raw asterisks', () {
    const base = TextStyle(fontSize: 13);
    final spans = advisorMarkdownSpans('## Title\n* **Rent:** 20k\n- plain *italic* item\n2 * 3 = 6', base);
    final plain = TextSpan(children: spans).toPlainText();
    expect(plain, 'Title\n• Rent: 20k\n• plain italic item\n2 * 3 = 6');
    final bold = spans.whereType<TextSpan>().where((s) => s.style?.fontWeight == FontWeight.bold).map((s) => s.text);
    expect(bold, containsAll(['Title', 'Rent:']));
    expect(advisorTextDirection('عاوز أشتري'), TextDirection.rtl);
    expect(advisorTextDirection('Is it a good time?'), TextDirection.ltr);
  });

  for (final code in ['ar', 'en', 'hi']) {
    testWidgets('$code: opens neutral, answers with the real model, sends history and keeps no canned text', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      LocaleController.currentLocale.value = Locale(code);
      final calls = <Map<String, dynamic>>[];
      GeminiGateway.callOverride = (payload) async {
        calls.add(payload);
        return _answer(calls.length == 1 ? 'first real answer' : 'second real answer', chunks: [
          {'web': {'uri': 'https://example.com/a', 'title': 'example.com'}}
        ]);
      };

      await tester.pumpWidget(_app(Locale(code)));
      await tester.pumpAndSettle();

      // no fixed model name, no fixed Cairo/Zayed questions, no canned analysis
      expect(find.text('Gemini 1.5 Flash'), findsNothing);
      final loc = AppLocalizations(Locale(code));
      expect(find.text(loc.tr('serverConfiguredModel')), findsOneWidget);
      for (final key in ['aiAdvisorChip1', 'aiAdvisorChip2', 'aiAdvisorChip3']) {
        final chip = loc.tr(key);
        expect(chip, isNot(key));
        expect(find.text(chip), findsOneWidget);
        expect(chip, isNot(matches(RegExp('التجمع|زايد|Zayed|Cairo|Dubai|Marina|القاهرة|دبي|दुबई|काहिरा'))));
      }
      expect(find.textContaining('18.5', findRichText: true), findsNothing);

      // 1) a question the old canned text could not answer
      await tester.enterText(find.byType(TextField), 'عاوز التسمر في الإسكندرية');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(calls, hasLength(1));
      expect(calls.first['feature'], 'market_index');
      expect(_lastText(calls.first), 'عاوز التسمر في الإسكندرية');
      expect(find.textContaining('first real answer', findRichText: true), findsOneWidget);
      expect(find.text('gemini-3.8-flash'), findsOneWidget);
      expect(find.text('example.com'), findsOneWidget);
      // the chips are only the starting point
      expect(find.text(loc.tr('aiAdvisorChip1')), findsNothing);

      // 2) a follow-up carries the whole conversation
      await tester.enterText(find.byType(TextField), 'وايه عن العجمي؟');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
      expect(calls, hasLength(2));
      final contents = (calls.last['request'] as Map)['contents'] as List;
      expect(contents.map((c) => (c as Map)['role']), ['user', 'model', 'user']);
      expect(((contents[1] as Map)['parts'] as List).first['text'], 'first real answer');
      expect(_lastText(calls.last), 'وايه عن العجمي؟');
      expect(find.textContaining('second real answer', findRichText: true), findsOneWidget);
    });
  }

  testWidgets('a failed call shows an error with a retry, never an answer; retry asks the same question again', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    var attempt = 0;
    final questions = <String>[];
    GeminiGateway.callOverride = (payload) async {
      questions.add(_lastText(payload));
      attempt++;
      if (attempt == 1) throw Exception('network down');
      return _answer('real answer after retry');
    };

    await tester.pumpWidget(_app(const Locale('ar')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'سؤال');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();

    final loc = AppLocalizations(const Locale('ar'));
    expect(find.byKey(const ValueKey('advisor-error')), findsOneWidget);
    expect(find.text(loc.tr('aiAdvisorErrorGeneric')), findsOneWidget);
    expect(find.textContaining('18.5', findRichText: true), findsNothing);
    expect(find.textContaining('التجمع', findRichText: true), findsNothing);

    await tester.tap(find.byKey(const ValueKey('advisor-retry')));
    await tester.pumpAndSettle();
    expect(questions, ['سؤال', 'سؤال']);
    expect(find.byKey(const ValueKey('advisor-error')), findsNothing);
    expect(find.textContaining('real answer after retry', findRichText: true), findsOneWidget);
    expect(find.text('gemini-3.8-flash'), findsOneWidget);
  });
}
