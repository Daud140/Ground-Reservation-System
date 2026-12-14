# Phase F · Explore pitches

15 December 2026 · Task 6

Explore previously loaded the full venue list on each search edit and had no map. The [Explore screen](../lib/features/customer/screens/customer_explore_screen.dart) now shares one filtered result set between a map, a swipeable preview and the original list path. Tap a price to select its card, swipe a card to move the camera, and tap a card to open Ground details. Tap a group to zoom or choose between coincident listings.

## Map setup

I recommend Mapbox as the imagery provider for this Flutter project. [flutter_map](https://docs.fleaflet.dev/) renders the same price chips and carousel on Android, iOS and web. The [Mapbox Static Tiles API](https://docs.mapbox.com/api/maps/static-tiles/) supplies light, dark and [Satellite Streets](https://docs.mapbox.com/map-styles/reference/satellite-streets/) imagery with labels. The current implementation uses the classic Satellite Streets v12 style. Confirm availability for your account before launch. Mapbox Standard Satellite is incompatible with this raster API. Preserve the [provider attribution](https://docs.mapbox.com/help/dive-deeper/attribution/) including the logo, credits and feedback link.

Without a public token the Theme map uses OpenStreetMap with GroundZero colouring. Satellite asks before opening [Google Maps satellite view](https://developers.google.com/maps/documentation/urls/get-started) externally. This fallback requires no account setup. Keep the application identifier, caching and attribution intact and review the [OSM tile usage policy](https://operations.osmfoundation.org/policies/tiles/) before any public rollout. The provider is intended here for low-volume development.

**YOU MUST DO THIS** to enable embedded hybrid imagery. Create a dedicated public Mapbox token with the minimum read access needed by the Static Tiles API. Check usage limits, billing and applicable platform restrictions. Set MAPBOX_PUBLIC_TOKEN in your local build environment. A Flutter build definition is visible in a compiled app. Never supply a secret token or commit a credentials file.

```powershell
flutter pub get
flutter run --dart-define="MAPBOX_PUBLIC_TOKEN=$env:MAPBOX_PUBLIC_TOKEN"
```

Only a public token beginning with pk. enables the embedded mode. Theme is the default and the chosen in-app style persists in the local Hive settings box. The card zooms to level 19 for exact satellite pins and level 14 for neighbourhoods. Ground detail and image resolution depend on local coverage.

## Venue and location data

- [VenuePoint](../lib/features/customer/models/venue_point.dart) reads existing PostGIS geography points in GeoJSON, WKT or hexadecimal EWKB and supports separate latitude/longitude values. For installations with the V2 grounds.location_point column, owners can enter optional pitch coordinates in Ground Management. The database receives a WGS84 point with longitude first. This phase adds no migration and does not populate hosted records.
- The [filter logic](../lib/features/customer/models/explore_logic.dart) labels known neighbourhood centres as Area only. These are approximate display hints, never saved as venue coordinates. Unknown places remain searchable in the list. The 5 km filter uses exact pins only. Venue prices are hourly rates. Open now uses Karachi local time and opening hours including previous-day overnight shifts, separate from pitch availability. Legacy installations use their original ground hours and weekday/weekend fields.
- [Location access](../lib/features/customer/models/explore_services.dart) is foreground only, requested on Locate me or Within 5 km. The latest position stays in screen memory. Moving the map requests tiles for the displayed area. GPS coordinates are not saved to Hive or Supabase. Review the [geolocator setup](https://pub.dev/packages/geolocator) and app privacy disclosures before a store release. Use HTTPS or localhost on web.
- **YOU MUST DO THIS** before publishing exact locations. Verify coordinates with owners, confirm the V2 location field and weekly hours are deployed, and check a test venue from a real phone. Keep the Phase B and E staging precautions.

## Checks

Run `flutter test --no-pub test/phase_f_explore_test.dart`, `flutter test --no-pub` and `dart analyze lib test`. Widget tests inject tile content and location responses while using the real map camera. They do not verify paid imagery delivery or device GPS. On a provider-enabled staging build check native permission prompts, location denial, high-zoom pitch alignment, place labels, attribution and style retention on restart.

Four handoff modules follow this one. Task 7 covers the first-login tour, Task 8 covers payment experience, Task 9 covers the coordinated theme and accessibility work, and Task 10 covers final audit and release readiness. Publishing and release builds remain separate explicit requests.
