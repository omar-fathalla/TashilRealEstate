import 'package:flutter/material.dart';
import 'package:tashil_real_estate/core/localization/app_localizations.dart';
import 'package:tashil_real_estate/core/utils/listing_numbers.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';

/// TAQ-349: listing fields an AI fill can set, compared with what the user already typed.
enum AiFillField { rent, deposit, area, bedrooms, bathrooms, floor, city, district, titleAr, titleEn, descriptionAr, descriptionEn }

const Set<AiFillField> _numberFields = {
  AiFillField.rent,
  AiFillField.deposit,
  AiFillField.area,
  AiFillField.bedrooms,
  AiFillField.bathrooms,
  AiFillField.floor,
};

/// TAQ-349: a field where the AI's value differs from the one the user typed.
class AiFillConflict {
  const AiFillConflict(this.field, this.typed, this.ai);
  final AiFillField field;
  final String typed;
  final String ai;
}

/// TAQ-349: the form's current values (as typed), keyed by field.
class AiFillFormValues {
  const AiFillFormValues(this.values);
  final Map<AiFillField, String> values;

  String text(AiFillField field) => (values[field] ?? '').trim();
  double get rent => ListingNumbers.amount(text(AiFillField.rent)) ?? 0;
  int get area => ListingNumbers.count(text(AiFillField.area)) ?? 0;
  int? get bedrooms => ListingNumbers.count(text(AiFillField.bedrooms));
  int get bathrooms => ListingNumbers.count(text(AiFillField.bathrooms)) ?? 0;
  String get city => text(AiFillField.city);
  String get district => text(AiFillField.district);
}

String _normalized(AiFillField field, String value) {
  final text = value.trim();
  if (text.isEmpty) return '';
  if (_numberFields.contains(field)) {
    final number = field == AiFillField.rent || field == AiFillField.deposit
        ? ListingNumbers.amount(text)?.round()
        : ListingNumbers.count(text);
    return number == null ? text : number.toString();
  }
  return text.toLowerCase();
}

/// The AI draft's value for [field], as the form would show it ('' when the AI has none).
String aiFillValue(FastPropertyDraft draft, AiFillField field) {
  switch (field) {
    case AiFillField.rent:
      return draft.monthlyRent > 0 ? draft.monthlyRent.round().toString() : '';
    case AiFillField.deposit:
      final deposit = draft.securityDeposit;
      return deposit != null && deposit > 0 ? deposit.round().toString() : '';
    case AiFillField.area:
      return draft.areaSqm > 0 ? draft.areaSqm.toString() : '';
    case AiFillField.bedrooms:
      return draft.bedrooms > 0 ? draft.bedrooms.toString() : (draft.propertyType == 'studio' ? '0' : '');
    case AiFillField.bathrooms:
      return draft.bathrooms > 0 ? draft.bathrooms.toString() : '';
    case AiFillField.floor:
      final floor = draft.floor;
      return floor != null && floor > 0 ? floor.toString() : '';
    case AiFillField.city:
      return draft.city.trim();
    case AiFillField.district:
      return draft.district.trim();
    case AiFillField.titleAr:
      return draft.titleAr.trim();
    case AiFillField.titleEn:
      return draft.titleEn.trim();
    case AiFillField.descriptionAr:
      return draft.descriptionAr.trim();
    case AiFillField.descriptionEn:
      return draft.descriptionEn.trim();
  }
}

/// Puts the user's typed [value] back into the AI draft for [field].
void keepTypedValue(FastPropertyDraft draft, AiFillField field, String value) {
  final text = value.trim();
  switch (field) {
    case AiFillField.rent:
      draft.monthlyRent = ListingNumbers.amount(text) ?? 0;
    case AiFillField.deposit:
      draft.securityDeposit = ListingNumbers.amount(text);
    case AiFillField.area:
      draft.areaSqm = ListingNumbers.count(text) ?? 0;
    case AiFillField.bedrooms:
      draft.bedrooms = ListingNumbers.count(text) ?? 0;
    case AiFillField.bathrooms:
      draft.bathrooms = ListingNumbers.count(text) ?? 0;
    case AiFillField.floor:
      draft.floor = ListingNumbers.count(text);
    case AiFillField.city:
      draft.city = text;
    case AiFillField.district:
      draft.district = text;
    case AiFillField.titleAr:
      draft.titleAr = text;
    case AiFillField.titleEn:
      draft.titleEn = text;
    case AiFillField.descriptionAr:
      draft.descriptionAr = text;
    case AiFillField.descriptionEn:
      draft.descriptionEn = text;
  }
}

/// TAQ-349: merges the user's typed values into an AI draft. A typed value the AI left empty is
/// kept silently; a typed value the AI would change is kept and returned as a conflict, so the
/// app can ask before using the AI's value.
List<AiFillConflict> mergeTypedValues(FastPropertyDraft ai, AiFillFormValues typed) {
  final conflicts = <AiFillConflict>[];
  for (final field in AiFillField.values) {
    final mine = typed.text(field);
    if (mine.isEmpty) continue;
    final theirs = aiFillValue(ai, field);
    if (theirs.isNotEmpty && _normalized(field, theirs) != _normalized(field, mine)) {
      conflicts.add(AiFillConflict(field, mine, theirs));
    }
    keepTypedValue(ai, field, mine);
  }
  return conflicts;
}

/// Applies the AI's values for [conflicts] (after the user said so).
void useAiValues(FastPropertyDraft draft, List<AiFillConflict> conflicts) {
  for (final conflict in conflicts) {
    keepTypedValue(draft, conflict.field, conflict.ai);
  }
}

String aiFillFieldLabel(AppLocalizations loc, AiFillField field) => loc.tr('aiFillField_${field.name}');

/// TAQ-349: asks whether to replace the typed values with the AI's. Only an explicit tap on
/// "Use AI values" returns true; closing the dialog keeps the typed values.
Future<bool> confirmAiValues(BuildContext context, List<AiFillConflict> conflicts) async {
  final loc = AppLocalizations.of(context);
  final answer = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(loc.tr('aiFillConflictTitle')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.tr('aiFillConflictBody')),
            const SizedBox(height: 12),
            for (final conflict in conflicts)
              Padding(
                key: ValueKey('aiFillConflict_${conflict.field.name}'),
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '${aiFillFieldLabel(loc, conflict.field)}: ${loc.tr('aiFillYours')} ${conflict.typed} · ${loc.tr('aiFillAi')} ${conflict.ai}',
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          key: const ValueKey('aiFillKeepMine'),
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(loc.tr('aiFillKeepMine')),
        ),
        FilledButton(
          key: const ValueKey('aiFillUseAi'),
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(loc.tr('aiFillUseAi')),
        ),
      ],
    ),
  );
  return answer == true;
}
