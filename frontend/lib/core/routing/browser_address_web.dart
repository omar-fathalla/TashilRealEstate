import 'package:web/web.dart' as web;

/// TAQ-239: turns a plain `/privacy` address into `/#/privacy` without reloading, so the app's
/// hash URLs stay canonical: going back to the marketplace then shows `/`, and a reload follows
/// the hash instead of reopening the legal page from the path.
void showHashRouteInAddressBar(String route) {
  try {
    web.window.history.replaceState(null, '', '/#$route');
  } catch (_) {
    // Leave the address as it is; the router already started on the right page.
  }
}
