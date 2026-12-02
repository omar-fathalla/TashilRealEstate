import 'package:tashil_real_estate/app_firebase_options.dart';

/// TAQ-377: the one place that knows the public web address of each Firebase environment.
/// Every link the app hands out (listing share, invoice payment, receipt and invoice QR codes)
/// is built from [publicSiteBaseUrl], so a dev build never links to prod and a prod build never
/// links to a host nobody owns.
const String devPublicSite = 'https://tashil-aqar-dev.web.app';
const String prodPublicSite = 'https://tashil-proptech-os.web.app';

/// The public site of the build's own Firebase environment (`--dart-define=FIREBASE_ENV`).
///
/// Branches on the const [AppFirebaseOptions.environment] directly, so the compiler drops the
/// host a build does not use: a prod web bundle carries no dev host (TAQ-81, checked in CI).
String publicSiteBaseUrl() {
  if (AppFirebaseOptions.environment == 'prod') return prodPublicSite;
  if (AppFirebaseOptions.environment == 'dev') return devPublicSite;
  throw ArgumentError.value(AppFirebaseOptions.environment, 'FIREBASE_ENV', 'must be "prod" or "dev"');
}

/// The same choice for any value, for tests. Not used by the app, so it is not in a prod bundle.
String publicSiteFor(String environment) {
  switch (environment) {
    case 'prod':
      return prodPublicSite;
    case 'dev':
      return devPublicSite;
    default:
      throw ArgumentError.value(environment, 'FIREBASE_ENV', 'must be "prod" or "dev"');
  }
}

String _propertyPath(String base, String id) => '$base/property/$id';

/// The payment link an owner sends a tenant. The app uses hash routes, and `/checkout?invoice=`
/// is the tenant screen that opens that invoice (`/rent-collection` is the owner's list and
/// ignores the invoice id).
String _invoicePath(String base, String invoiceId) =>
    '$base/#/checkout?invoice=${Uri.encodeQueryComponent(invoiceId)}';

/// A shared listing: opens `/property/<id>` (see `initialLocationFor` in app_router.dart).
String propertyShareUrl(String id) => _propertyPath(publicSiteBaseUrl(), id);
String invoicePaymentUrl(String invoiceId) => _invoicePath(publicSiteBaseUrl(), invoiceId);

/// Test-only variants for a named environment.
String propertyShareUrlFor(String id, String environment) => _propertyPath(publicSiteFor(environment), id);
String invoicePaymentUrlFor(String invoiceId, String environment) =>
    _invoicePath(publicSiteFor(environment), invoiceId);
