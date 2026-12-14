import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/design_system/snackbars/tashil_snackbars.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/locale_controller.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';
import 'package:tashil_real_estate/features/portfolio/models/portfolio_models.dart';
import 'package:tashil_real_estate/features/portfolio/services/portfolio_data_service.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';

/// Why a property cannot be deleted, as a localization key, or null when it
/// can (TAQ-245). A rented property, or one with an active lease or a lease
/// offer waiting for the tenant, is never deleted.
String? propertyDeleteBlockReason(ManagedPropertyModel property, List<PortfolioLease> leases) {
  // TAQ-493: a listing under moderation review is not deleted (firestore.rules refuse it too).
  if (property.moderationHidden) return 'propDeleteBlockedReview';
  if (property.isOccupied) return 'propDeleteBlockedRented';
  final live = leases.any((l) => l.propertyId == property.id && (l.isActive || l.isOffer));
  return live ? 'propDeleteBlockedLease' : null;
}

/// Owner "delete property" flow (TAQ-245): checks the property is not rented
/// and has no live lease, asks for confirmation, then deletes it through
/// [PropertyLifecycleService.deleteProperty] (FirestoreService.deleteOwnerProperty).
class DeletePropertyFlow {
  DeletePropertyFlow._();

  static const Duration leaseCheckTimeout = Duration(seconds: 10);

  /// Returns true when the property was deleted.
  static Future<bool> run(
    BuildContext context,
    ManagedPropertyModel property, {
    PortfolioDataService? portfolio,
    PropertyLifecycleService? lifecycle,
  }) async {
    final loc = AppLocalizations.of(context);
    final navigator = Navigator.of(context, rootNavigator: true);

    String? blockKey;
    if (property.moderationHidden) {
      blockKey = 'propDeleteBlockedReview'; // TAQ-493
    } else if (property.isOccupied) {
      blockKey = 'propDeleteBlockedRented';
    } else if (!PropertyLifecycleService.isMockPropertyId(property.id)) {
      try {
        final leases = await _leasesFor(portfolio ?? PortfolioDataService.instance);
        blockKey = propertyDeleteBlockReason(property, leases);
      } catch (e) {
        debugPrint('TAQ-245 lease check failed: $e');
        blockKey = 'propDeleteCheckFailed';
      }
    }
    if (!context.mounted) return false;

    if (blockKey != null) {
      await _showBlocked(context, loc, navigator, blockKey);
      return false;
    }

    final colorScheme = Theme.of(context).colorScheme;
    final title = property.getTitle(LocaleController.languageCode);
    final confirmed = await TashilAlertDialog.show<bool>(
      context: context,
      iconData: Icons.delete_forever_rounded,
      title: loc.tr('propDeleteConfirmTitle'),
      contentText: loc.tr('propDeleteConfirmBody').replaceAll('{title}', title),
      actions: [
        TashilButton.text(
          key: const ValueKey('propDeleteCancel'),
          onPressed: () => navigator.pop(false),
          label: loc.tr('cancel'),
        ),
        TashilButton(
          key: const ValueKey('propDeleteConfirm'),
          onPressed: () => navigator.pop(true),
          icon: Icons.delete_forever_rounded,
          label: loc.tr('propDeleteConfirmBtn'),
          customColor: colorScheme.error,
        ),
      ],
    );
    if (confirmed != true) return false;

    // The card that opened this flow disappears with the property, so report
    // through the root navigator's context, which stays mounted.
    final host = navigator.context;
    try {
      await (lifecycle ?? PropertyLifecycleService()).deleteProperty(property.id);
      PropertyRepository().removeProperty(property.id);
    } catch (e) {
      debugPrint('TAQ-245 delete failed: $e');
      // TAQ-493: the server rule is the real guard. A refused delete (the listing was put on hold after
      // this screen loaded) says so, instead of a generic error.
      if (isDeletePermissionDenied(e)) {
        if (host.mounted) await _showBlocked(host, loc, navigator, 'propDeleteBlockedReview');
        return false;
      }
      if (host.mounted) TashilSnackBar.showError(context: host, message: loc.tr('propDeleteFailed'));
      return false;
    }
    if (host.mounted) TashilSnackBar.showSuccess(context: host, message: loc.tr('propDeletedSuccess'));
    return true;
  }

  /// TAQ-493: Firestore refused the delete (permission-denied).
  static bool isDeletePermissionDenied(Object e) => e is FirebaseException && e.code == 'permission-denied';

  static Future<void> _showBlocked(BuildContext context, AppLocalizations loc, NavigatorState navigator, String key) {
    return TashilAlertDialog.show<void>(
      context: context,
      iconData: Icons.block_rounded,
      title: loc.tr('propDeleteBlockedTitle'),
      contentText: loc.tr(key),
      actions: [
        TashilButton.tonal(
          key: const ValueKey('propDeleteBlockedClose'),
          onPressed: () => navigator.pop(),
          label: loc.tr('close'),
        ),
      ],
    );
  }

  static Future<List<PortfolioLease>> _leasesFor(PortfolioDataService service) async {
    final scope = await service.scopeFor().timeout(leaseCheckTimeout);
    if (scope == null) throw StateError('not signed in');
    return service.watchLeases(scope).first.timeout(leaseCheckTimeout);
  }
}
