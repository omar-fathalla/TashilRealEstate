import 'package:tashil_real_estate/app_firebase_options.dart';

/// TAQ-377: the one place that knows the public web address of each Firebase environment.
/// Every link the app hands out (listing share, invoice payment, receipt and invoice QR codes)
/// is built from [publicSiteBaseUrl], so a dev build never links to prod and a prod build never
/// links to a host nobody owns.
const String devPublicSite = 'https://tashil-aqar-dev.web.app';
const String prodPublicSite = 'https://tashil-proptech-os.web.app';

/// The public site of the build's own Firebase environment (`--dart-define=FIREBASE_ENV`).
/// An unknown environment throws instead of falling back to a host.
String publicSiteBaseUrl([String environment = AppFirebaseOptions.environment]) {
  switch (environment) {
    case 'prod':
      return prodPublicSite;
    case 'dev':
      return devPublicSite;
    default:
      throw ArgumentError.value(environment, 'FIREBASE_ENV', 'must be "prod" or "dev"');
  }
}

/// A shared listing: opens `/property/<id>` (see `initialLocationFor` in app_router.dart).
String propertyShareUrl(String id, [String environment = AppFirebaseOptions.environment]) =>
    '${publicSiteBaseUrl(environment)}/property/$id';

/// The payment link an owner sends a tenant. The app uses hash routes, and `/checkout?invoice=`
/// is the tenant screen that opens that invoice (`/rent-collection` is the owner's list and
/// ignores the invoice id).
String invoicePaymentUrl(String invoiceId, [String environment = AppFirebaseOptions.environment]) =>
    '${publicSiteBaseUrl(environment)}/#/checkout?invoice=${Uri.encodeQueryComponent(invoiceId)}';
