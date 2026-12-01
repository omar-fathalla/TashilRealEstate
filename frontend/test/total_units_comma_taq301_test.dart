import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/core/utils/location_text.dart';

void main() {
  group('TAQ-301 owner overview joins areas with the language comma', () {
    test('EN and HI use a Latin comma, AR keeps the Arabic comma', () {
      const areas = ['Business Bay', 'Dubai Marina'];
      expect(LocationText.join(areas, 'en'), 'Business Bay, Dubai Marina');
      expect(LocationText.join(areas, 'hi'), 'Business Bay, Dubai Marina');
      expect(LocationText.join(['الخليج التجاري', 'دبي مارينا'], 'ar'), 'الخليج التجاري، دبي مارينا');
      // An area that itself holds an Arabic comma is shown with a Latin one outside Arabic.
      expect(LocationText.join(['Business Bay، Dubai', 'JLT'], 'en'), 'Business Bay, Dubai, JLT');
    });

    test('Total Units and vacant lines use LocationText.join, not a fixed Arabic comma', () {
      final src = File('lib/features/owner_portal/views/owner_overview_view.dart').readAsStringSync();
      expect(src.contains(".join('، ')"), isFalse);
      expect('LocationText.join('.allMatches(src).length, 2);
    });
  });
}
