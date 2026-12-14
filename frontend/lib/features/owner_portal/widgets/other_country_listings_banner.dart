import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/localization/country_controller.dart';

/// Counts the signed-in owner's own listings saved under [countryCode].
typedef OtherCountryCountLoader = Future<int> Function(String uid, String countryCode);

final RegExp _mockListingId = RegExp(r'^prop-(eg|ae)-10\d$');

/// TAQ-460 (Retest 23 F1): the Owner portal lists one country at a time, so listings saved under the
/// other country were silently out of view. This banner tells the owner how many of their OWN listings
/// the other country holds and switches to it. The count comes from a server query
/// (`Source.server`), never the local cache, and the banner is hidden when the count is 0.
class OtherCountryListingsBanner extends StatefulWidget {
  const OtherCountryListingsBanner({super.key, this.uid, this.loader, this.refresh});

  /// The owner (defaults to the signed-in user).
  final String? uid;

  /// Counts the owner's listings in a country (defaults to a server query of Users/{uid}/properties).
  final OtherCountryCountLoader? loader;

  /// Re-counts when this fires (the owner's listing list changed).
  final Listenable? refresh;

  /// Server count of the owner's live listings in [countryCode] (deleted and demo ids excluded).
  static Future<int> serverCount(String uid, String countryCode) async {
    final snap = await FirebaseFirestore.instance
        .collection('Users')
        .doc(uid)
        .collection('properties')
        .where('countryCode', isEqualTo: countryCode)
        .get(const GetOptions(source: Source.server));
    return snap.docs.where((d) {
      final m = d.data();
      return !_mockListingId.hasMatch(d.id) && m['isDeleted'] != true && m['is_deleted'] != true;
    }).length;
  }

  @override
  State<OtherCountryListingsBanner> createState() => _OtherCountryListingsBannerState();
}

class _OtherCountryListingsBannerState extends State<OtherCountryListingsBanner> {
  int _count = 0;
  String _other = 'EG';
  int _request = 0;

  static String _otherOf(String code) => code == 'AE' ? 'EG' : 'AE';

  @override
  void initState() {
    super.initState();
    _other = _otherOf(CountryController.countryCode);
    CountryController.currentCountry.addListener(_load);
    widget.refresh?.addListener(_load);
    _load();
  }

  @override
  void didUpdateWidget(covariant OtherCountryListingsBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refresh != widget.refresh) {
      oldWidget.refresh?.removeListener(_load);
      widget.refresh?.addListener(_load);
    }
  }

  @override
  void dispose() {
    CountryController.currentCountry.removeListener(_load);
    widget.refresh?.removeListener(_load);
    super.dispose();
  }

  String? _uid() {
    if (widget.uid != null) return widget.uid;
    try {
      return FirebaseAuth.instance.currentUser?.uid;
    } catch (_) {
      return null;
    }
  }

  Future<void> _load() async {
    final other = _otherOf(CountryController.countryCode);
    final uid = _uid();
    final request = ++_request;
    if (uid == null || uid.isEmpty) {
      if (mounted) setState(() => _count = 0);
      return;
    }
    // Hide the banner for the previous country at once; show it again only with a fresh count.
    if (mounted && _other != other) setState(() { _count = 0; _other = other; });
    int count;
    try {
      count = await (widget.loader ?? OtherCountryListingsBanner.serverCount)(uid, other);
    } catch (_) {
      count = 0; // Offline or denied: no banner rather than a guessed number.
    }
    if (!mounted || request != _request) return;
    setState(() {
      _other = other;
      _count = count;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_count <= 0) return const SizedBox.shrink();
    final loc = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final country = loc.tr(_other == 'AE' ? 'ownerCountryNameAE' : 'ownerCountryNameEG');
    // TAQ-489: one listing has its own (singular) wording.
    final key = _count == 1 ? 'ownerOtherCountryListingsBannerOne' : 'ownerOtherCountryListingsBanner';
    final text = loc.tr(key).replaceAll('{count}', '$_count').replaceAll('{country}', country);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        key: const ValueKey('ownerOtherCountryBanner'),
        color: scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.public_rounded, color: scheme.onSecondaryContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Text(text, key: const ValueKey('ownerOtherCountryBannerText'), style: TextStyle(color: scheme.onSecondaryContainer)),
              ),
              TextButton(
                key: const ValueKey('ownerOtherCountryBannerSwitch'),
                onPressed: () => CountryController.setCountry(_other),
                child: Text(loc.tr('ownerOtherCountrySwitch').replaceAll('{country}', country)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
