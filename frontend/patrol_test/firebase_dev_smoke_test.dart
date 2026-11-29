// TAQ-252: smoke test for the dev Android app. Run with tool/patrol_android_dev.sh, which builds
// the `dev` flavor with FIREBASE_ENV=dev. It only initializes Firebase and reads the options:
// no sign-in, no reads or writes.
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';
import 'package:tashil_real_estate/app_firebase_options.dart';

void main() {
  patrolTest('dev Android app is wired to tashil-aqar-dev', ($) async {
    expect(AppFirebaseOptions.environment, 'dev');
    final app = await Firebase.initializeApp(options: AppFirebaseOptions.currentPlatform);

    expect(app.options.projectId, 'tashil-aqar-dev');
    expect(app.options.appId, '1:169661829655:android:03dad92a24d52b2a4c4252');
    expect(app.options.projectId, isNot('tashil-proptech-os'));

    await $.pumpWidgetAndSettle(
      MaterialApp(home: Scaffold(body: Text('firebase:${app.options.projectId}'))),
    );
    expect($('firebase:tashil-aqar-dev'), findsOneWidget);
  });
}
