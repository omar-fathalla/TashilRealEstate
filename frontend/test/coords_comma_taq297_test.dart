import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/utils/location_text.dart';
import 'package:tashil_real_estate/features/fast_onboarding/models/property_onboarding_model.dart';

void main() {
  group('TAQ-297 coordinates and comma', () {
    test('a draft with no stored coordinates has none (no New Cairo pin)', () {
      final d = FastPropertyDraft();
      expect(d.latitude, 0.0);
      expect(d.longitude, 0.0);
      final j = FastPropertyDraft.fromJson(const {});
      expect(j.latitude, 0.0);
      expect(j.longitude, 0.0);
    });

    test('non-Arabic display uses a Latin comma; Arabic and stored text unchanged', () {
      expect(LocationText.forLanguage('Dubai Marina، Dubai', 'en'), 'Dubai Marina, Dubai');
      expect(LocationText.forLanguage('دبي مارينا، دبي', 'hi'), 'دبي مارينا, دبي');
      expect(LocationText.forLanguage('دبي مارينا، دبي', 'ar'), 'دبي مارينا، دبي');
      expect(LocationText.forLanguage('Dubai Marina, Dubai', 'en'), 'Dubai Marina, Dubai');
    });
  });
}
