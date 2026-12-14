// TAQ-527: the AI market advisor is a real Gemini conversation. The user's own question and the earlier
// turns reach the model, the badge names the model the server answered with, a failure is an error with
// a retry (never canned text), Google Search Suggestions are shown with grounded answers, and the
// suggestions are not tied to one city.
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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

/// What the Gemini API returns in searchEntryPoint.renderedContent (shortened): styles, an svg logo and the
/// chips as links. Two extra links and a script are added to prove the client only reads Google chip links.
const String _renderedContent = '''
<style>
.container { align-items: center; display: flex; }
.chip { display: inline-block; border: solid 1px; }
</style>
<div class="container">
  <div class="headline"><svg width="18" height="18" viewBox="0 0 18 18"><path d="M0 0h18v18H0z"/></svg></div>
  <div class="carousel">
<a class="chip" href="https://www.google.com/search?q=%D8%B3%D8%B9%D8%B1+%D8%A7%D9%84%D9%85%D8%AA%D8%B1&client=app-vertex-grounding&safesearch=active">سعر المتر في الاسكندرية 2026</a>
<a class="chip" href="https://www.google.com/search?q=alexandria+rent&amp;client=app-vertex-grounding">Alexandria &amp; rent <b>prices</b></a>
<a class="chip" href="javascript:alert(1)">bad script link</a>
<a class="chip" href="https://evil.example.com/search?q=x">not google</a>
<a class="chip" href="https://www.google.com.evil.example.com/search?q=x">look-alike host</a>
<a class="chip" href="http://www.google.com/search?q=plain">not https</a>
<a class="chip" href="https://user:pw@www.google.com/search?q=x">credentials</a>
<a class="chip" href="https://www.google.com/search?q=empty"> <svg/> </a>
  </div>
</div>
<script>alert('x')</script>''';

Map<String, dynamic> _answer(
  String text, {
  String model = 'gemini-3.8-flash',
  List<Map<String, dynamic>> chunks = const [],
  String? rendered,
}) =>
    {
      'candidates': [
        {
          'content': {
            'role': 'model',
            'parts': [
              {'text': text}
            ]
          },
          'finishReason': 'STOP',
          if (chunks.isNotEmpty || rendered != null)
            'groundingMetadata': {
              if (chunks.isNotEmpty) 'groundingChunks': chunks,
              if (rendered != null) 'searchEntryPoint': {'renderedContent': rendered},
            },
        }
      ],
      'modelVersion': model,
    };

http.Response _ok(Map<String, dynamic> data) =>
    http.Response(jsonEncode(data), 200, headers: const {'content-type': 'application/json; charset=utf-8'});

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
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), null);
  });

  group('request', () {
    test('sends the question and the history; the system prompt, model and sampling are the server\'s', () {
      final request = MarketAdvisorChat.buildRequest(
        question: 'عاوز التسمر في الإسكندرية',
        history: const [
          MarketAdvisorTurn(fromUser: true, text: 'first'),
          MarketAdvisorTurn(fromUser: false, text: 'answer'),
        ],
      );
      final contents = request['contents'] as List;
      expect(contents.map((c) => (c as Map)['role']), ['user', 'model', 'user']);
      expect(((contents.last as Map)['parts'] as List).first['text'], 'عاوز التسمر في الإسكندرية');
      // no instructions for the server to trust, no temperature (Gemini 3.x runs at its default)
      expect(request.containsKey('system_instruction'), isFalse);
      expect(request.containsKey('systemInstruction'), isFalse);
      expect(request['generationConfig'], {'maxOutputTokens': 4096});
      expect(jsonEncode(request), isNot(contains('temperature')));
      expect(jsonEncode(request), isNot(contains('thinking')));
      expect(request['tools'], [
        {'google_search': {}}
      ]);
      expect(MarketAdvisorChat.context(countryCode: 'AE', langCode: 'hi'), {'country': 'AE', 'lang': 'hi'});
      expect(MarketAdvisorChat.context(countryCode: 'xx', langCode: 'fr'), {'country': 'EG', 'lang': 'en'});
    });

    test('keeps only the recent turns, starts with the user and clips long turns', () {
      final history = [
        for (var i = 0; i < 20; i++) MarketAdvisorTurn(fromUser: i.isEven, text: 'turn $i ${'x' * 5000}'),
      ];
      final request = MarketAdvisorChat.buildRequest(question: 'next', history: history);
      final contents = request['contents'] as List;
      // the server accepts 21 contents: 10 turns plus the question
      expect(contents.length, lessThanOrEqualTo(21));
      expect(contents.length, lessThanOrEqualTo(MarketAdvisorChat.maxHistoryTurns + 1));
      expect((contents.first as Map)['role'], 'user');
      for (var i = 0; i < contents.length; i++) {
        expect((contents[i] as Map)['role'], i.isEven ? 'user' : 'model');
        expect((((contents[i] as Map)['parts'] as List).first['text'] as String).length, lessThanOrEqualTo(MarketAdvisorChat.maxQuestionChars));
      }
    });

    test('a question that failed and was followed by a new one never leaves two user turns in a row', () {
      final request = MarketAdvisorChat.buildRequest(
        question: 'second question',
        history: const [
          MarketAdvisorTurn(fromUser: true, text: 'q1'),
          MarketAdvisorTurn(fromUser: false, text: 'a1'),
          MarketAdvisorTurn(fromUser: true, text: 'failed q2'),
        ],
      );
      final contents = (request['contents'] as List).cast<Map>();
      expect(contents.map((c) => c['role']), ['user', 'model', 'user']);
      expect(contents.map((c) => (c['parts'] as List).first['text']), ['q1', 'a1', 'second question']);

      // several failures in a row, and a failure before any answer
      final many = MarketAdvisorChat.normalizeHistory(const [
        MarketAdvisorTurn(fromUser: true, text: 'f1'),
        MarketAdvisorTurn(fromUser: true, text: 'f2'),
        MarketAdvisorTurn(fromUser: true, text: 'f3'),
      ]);
      expect(many, isEmpty);
      final roles = MarketAdvisorChat.normalizeHistory(const [
        MarketAdvisorTurn(fromUser: true, text: 'q1'),
        MarketAdvisorTurn(fromUser: true, text: 'q1 again'),
        MarketAdvisorTurn(fromUser: false, text: 'a'),
      ]);
      expect(roles.map((t) => t.text), ['q1 again', 'a']);
    });
  });

  group('response', () {
    test('reads the text, the served model and the Google Search sources', () {
      final reply = MarketAdvisorChat.parseResponse(_ok(_answer('جواب', chunks: [
        {'web': {'uri': 'https://example.com/a', 'title': 'example.com'}},
        {'web': {'uri': 'https://example.com/b', 'title': 'Example.com'}},
        {'web': {'uri': 'javascript:alert(1)', 'title': 'bad'}},
        {'web': {'uri': 'https://other.org/x'}},
      ])));
      expect(reply.text, 'جواب');
      expect(reply.model, 'gemini-3.8-flash');
      expect(reply.sources.map((s) => s.title), ['example.com', 'other.org']);
      expect(reply.searchSuggestions, isEmpty);
    });

    test('Google Search Suggestions: only https google.com chip links, label as plain text, never run', () {
      final reply = MarketAdvisorChat.parseResponse(_ok(_answer('جواب', rendered: _renderedContent)));
      expect(reply.searchSuggestions.map((s) => s.label), ['سعر المتر في الاسكندرية 2026', 'Alexandria & rent prices']);
      expect(reply.searchSuggestions[0].uri, startsWith('https://www.google.com/search?q='));
      expect(Uri.parse(reply.searchSuggestions[0].uri).queryParameters['q'], 'سعر المتر');
      // the entity in the href is decoded, so the link works
      expect(reply.searchSuggestions[1].uri, 'https://www.google.com/search?q=alexandria+rent&client=app-vertex-grounding');
      for (final s in reply.searchSuggestions) {
        expect(s.label, isNot(contains('<')));
        expect(Uri.parse(s.uri).scheme, 'https');
        expect(Uri.parse(s.uri).host, endsWith('google.com'));
      }
      // nothing to show without searchEntryPoint, or with an empty one
      expect(MarketAdvisorChat.parseSearchSuggestions(null), isEmpty);
      expect(MarketAdvisorChat.parseSearchSuggestions('<div>no chips</div>'), isEmpty);
      expect(MarketAdvisorChat.parseSearchSuggestions('<script>alert(1)</script>'), isEmpty);
    });

    test('drops thought parts', () {
      final data = jsonDecode(jsonEncode(_answer('x'))) as Map<String, dynamic>;
      ((data['candidates'] as List).first['content']['parts'] as List).insert(0, {'text': 'thinking...', 'thought': true});
      expect(MarketAdvisorChat.parseResponse(_ok(data)).text, 'x');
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

      String limit(String retry) => jsonEncode({
            'error': {
              'code': 429,
              'message': 'x',
              'details': {'retry': retry, 'quota': 'market_index', 'limit': 5}
            }
          });
      expect(failure(http.Response(limit('day'), 429)), MarketAdvisorFailure.dailyLimit);
      expect(failure(http.Response(limit('minute'), 429)), MarketAdvisorFailure.rateLimited);
      expect(failure(http.Response('{}', 429)), MarketAdvisorFailure.rateLimited);
      expect(failure(http.Response('{}', 504)), MarketAdvisorFailure.timeout);
      expect(failure(http.Response('{}', 503)), MarketAdvisorFailure.unavailable);
      expect(failure(http.Response('not json', 200)), MarketAdvisorFailure.unavailable);
      expect(failure(_ok({'candidates': []})), MarketAdvisorFailure.empty);
      expect(failure(_ok({'promptFeedback': {'blockReason': 'SAFETY'}})), MarketAdvisorFailure.blocked);
      expect(
        failure(_ok({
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

  test('the service sends the country and language as context and no model', () async {
    Map<String, dynamic>? sent;
    GeminiGateway.callOverride = (payload) async {
      sent = payload;
      return _answer('ok');
    };
    await AiMarketIndexService().askMarketAnalyst(userQuery: 'q', countryCode: 'AE', langCode: 'hi');
    expect(sent!['feature'], 'market_index');
    expect(sent!['context'], {'country': 'AE', 'lang': 'hi'});
    expect(sent!.containsKey('model'), isFalse);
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

  test('the Hindi greeting names the app in Latin letters', () {
    final hi = AppLocalizations(const Locale('hi')).tr('aiAdvisorGreeting');
    expect(hi, contains('Tashil Aqar'));
    expect(hi, isNot(contains('तशील')));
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
      // no grounding suggestions came back, so none are shown
      expect(find.byKey(const ValueKey('advisor-search-suggestions')), findsNothing);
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

  for (final code in ['ar', 'en', 'hi']) {
    testWidgets('$code: a grounded answer shows Google Search Suggestions; a tap opens the Google link outside the app', (tester) async {
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      LocaleController.currentLocale.value = Locale(code);
      final launched = <Map<Object?, Object?>>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/url_launcher'),
        (call) async {
          if (call.arguments is Map) launched.add(Map<Object?, Object?>.from(call.arguments as Map));
          return true;
        },
      );
      GeminiGateway.callOverride = (payload) async => _answer('grounded answer', rendered: _renderedContent);

      await tester.pumpWidget(_app(Locale(code)));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'سؤال');
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();

      final loc = AppLocalizations(Locale(code));
      expect(find.byKey(const ValueKey('advisor-search-suggestions')), findsOneWidget);
      expect(find.text(loc.tr('aiAdvisorSearchSuggestions')), findsOneWidget);
      expect(find.text('سعر المتر في الاسكندرية 2026'), findsOneWidget);
      expect(find.text('Alexandria & rent prices'), findsOneWidget);
      // only the two Google chips; the script, javascript: and look-alike links are not shown
      expect(find.text('bad script link'), findsNothing);
      expect(find.text('not google'), findsNothing);
      expect(find.text('look-alike host'), findsNothing);
      expect(find.textContaining('alert', findRichText: true), findsNothing);

      await tester.tap(find.text('Alexandria & rent prices'));
      await tester.pumpAndSettle();
      expect(launched, isNotEmpty);
      expect(launched.last['url'], 'https://www.google.com/search?q=alexandria+rent&client=app-vertex-grounding');
      expect(launched.last['useWebView'], isNot(true));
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

  testWidgets('after a failed question, a new question is sent without the failed one as a user turn', (tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final sent = <List<String>>[];
    GeminiGateway.callOverride = (payload) async {
      final contents = ((payload['request'] as Map)['contents'] as List).cast<Map>();
      sent.add([for (final c in contents) '${c['role']}:${(c['parts'] as List).first['text']}']);
      if (sent.length == 2) throw Exception('network down');
      return _answer('answer ${sent.length}');
    };

    await tester.pumpWidget(_app(const Locale('en')));
    await tester.pumpAndSettle();
    for (final q in ['q1', 'q2 fails', 'q3']) {
      await tester.enterText(find.byType(TextField), q);
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pumpAndSettle();
    }
    expect(sent, [
      ['user:q1'],
      ['user:q1', 'model:answer 1', 'user:q2 fails'],
      ['user:q1', 'model:answer 1', 'user:q3'],
    ]);
  });

  for (final code in ['ar', 'en', 'hi']) {
    for (final retry in ['day', 'minute']) {
      testWidgets('$code: the $retry rate limit is shown as a localized message with no answer', (tester) async {
        tester.view.physicalSize = const Size(1280, 1000);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);
        LocaleController.currentLocale.value = Locale(code);
        GeminiGateway.callOverride = (payload) async => throw _limitError(retry);

        await tester.pumpWidget(_app(Locale(code)));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), 'q');
        await tester.tap(find.byIcon(Icons.send_rounded));
        await tester.pumpAndSettle();

        final loc = AppLocalizations(Locale(code));
        final key = retry == 'day' ? 'aiAdvisorErrorDailyLimit' : 'aiAdvisorErrorRateLimit';
        expect(loc.tr(key), isNot(key));
        expect(find.text(loc.tr(key)), findsOneWidget);
        expect(find.byKey(const ValueKey('advisor-error')), findsOneWidget);
      });
    }
  }
}

/// A callable's resource-exhausted error with the server's `retry` detail, as the gateway turns it into a 429.
FirebaseFunctionsException _limitError(String retry) => FirebaseFunctionsException(
      code: 'resource-exhausted',
      message: 'limit',
      details: {'retry': retry, 'quota': 'market_index', 'limit': 5},
    );
