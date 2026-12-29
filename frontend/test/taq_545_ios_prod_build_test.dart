@TestOn('!windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// TAQ-545: a plain iOS release build ships patrol, the Android test tool. CI does not build iOS, so
/// these tests run the real scripts against a stand-in `flutter` and small fake apps.
void main() {
  late Directory tmp;

  setUp(() => tmp = Directory.systemTemp.createTempSync('taq_545_'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String path, String content) => File(path)
    ..createSync(recursive: true)
    ..writeAsStringSync(content);

  String plist(Map<String, String> values) => '<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>'
      '${values.entries.map((e) => '<key>${e.key}</key><string>${e.value}</string>').join()}</dict></plist>';

  String output(ProcessResult result) => '${result.stdout}${result.stderr}';

  group('verify_ios_prod_app.sh', () {
    String fakeApp({String bundleId = 'com.tashil.realestate', String project = 'tashil-proptech-os'}) {
      final app = '${tmp.path}/Runner.app';
      write('$app/Info.plist', plist({'CFBundleIdentifier': bundleId}));
      write('$app/GoogleService-Info.plist', plist({'PROJECT_ID': project, 'BUNDLE_ID': 'com.tashil.realestate'}));
      write('$app/Runner', 'binary');
      write('$app/Frameworks/Flutter.framework/Flutter', 'binary');
      return app;
    }

    ProcessResult verify(String app, [List<String> plugins = const []]) =>
        Process.runSync('tool/verify_ios_prod_app.sh', [app, ...plugins]);

    test('accepts the prod app without test tools', () {
      final result = verify(fakeApp());
      expect(result.exitCode, 0, reason: output(result));
    });

    for (final name in ['patrol.framework', 'CocoaAsyncSocket.framework']) {
      test('rejects an app with $name', () {
        final app = fakeApp();
        Directory('$app/Frameworks/$name').createSync();
        final result = verify(app);
        expect(result.exitCode, 1);
        expect(result.stderr, contains('Frameworks/$name'));
      });
    }

    test('rejects a test plugin linked into the binary', () {
      final app = fakeApp();
      write('$app/Runner', 'xx PatrolPlugin xx');
      expect(verify(app).exitCode, 1);
    });

    test('rejects a plugin named by the caller', () {
      final app = fakeApp();
      Directory('$app/Frameworks/other_tool.framework').createSync();
      expect(verify(app).exitCode, 0);
      expect(verify(app, ['other_tool']).exitCode, 1);
    });

    test('rejects another Firebase project or bundle id', () {
      expect(verify(fakeApp(project: 'tashil-aqar-dev')).exitCode, 1);
      expect(verify(fakeApp(bundleId: 'com.example.app')).exitCode, 1);
    });
  });

  group('build_ios_prod.sh', () {
    late String frontend;

    /// Does what the script needs from `flutter`: resolves plugins, removes one, and builds an app
    /// that contains the plugins that are left, the way CocoaPods would.
    const fakeFlutter = r'''
#!/usr/bin/env bash
set -euo pipefail
echo "$*" >> "$FAKE_LOG"
case "$1 $2" in
  "pub get") cp plugins.json .flutter-plugins-dependencies ;;
  "pub remove")
    [ "${FAKE_KEEP:-0}" = "1" ] || echo '{"plugins":{"ios":[{"name":"firebase_core","dev_dependency":false}]}}' > .flutter-plugins-dependencies
    [ "${FAKE_BUMP:-0}" = "0" ] || sed -i.bak 's/4.14.0/4.15.0/' pubspec.lock ;;
  "build ipa")
    app=build/ios/archive/Runner.xcarchive/Products/Applications/Runner.app
    mkdir -p "$(dirname "$app")" && cp -R fake_app "$app"
    if grep -q patrol .flutter-plugins-dependencies || [ "${FAKE_LEAK:-0}" = "1" ]; then
      mkdir -p "$app/Frameworks/patrol.framework"
    fi ;;
esac
''';

    ProcessResult git(List<String> args) {
      final result = Process.runSync(
        'git',
        ['-c', 'user.name=test', '-c', 'user.email=test@example.com', '-c', 'commit.gpgsign=false', ...args],
        workingDirectory: tmp.path,
      );
      expect(result.exitCode, 0, reason: output(result));
      return result;
    }

    setUp(() {
      frontend = '${tmp.path}/frontend';
      Directory('$frontend/tool').createSync(recursive: true);
      for (final script in ['build_ios_prod.sh', 'verify_ios_prod_app.sh']) {
        File('tool/$script').copySync('$frontend/tool/$script');
      }
      write('$frontend/.gitignore', 'build/\n');
      write('$frontend/lib/main.dart', "import 'package:firebase_core/firebase_core.dart';\n");
      write('$frontend/pubspec.lock', 'packages:\n  firebase_core:\n    version: "4.14.0"\n');
      write('$frontend/ios/Podfile.lock', 'PODS:\n  - Firebase (12.0.0)\n');
      write(
        '$frontend/plugins.json',
        jsonEncode({
          'plugins': {
            'ios': [
              {'name': 'firebase_core', 'dev_dependency': false},
              {'name': 'patrol', 'dev_dependency': true},
            ],
          },
        }),
      );
      write('$frontend/fake_app/Info.plist', plist({'CFBundleIdentifier': 'com.tashil.realestate'}));
      write(
        '$frontend/fake_app/GoogleService-Info.plist',
        plist({'PROJECT_ID': 'tashil-proptech-os', 'BUNDLE_ID': 'com.tashil.realestate'}),
      );
      write('$frontend/fake_app/Runner', 'binary');
      write('${tmp.path}/flutter', fakeFlutter.trimLeft());
      Process.runSync('chmod', ['+x', '${tmp.path}/flutter']);
      git(['init', '-q']);
      git(['add', 'frontend']);
      git(['commit', '-q', '-m', 'fixture']);
    });

    ProcessResult build({List<String> args = const [], Map<String, String> env = const {}}) => Process.runSync(
      '$frontend/tool/build_ios_prod.sh',
      args,
      environment: {'FLUTTER': '${tmp.path}/flutter', 'FAKE_LOG': '${tmp.path}/log', ...env},
    );

    bool built() => Directory('$frontend/build/ios_prod/Runner.xcarchive').existsSync();

    test('builds prod without patrol and leaves the checkout alone', () {
      final result = build(args: ['--no-codesign']);
      expect(result.exitCode, 0, reason: output(result));
      expect(built(), isTrue);
      expect(git(['status', '--porcelain', '--', 'frontend']).stdout, isEmpty);

      final calls = File('${tmp.path}/log').readAsLinesSync();
      expect(calls, contains('pub remove patrol'));
      expect(calls.last, 'build ipa --flavor prod --release --no-codesign --dart-define=FIREBASE_ENV=prod');
    });

    test('keeps no build when a test plugin is still there', () {
      expect(build(env: {'FAKE_KEEP': '1'}).stderr, contains('still in the build: patrol'));
      expect(build(env: {'FAKE_LEAK': '1'}).stderr, contains('patrol.framework'));
      expect(built(), isFalse);
    });

    test('stops when the removal changes another package', () {
      final result = build(env: {'FAKE_BUMP': '1'});
      expect(result.exitCode, 1);
      expect(result.stderr, contains('firebase_core: "4.15.0"'));
    });

    test('stops when the app itself uses the test plugin', () {
      write('$frontend/lib/main.dart', "import 'package:patrol/patrol.dart';\n");
      git(['commit', '-q', '-am', 'use patrol']);
      expect(build().stderr, contains('lib/ imports patrol'));
      expect(built(), isFalse);
    });

    test('refuses uncommitted changes, other flavors and export options', () {
      for (final arg in ['--flavor=dev', '--debug', '--dart-define=FIREBASE_ENV=dev', '--export-options-plist=x']) {
        expect(build(args: [arg]).exitCode, 2, reason: arg);
      }
      write('$frontend/lib/main.dart', '// changed\n');
      expect(build().exitCode, 2);
      expect(File('${tmp.path}/log').existsSync(), isFalse);
    });
  });
}
