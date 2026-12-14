import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ground_zero/data/demo/demo_data.dart';
import 'package:ground_zero/features/customer/models/explore_logic.dart';
import 'package:ground_zero/features/customer/models/explore_services.dart';
import 'package:ground_zero/features/customer/models/ground_model.dart';
import 'package:ground_zero/features/customer/models/venue_point.dart';
import 'package:ground_zero/features/customer/screens/customer_explore_screen.dart';
import 'package:ground_zero/features/customer/widgets/explore_tiles.dart';
import 'package:latlong2/latlong.dart';

class _Pref extends ExplorePreference {
  bool hybrid = false;
  @override
  bool read() => hybrid;
  @override
  Future<void> save(bool value) async {
    hybrid = value;
  }
}

void main() {
  const north = LatLng(33.72, 73.055), south = LatLng(33.56, 73.09);
  final one = DemoData.grounds.first.copyWith(
    point: north,
    name: 'North',
    pricePerHour: 4000,
  );
  final two = DemoData.grounds[1].copyWith(
    point: south,
    name: 'South',
    pricePerHour: 5000,
    facilities: [],
  );
  final grounds = [one, two];
  test('PostGIS, GeoJSON and local cache preserve latitude and longitude', () {
    expect(
      VenuePoint.read({'location_point': 'SRID=4326;POINT(73.055 33.72)'}),
      north,
    );
    expect(
      VenuePoint.read({
        'location_point': {
          'type': 'Point',
          'coordinates': [73.055, 33.72],
        },
      }),
      north,
    );
    for (final order in [Endian.little, Endian.big]) {
      final d = ByteData(25)
        ..setUint8(0, order == Endian.little ? 1 : 0)
        ..setUint32(1, 0x20000001, order)
        ..setUint32(5, 4326, order)
        ..setFloat64(9, north.longitude, order)
        ..setFloat64(17, north.latitude, order);
      final encoded = d.buffer
          .asUint8List()
          .map((n) => n.toRadixString(16).padLeft(2, '0'))
          .join();
      expect(VenuePoint.read({'location_point': encoded}), north);
    }
    expect(GroundModel.fromJson(one.toJson()).point, north);
    expect(VenuePoint.parse(91, 73), isNull);
    expect(VenuePoint.parse(double.nan, 0), isNull);
    expect(VenuePoint.parse(0, 0), isNull);
    expect(DemoData.grounds.first.point, isNull);
    expect(DemoData.grounds.first.mapPoint, isNotNull);
  });
  test('Karachi opening times include previous overnight shift and exclude closing minute', () {
    final g = one.copyWith(
      weekdayOpen: true,
      weekendOpen: false,
      openTime: '18:00:00',
      closeTime: '02:00:00',
    );
    expect(g.openAt(DateTime.utc(2026, 12, 11, 12, 59)), isFalse);
    expect(g.openAt(DateTime.utc(2026, 12, 11, 13)), isTrue);
    expect(g.openAt(DateTime.utc(2026, 12, 11, 20, 59)), isTrue);
    expect(g.openAt(DateTime.utc(2026, 12, 11, 21)), isFalse);
    expect(g.openAt(DateTime.utc(2026, 12, 12, 15)), isFalse);
  });
  test('strict price, sport, sector, distance, hours and lights combine', () {
    final f = ExploreFilter()
      ..cheap = true
      ..open = true
      ..query = ' f-7 '
      ..lights = true
      ..sport = SportType.futsal;
    final now = DateTime.utc(2026, 12, 11, 13);
    expect(f.apply(grounds, now, null), [one]);
    expect((ExploreFilter()..cheap = true).apply(grounds, now, null), [one]);
    expect(
      (ExploreFilter()..nearby = true).apply(
        [...grounds, DemoData.grounds.first],
        now,
        south,
      ),
      [two],
    );
    expect(one.pinPrice, 'Rs 4k');
    expect(one.copyWith(pricePerHour: 4250).pinPrice, 'Rs 4250');
    expect(one.copyWith(facilities: ['No floodlights']).floodlit, isFalse);
  });
  test('zoom separates clusters, selected pin leads the group', () {
    final close = clusterGrounds(
      grounds,
      (p) => Offset(p.latitude, p.longitude),
      two.id,
    );
    expect(close.single.first, two);
    expect(
      clusterGrounds(
        grounds,
        (p) => Offset(p.latitude * 1000, p.longitude * 1000),
        null,
      ),
      hasLength(2),
    );
  });
  test('theme, labelled satellite tiles and keyless external fallback', () {
    expect(
      tileTemplate(satellite: true, dark: false, mapbox: true),
      contains('satellite-streets-v12'),
    );
    expect(
      tileTemplate(satellite: false, dark: true, mapbox: true),
      contains('dark-v11'),
    );
    expect(
      tileTemplate(satellite: false, dark: false, mapbox: false),
      contains('openstreetmap'),
    );
    expect(satelliteLink(north, precise: true).queryParameters['zoom'], '19');
    expect(satelliteLink(north, precise: false).queryParameters['zoom'], '14');
  });

  Future<void> render(
    WidgetTester t,
    _Pref pref, {
    bool denied = false,
    List<GroundModel>? items,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          exploreGroundsProvider.overrideWith((ref) async => items ?? grounds),
          explorePreferenceProvider.overrideWithValue(pref),
          locateProvider.overrideWithValue(() async {
            if (denied) throw const LocationIssue('Location denied');
            return north;
          }),
        ],
        child: MaterialApp(
          home: CustomerExploreScreen(
            tileBuilder: (satellite, retry) => ColoredBox(
              key: ValueKey(satellite ? 'hybrid' : 'day'),
              color: Colors.grey,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, Finder target) async {
    await t.tap(target);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'pin, carousel, saved style, close zoom, locate and search stay synchronized',
    (t) async {
      final pref = _Pref();
      await render(t, pref);
      MapCamera camera() =>
          t.widget<FlutterMap>(find.byType(FlutterMap)).mapController!.camera;
      expect(find.byKey(const ValueKey('day')), findsOneWidget);
      await tap(t, find.text('Rs 5k'));
      expect(camera().center.latitude, closeTo(south.latitude, .0001));
      await tap(t, find.text('Satellite'));
      expect(pref.hybrid, isTrue);
      expect(camera().zoom, 19);
      expect(find.byKey(const ValueKey('hybrid')), findsOneWidget);
      await t.fling(find.byType(PageView), const Offset(300, 0), 850);
      await t.pumpAndSettle();
      expect(camera().center.latitude, closeTo(north.latitude, .0001));
      await tap(t, find.byTooltip('Locate me'));
      expect(camera().zoom, 15);
      await tap(t, find.text('Under Rs 5k'));
      expect(find.text('South'), findsNothing);
      await t.enterText(find.byType(TextField), 'not a venue');
      await t.pumpAndSettle();
      expect(find.text('No grounds found.'), findsOneWidget);
      await tap(t, find.text('Clear filters'));
      await tap(t, find.byTooltip('Show list'));
      expect(find.text('South'), findsOneWidget);
      await tap(t, find.byTooltip('Show map'));
      expect(find.byType(FlutterMap), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'location denial leaves map usable and saved satellite style loads',
    (t) async {
      await render(t, _Pref()..hybrid = true, denied: true);
      expect(find.byKey(const ValueKey('hybrid')), findsOneWidget);
      await tap(t, find.byTooltip('Locate me'));
      expect(find.text('Location denied'), findsOneWidget);
      await tap(t, find.text('Theme'));
      expect(find.byKey(const ValueKey('day')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('coincident venues can be selected individually', (t) async {
    await render(
      t,
      _Pref(),
      items: [
        one,
        two.copyWith(point: north),
      ],
    );
    await tap(t, find.text('2 grounds'));
    expect(find.byType(ListTile), findsNWidgets(2));
    await tap(t, find.byType(ListTile).last);
    await t.pumpWidget(const SizedBox());
  });
  test(
    'weekday overrides survive caching and closed days override general hours',
    () {
      final venue = GroundModel.fromJson({
        ...one.toJson(),
        'hours': [
          {
            'weekday': 5,
            'opens_at': '07:00:00',
            'closes_at': '23:00:00',
            'is_closed': true,
          },
        ],
      });
      expect(
        GroundModel.fromJson(venue.toJson())
            .openAt(DateTime.utc(2026, 12, 11, 12)),
        isFalse,
      );
    },
  );

  testWidgets(
    'large text and a short keyboard viewport retain search results',
    (t) async {
      await render(t, _Pref());
      t.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      t.view.viewInsets = const FakeViewPadding(bottom: 420);
      await t.pumpAndSettle();
      expect(find.text('North'), findsOneWidget);
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(find.byType(FlutterMap), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('provider attribution asset renders', (t) async {
    await t.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: MapCredits(mapbox: true, satellite: true)),
      ),
    );
    await t.pumpAndSettle();
    expect(find.text('© Mapbox'), findsOneWidget);
    expect(find.text('© Maxar'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
