import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:tashil_real_estate/features/public_marketplace/models/property_item.dart';
import 'package:tashil_real_estate/features/public_marketplace/repositories/property_repository.dart';

PropertyItem _item(String id, {List<String> images = const [], bool featured = false}) => PropertyItem(
      id: id,
      titles: const {'ar': 'شقة', 'en': 'Flat', 'hi': 'Flat'},
      descriptions: const {'ar': '', 'en': '', 'hi': ''},
      propertyTypeCode: 'apartment',
      locations: const {'ar': 'x', 'en': 'x', 'hi': 'x'},
      cityCode: 'cairo',
      pricePerMonth: 1000,
      bedrooms: 1,
      bathrooms: 1,
      areaSqM: 50,
      imageUrls: images,
      amenitiesMap: const {},
      isFeatured: featured,
      agencyNames: const {'ar': '', 'en': '', 'hi': ''},
    );

/// TAQ-278 / TAQ-282: the marketplace follows the published listings live.
void main() {
  test('a listing hidden by its owner leaves the marketplace, and comes back when shown again', () async {
    final cloud = StreamController<List<PropertyItem>>();
    final repo = PropertyRepository.forTesting(cloud.stream);
    cloud.add([_item('a'), _item('b')]);
    await pumpEventQueue();
    expect(repo.getPropertiesByCountry('EG').map((p) => p.id), containsAll(['a', 'b']));
    expect(repo.isLoaded.value, isTrue);

    cloud.add([_item('b')]);
    await pumpEventQueue();
    expect(repo.getPropertyById('a'), isNull);

    cloud.add([_item('a'), _item('b')]);
    await pumpEventQueue();
    expect(repo.getPropertyById('a'), isNotNull);
    await cloud.close();
  });

  test('a just-published listing is pending until the server copy arrives, and is never filled from the form', () async {
    final cloud = StreamController<List<PropertyItem>>();
    final repo = PropertyRepository.forTesting(cloud.stream);
    cloud.add(const []);
    await pumpEventQueue();
    repo.awaitServerCopy('new');
    cloud.add(const []);
    await pumpEventQueue();
    expect(repo.getPropertyById('new'), isNull, reason: 'TAQ-475: nothing from the owner form');
    expect(repo.isPending('new'), isTrue);

    cloud.add([_item('new', images: const ['https://example.test/1.jpg', 'https://example.test/2.jpg', 'https://example.test/3.jpg'])]);
    await pumpEventQueue();
    expect(repo.getPropertyById('new')!.imageUrls, hasLength(3));
    expect(repo.getPropertiesByCountry('EG').where((p) => p.id == 'new'), hasLength(1));
    expect(repo.isPending('new'), isFalse);

    // Once the server has it, hiding it removes it.
    cloud.add(const []);
    await pumpEventQueue();
    expect(repo.getPropertyById('new'), isNull);
    await cloud.close();
  });

  test('a failed listener still ends the loading state', () async {
    final repo = PropertyRepository.forTesting(Stream<List<PropertyItem>>.error(Exception('offline')));
    await pumpEventQueue();
    expect(repo.isLoaded.value, isTrue);
  });

  test('demo samples survive snapshots in a demo build', () async {
    final cloud = StreamController<List<PropertyItem>>();
    final repo = PropertyRepository.forTesting(cloud.stream, demo: true);
    final sample = PropertyItem.sampleProperties.first;
    cloud.add(const []);
    await pumpEventQueue();
    expect(repo.getPropertyById(sample.id), isNotNull);
    await cloud.close();
  });
}
