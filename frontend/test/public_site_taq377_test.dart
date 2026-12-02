import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/config/public_site.dart';
import 'package:tashil_real_estate/core/routing/app_router.dart';
import 'package:tashil_real_estate/core/routing/route_access.dart';

/// TAQ-377: every link the app hands out comes from one environment-selected public site.
void main() {
  const devHost = 'https://tashil-aqar-dev.web.app';
  const prodHost = 'https://tashil-proptech-os.web.app';

  test('dev yields the dev host and prod yields the prod host', () {
    expect(publicSiteBaseUrl('dev'), devHost);
    expect(publicSiteBaseUrl('prod'), prodHost);
  });

  test('a build without FIREBASE_ENV is a prod build and links to prod', () {
    expect(publicSiteBaseUrl(), prodHost);
  });

  test('dev links never contain a prod host and prod links never contain the dev host', () {
    final dev = [propertyShareUrl('p1', 'dev'), invoicePaymentUrl('inv-1', 'dev'), publicSiteBaseUrl('dev')];
    final prod = [propertyShareUrl('p1', 'prod'), invoicePaymentUrl('inv-1', 'prod'), publicSiteBaseUrl('prod')];
    for (final url in dev) {
      expect(url, startsWith(devHost));
      expect(url, isNot(contains('proptech-os')));
    }
    for (final url in prod) {
      expect(url, startsWith(prodHost));
      expect(url, isNot(contains('aqar-dev')));
    }
  });

  test('an unknown environment throws instead of picking a host', () {
    expect(() => publicSiteBaseUrl('staging'), throwsArgumentError);
    expect(() => publicSiteBaseUrl(''), throwsArgumentError);
  });

  test('the share link opens the listing route', () {
    expect(initialLocationFor(Uri.parse(propertyShareUrl('prop-1', 'prod'))), '/property/prop-1');
    expect(initialLocationFor(Uri.parse(propertyShareUrl('prop-1', 'dev'))), '/property/prop-1');
    expect(RouteAccess.allowedRoles('/property/:id'), isNull, reason: 'shared listings are public');
  });

  test('the invoice link targets the tenant checkout route, with the invoice id as a query value', () {
    final uri = Uri.parse(invoicePaymentUrl('inv 1&x', 'prod'));
    expect(uri.host, 'tashil-proptech-os.web.app');
    expect(uri.fragment, '/checkout?invoice=inv+1%26x');
    final inner = Uri.parse(uri.fragment);
    expect(inner.path, '/checkout');
    expect(inner.queryParameters['invoice'], 'inv 1&x');
    expect(RouteAccess.table.containsKey('/checkout'), isTrue);
  });

  test('no source file names a dead host, and hosts are only written in public_site.dart', () {
    final dead = RegExp('tashil-realestate|tashil\\.estate');
    final webApp = RegExp(r'\.web\.app');
    final offenders = <String>[];
    for (final entity in Directory('lib').listSyncOrEmpty()) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final text = entity.readAsStringSync();
      final path = entity.path.replaceAll('\\', '/');
      if (dead.hasMatch(text)) offenders.add('$path: dead host');
      if (webApp.hasMatch(text) && !path.endsWith('core/config/public_site.dart')) offenders.add('$path: hard-coded web.app host');
    }
    expect(offenders, isEmpty);
  });
}

extension on Directory {
  List<FileSystemEntity> listSyncOrEmpty() => existsSync() ? listSync(recursive: true) : const [];
}
