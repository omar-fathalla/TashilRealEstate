import 'dart:async';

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
    this.isHeld = false,
    this.storedKnown = true,
  });

  final bool isPublished;
  final PropertyRentalStatus rentalStatus;
  final List<MonthlyInstallment> installments;

  /// The stored listing is a Private Draft (not published), so the save asks before it goes live.
  final bool isDraft;

  /// TAQ-492: moderation holds the stored listing hidden (the server mirror on the owner doc), so a
  /// save keeps it hidden whatever the owner chose.
  final bool isHeld;

  /// TAQ-492: false when an edit could not find the stored listing, so nothing is known about its
  /// hold: the save is then announced neutrally, never as live.
  final bool storedKnown;

  /// TAQ-492: what the owner is told after the save.
  ListingSaveOutcome get saveOutcome => isHeld
      ? ListingSaveOutcome.held
      : !storedKnown
          ? ListingSaveOutcome.neutral
          : (!isPublished || rentalStatus != PropertyRentalStatus.available)
          ? ListingSaveOutcome.notListed
          : ListingSaveOutcome.live;

  static const EditListingState newListing = EditListingState(
    isPublished: true,
    rentalStatus: PropertyRentalStatus.available,
    installments: [],
    isDraft: false,
  );

  /// The state of an edit: like [from], but a listing that is not found is "unknown" (neutral message).
  factory EditListingState.forEdit(ManagedPropertyModel? stored) => stored == null
      ? const EditListingState(
          isPublished: true,
          rentalStatus: PropertyRentalStatus.available,
          installments: [],
          isDraft: false,
          storedKnown: false,
        )
      : EditListingState.from(stored);

  /// [stored] is the owner's saved listing; null (a new listing, or not loaded) keeps the old defaults.
  factory EditListingState.from(ManagedPropertyModel? stored) => stored == null
      ? newListing
      : EditListingState(
          isPublished: stored.isPublished,
          rentalStatus: stored.rentalStatus,
          installments: stored.installments,
          isDraft: !stored.isPublished,
          isHeld: stored.moderationHidden,
        );

  EditListingState withPublish(bool publish) => EditListingState(
        isPublished: publish,
        rentalStatus: rentalStatus,
        installments: installments,
        isDraft: isDraft,
        isHeld: isHeld,
        storedKnown: storedKnown,
      );
}

/// TAQ-492: after a save the listing is live, held by moderation, or not listed (a private draft or
/// a rented listing). Only a live listing is announced as live on the marketplace.
///
/// [neutral] is for a listing whose hold state is unknown (not found, or the server could not be
/// read): the text only says the changes are saved.
enum ListingSaveOutcome { live, held, notListed, neutral }

/// TAQ-492: the outcome to announce. A "live" edit is double-checked against the server's copy of the
/// owner doc ([freshHeld]: true = held, false = not held, null = unreadable); a held answer wins, and an
/// unreadable, failed or slow one falls back to [ListingSaveOutcome.neutral], never to "live".
Future<ListingSaveOutcome> resolveSaveOutcome(
  EditListingState keep, {
  required bool editing,
  required Future<bool?> Function() freshHeld,
  Duration timeout = const Duration(seconds: 4),
}) async {
  final base = keep.saveOutcome;
  if (!editing || base != ListingSaveOutcome.live) return base;
  bool? fresh;
  try {
    fresh = await freshHeld().timeout(timeout);
  } catch (_) {
    fresh = null;
  }
  if (fresh == null) return ListingSaveOutcome.neutral;
  return fresh ? ListingSaveOutcome.held : ListingSaveOutcome.live;
}

/// The title and body keys of the "saved" dialog of the full-screen form.
({String title, String body}) listingSavedMessageKeys(ListingSaveOutcome outcome, {required bool editing}) =>
    switch (outcome) {
      ListingSaveOutcome.held => (title: 'listingChangesSavedTitle', body: 'listingSavedHeldDesc'),
      ListingSaveOutcome.notListed => (title: 'listingChangesSavedTitle', body: 'listingSavedNotListedDesc'),
      ListingSaveOutcome.neutral => (title: 'listingChangesSavedTitle', body: 'listingSavedNeutralDesc'),
      ListingSaveOutcome.live => (
          title: editing ? 'listingUpdatedSuccessSnackbar' : 'propertyPublishedSuccessNotice',
          body: 'propertyPublishedSuccessDesc',
        ),
    };

/// The one-line snackbar key of the dialog form.
String listingSavedSnackbarKey(ListingSaveOutcome outcome, {required bool editing}) => switch (outcome) {
      ListingSaveOutcome.held => 'listingSavedHeldDesc',
      ListingSaveOutcome.notListed => 'listingSavedNotListedDesc',
      ListingSaveOutcome.neutral => 'listingSavedNeutralDesc',
      ListingSaveOutcome.live => editing ? 'listingUpdatedSuccessSnackbar' : 'propertyPublishedSuccessSnackbar',
    };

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
