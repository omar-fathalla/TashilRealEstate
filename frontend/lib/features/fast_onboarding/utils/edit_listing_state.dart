import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/design_system/buttons/tashil_buttons.dart';
import 'package:tashil_real_estate/core/design_system/dialogs/tashil_dialogs.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/features/owner_portal/models/managed_property_model.dart';
import 'package:tashil_real_estate/features/owner_portal/services/property_lifecycle_service.dart';

/// TAQ-480 (Retest 24 O3, TAQ-473): what a listing save keeps from the stored listing.
///
/// A new listing is published and available. An edit keeps the stored publish state, rent status and
/// installments, so saving a Private Draft never publishes it silently and saving a rented listing never
/// makes it available again. A draft asks the owner first (see [askPublishDraftOnSave]).
class EditListingState {
  const EditListingState({
    required this.isPublished,
    required this.rentalStatus,
    required this.installments,
    required this.isDraft,
  });

  final bool isPublished;
  final PropertyRentalStatus rentalStatus;
  final List<MonthlyInstallment> installments;

  /// The stored listing is a Private Draft (not published), so the save asks before it goes live.
  final bool isDraft;

  static const EditListingState newListing = EditListingState(
    isPublished: true,
    rentalStatus: PropertyRentalStatus.available,
    installments: [],
    isDraft: false,
  );

  /// [stored] is the owner's saved listing; null (a new listing, or not loaded) keeps the old defaults.
  factory EditListingState.from(ManagedPropertyModel? stored) => stored == null
      ? newListing
      : EditListingState(
          isPublished: stored.isPublished,
          rentalStatus: stored.rentalStatus,
          installments: stored.installments,
          isDraft: !stored.isPublished,
        );

  EditListingState withPublish(bool publish) => EditListingState(
        isPublished: publish,
        rentalStatus: rentalStatus,
        installments: installments,
        isDraft: isDraft,
      );
}

/// The owner's stored listing [id] from the loaded owner list (null when it is not there).
ManagedPropertyModel? storedOwnerListing(String? id, {List<ManagedPropertyModel>? from}) {
  if (id == null) return null;
  for (final p in from ?? PropertyLifecycleService().propertiesNotifier.value) {
    if (p.id == id) return p;
  }
  return null;
}

/// TAQ-480: asks whether a saved Private Draft goes live. true = publish now, false = keep it as a
/// draft, null = the prompt was dismissed (nothing is saved).
Future<bool?> askPublishDraftOnSave(BuildContext context) {
  final loc = AppLocalizations.of(context);
  return TashilAlertDialog.show<bool>(
    context: context,
    iconData: Icons.public_rounded,
    title: loc.tr('publishDraftPromptTitle'),
    contentText: loc.tr('publishDraftPromptBody'),
    actions: [
      TashilButton.text(
        key: const ValueKey('draftPromptKeepDraft'),
        onPressed: () => Navigator.of(context).pop(false),
        label: loc.tr('keepDraftShortAction'),
      ),
      TashilButton(
        key: const ValueKey('draftPromptPublishNow'),
        onPressed: () => Navigator.of(context).pop(true),
        label: loc.tr('publishDraftNowAction'),
      ),
    ],
  );
}
