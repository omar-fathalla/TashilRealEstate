import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';
import 'package:tashil_real_estate/features/public_marketplace/widgets/property_details_dialog.dart';

/// TAQ-321: listing ids a share link may carry (Firestore auto ids, `prop-…` ids). Anything else
/// opens the marketplace home rather than reaching the router.
final RegExp _listingId = RegExp(r'^[A-Za-z0-9_-]{1,128}$');

bool isShareableListingId(String id) => _listingId.hasMatch(id);

/// TAQ-339: where an empty or malformed share link lands: the marketplace with the
/// "listing not available" message, never a silent marketplace.
const String unavailableListingRoute = '/property';

/// The route a shared listing address opens: `/property/<id>` for a valid id,
/// [unavailableListingRoute] for an empty or malformed one, and null for any other path.
String? listingRouteForPath(String path) {
  final segments = path.split('/').where((s) => s.isNotEmpty).toList();
  if (segments.isEmpty || segments.first != 'property') return null;
  if (segments.length != 2) return unavailableListingRoute;
  final String id;
  try {
    id = Uri.decodeComponent(segments[1]);
  } catch (_) {
    return unavailableListingRoute;
  }
  return isShareableListingId(id) ? '/property/$id' : unavailableListingRoute;
}

/// TAQ-321: a shared link (`/property/<id>`) shows the marketplace and opens that listing's
/// details on top, once the published listings have loaded. A listing that is hidden, rented or
/// deleted is not among the published ones, so the visitor gets a "no longer available" message
/// instead, and stays on the marketplace.
class PropertyLinkOpener extends StatefulWidget {
  const PropertyLinkOpener({
    super.key,
    required this.propertyId,
    required this.child,
    this.repository,
    this.openDetails,
  });

  final String propertyId;
  final Widget child;

  /// Defaults to the shared [PropertyRepository]; tests pass their own.
  final PropertyRepository? repository;

  /// Defaults to [PropertyDetailsDialog.show]; tests pass a recorder.
  final Future<void> Function(BuildContext context, PropertyItem property)? openDetails;

  @override
  State<PropertyLinkOpener> createState() => _PropertyLinkOpenerState();
}

class _PropertyLinkOpenerState extends State<PropertyLinkOpener> {
  late final PropertyRepository _repo = widget.repository ?? PropertyRepository();
  bool _handled = false;

  @override
  void initState() {
    super.initState();
    _repo.isLoaded.addListener(_tryOpen);
    WidgetsBinding.instance.addPostFrameCallback((_) => _tryOpen());
  }

  @override
  void dispose() {
    _repo.isLoaded.removeListener(_tryOpen);
    super.dispose();
  }

  void _tryOpen() {
    if (_handled || !mounted || !_repo.isLoaded.value) return;
    _handled = true;
    _repo.isLoaded.removeListener(_tryOpen);
    final property = isShareableListingId(widget.propertyId) ? _repo.getPropertyById(widget.propertyId) : null;
    if (property == null) {
      final loc = AppLocalizations.of(context);
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(key: const Key('listing-link-unavailable'), content: Text(loc.tr('listingLinkUnavailable'))),
      );
      return;
    }
    if (property.countryCode.isNotEmpty && property.countryCode != CountryController.countryCode) {
      CountryController.setCountry(property.countryCode);
    }
    (widget.openDetails ?? PropertyDetailsDialog.show)(context, property);
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
