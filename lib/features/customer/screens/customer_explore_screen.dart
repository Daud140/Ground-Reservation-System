import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/explore_logic.dart';
import '../models/explore_services.dart';
import '../models/ground_model.dart';
import '../widgets/explore_tiles.dart';

class CustomerExploreScreen extends ConsumerStatefulWidget {
  const CustomerExploreScreen({super.key, this.tileBuilder});
  final Widget Function(bool satellite, VoidCallback onError)? tileBuilder;
  @override
  ConsumerState<CustomerExploreScreen> createState() =>
      _CustomerExploreScreenState();
}

class _CustomerExploreScreenState extends ConsumerState<CustomerExploreScreen> {
  final _query = TextEditingController();
  final _map = MapController();
  final _cards = PageController(viewportFraction: .91);
  ExploreFilter _filter = ExploreFilter();
  bool _list = false, _ready = false, _locating = false, _tileError = false;
  int _retry = 0;
  late bool _satellite;
  bool get _hybrid => hasMapbox || widget.tileBuilder != null;
  String? _selected;
  LatLng? _here;
  late final Timer _tick;
  List<GroundModel> get _results => _filter.apply(
    ref.read(exploreGroundsProvider).asData?.value ?? [],
    DateTime.now(),
    _here,
  );

  @override
  void initState() {
    super.initState();
    _satellite = _hybrid && ref.read(explorePreferenceProvider).read();
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _filter.open) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick.cancel();
    _query.dispose();
    _map.dispose();
    _cards.dispose();
    super.dispose();
  }

  void _message(String message, {bool settings = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: settings
              ? SnackBarAction(
                  label: 'Settings',
                  onPressed: Geolocator.openAppSettings,
                )
              : null,
        ),
      );
  }

  void _fit(List<GroundModel> grounds) {
    if (!_ready || _list) return;
    final points = grounds
        .map((g) => g.mapPoint)
        .whereType<LatLng>()
        .toSet()
        .toList();
    if (points.isEmpty) {
      _map.move(_here ?? twinCities, 11);
      return;
    }
    if (points.length == 1) {
      _map.move(
        points.first,
        grounds.first.point == null
            ? 14
            : _satellite
            ? 19
            : 16,
      );
      return;
    }
    _map.fitCamera(
      CameraFit.coordinates(
        coordinates: points,
        padding: const EdgeInsets.fromLTRB(50, 78, 50, 56),
        maxZoom: 17,
      ),
    );
  }

  void _change(VoidCallback update) {
    setState(() {
      update();
      _selected = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_cards.hasClients) _cards.jumpToPage(0);
      _fit(_results);
    });
  }

  void _select(GroundModel ground, {bool fromCard = false}) {
    final point = ground.mapPoint;
    setState(() => _selected = ground.id);
    if (!fromCard && _cards.hasClients) {
      final index = _results.indexWhere((g) => g.id == ground.id);
      if (index >= 0) _cards.jumpToPage(index);
    }
    if (_ready && point != null) {
      _map.move(
        point,
        ground.point == null
            ? 14
            : _satellite
            ? 19
            : 16,
      );
    }
  }

  Future<void> _locate({bool nearby = false}) async {
    if (_locating) return;
    setState(() => _locating = true);
    try {
      final point = await ref.read(locateProvider)();
      if (!mounted) return;
      setState(() => _here = point);
      if (nearby) _change(() => _filter.nearby = true);
      if (_ready && !_list && !nearby) _map.move(point, 15);
    } on LocationIssue catch (e) {
      _message(e.reason, settings: e.settings);
    } catch (_) {
      _message('Location unavailable. Try again or search by sector.');
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _style(bool satellite, GroundModel? current) async {
    if (satellite && !_hybrid) {
      final target = current?.mapPoint ?? _map.camera.center;
      final exact = current?.point != null;
      final launch = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Satellite view'),
          content: Text(
            'In-app imagery is not configured. Open ${exact ? current!.name : 'this area'} in Google Maps satellite view?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Open satellite'),
            ),
          ],
        ),
      );
      if (launch == true && mounted) {
        try {
          if (!await launchUrl(
            satelliteLink(target, precise: exact),
            mode: LaunchMode.externalApplication,
          )) {
            _message('Could not open Google Maps.');
          }
        } catch (_) {
          _message('Could not open Google Maps.');
        }
      }
      return;
    }
    if (satellite == _satellite) return;
    setState(() {
      _satellite = satellite;
      _tileError = false;
    });
    if (current != null) _select(current);
    try {
      await ref.read(explorePreferenceProvider).save(satellite);
    } catch (_) {
      _message('Could not save your map preference.');
    }
  }

  void _cluster(List<GroundModel> group) {
    if (group.length == 1) {
      _select(group.first);
      return;
    }
    if (_map.camera.zoom < 18 &&
        group.map((g) => g.mapPoint).toSet().length > 1) {
      _map.fitCamera(
        CameraFit.coordinates(
          coordinates: group.map((g) => g.mapPoint!).toList(),
          padding: const EdgeInsets.all(76),
          maxZoom: 19,
        ),
      );
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        children: [
          for (final g in group)
            ListTile(
              title: Text(g.name),
              subtitle: Text(g.location),
              trailing: Text(g.pinPrice),
              onTap: () {
                Navigator.pop(sheet);
                _select(g);
              },
            ),
        ],
      ),
    );
  }

  Widget _filters() {
    Widget chip(String label, bool active, VoidCallback onTap) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: active,
        onSelected: (_) => onTap(),
      ),
    );
    return SizedBox(
      height: 50,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: [
          chip(
            'Open now',
            _filter.open,
            () => _change(() => _filter.open = !_filter.open),
          ),
          chip(
            'Under Rs 5k',
            _filter.cheap,
            () => _change(() => _filter.cheap = !_filter.cheap),
          ),
          chip(
            'Floodlit',
            _filter.lights,
            () => _change(() => _filter.lights = !_filter.lights),
          ),
          chip('Within 5 km', _filter.nearby, () {
            if (_here == null) {
              _locate(nearby: true);
              return;
            }
            _change(() => _filter.nearby = !_filter.nearby);
          }),
          chip(
            'All sports',
            _filter.sport == null,
            () => _change(() => _filter.sport = null),
          ),
          for (final s in SportType.values)
            chip(
              s.displayName,
              _filter.sport == s,
              () =>
                  _change(() => _filter.sport = _filter.sport == s ? null : s),
            ),
        ],
      ),
    );
  }

  Widget _card(GroundModel g) {
    final precise = g.point != null;
    final hint = precise
        ? g.location
        : g.mapPoint == null
        ? 'Pin unavailable · ${g.location}'
        : 'Area only · ${g.location}';
    final image = g.primaryImage;
    Widget placeholder() => const ColoredBox(
      color: Color(0xffd1fae5),
      child: Center(
        child: Icon(Icons.stadium_outlined, color: Color(0xff006748)),
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      margin: const EdgeInsets.symmetric(horizontal: 5, vertical: 5),
      child: InkWell(
        onTap: () => context.push('/customer/ground/${g.id}'),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  width: 64,
                  height: 76,
                  child: image.startsWith('https://')
                      ? Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => placeholder(),
                        )
                      : Image.asset(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => placeholder(),
                        ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      g.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      hint,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12),
                    ),
                    Text(
                      '${g.sportType.displayName} · ${g.pinPrice}/hr',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                    ),
                    Text(
                      'Ground details →',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _markers(
    BuildContext context,
    List<GroundModel> results,
    String? current,
  ) {
    final camera = MapCamera.of(context);
    final groups = clusterGrounds(
      results,
      camera.latLngToScreenOffset,
      current,
    );
    return MarkerLayer(
      markers: [
        if (_here != null)
          Marker(
            point: _here!,
            width: 28,
            height: 28,
            child: IgnorePointer(
              child: Semantics(
                label: 'Your location',
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: Colors.blue,
                    border: Border.all(color: Colors.white, width: 3),
                    boxShadow: const [
                      BoxShadow(color: Colors.black26, blurRadius: 6),
                    ],
                  ),
                ),
              ),
            ),
          ),
        for (final group in groups)
          Marker(
            point: group.first.mapPoint!,
            width: 82,
            height: 44,
            child: Semantics(
              button: true,
              label: group.length == 1
                  ? '${group.first.name}, ${group.first.pinPrice} per hour'
                  : '${group.length} grounds',
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _cluster(group),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: group.first.id == current
                          ? const Color(0xff007451)
                          : const Color(0xff0B1220),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: Colors.white, width: 2),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 7,
                          offset: Offset(0, 2),
                        ),
                      ],
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        group.length > 1
                            ? '${group.length} grounds'
                            : group.first.pinPrice,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _canvas(List<GroundModel> results) {
    final current =
        results.where((g) => g.id == _selected).firstOrNull ??
        results.firstOrNull;
    final color = Theme.of(context).colorScheme.surface;
    void failed() {
      if (!mounted || _tileError) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_tileError) setState(() => _tileError = true);
      });
      WidgetsBinding.instance.scheduleFrame();
    }

    return Stack(
      children: [
        FlutterMap(
          mapController: _map,
          options: MapOptions(
            initialCenter: twinCities,
            initialZoom: 11,
            minZoom: 4,
            maxZoom: 20,
            interactionOptions: const InteractionOptions(
              flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
            ),
            onMapReady: () {
              if (!mounted || _list) return;
              _ready = true;
              if (_selected != null &&
                  current?.id == _selected &&
                  current?.mapPoint != null) {
                _select(current!);
              } else {
                _fit(results);
              }
            },
          ),
          children: [
            widget.tileBuilder?.call(_satellite, failed) ??
                ExploreTiles(
                  key: ValueKey('$_satellite-$_retry'),
                  satellite: _satellite,
                  onError: failed,
                ),
            Builder(builder: (ctx) => _markers(ctx, results, current?.id)),
          ],
        ),
        Positioned(
          top: 10,
          left: 12,
          child: Material(
            color: color,
            borderRadius: BorderRadius.circular(28),
            elevation: 3,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5),
              child: Row(
                children: [
                  for (final mode in [false, true])
                    TextButton(
                      style: TextButton.styleFrom(
                        minimumSize: const Size(64, 44),
                        backgroundColor: mode == _satellite
                            ? const Color(0xff006748)
                            : null,
                        foregroundColor: mode == _satellite
                            ? Colors.white
                            : Theme.of(context).colorScheme.onSurface,
                      ),
                      onPressed: () => _style(mode, current),
                      child: Text(
                        mode ? 'Satellite' : 'Theme',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          right: 10,
          top: 10,
          child: Material(
            color: color,
            elevation: 3,
            shape: const CircleBorder(),
            child: IconButton(
              tooltip: 'Locate me',
              onPressed: _locating ? null : () => _locate(),
              icon: _locating
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location),
            ),
          ),
        ),
        if (_tileError)
          Positioned(
            top: 68,
            left: 12,
            child: FilledButton.icon(
              onPressed: () => setState(() {
                _tileError = false;
                _retry++;
              }),
              icon: const Icon(Icons.refresh),
              label: const Text('Retry map'),
            ),
          ),
        Positioned(
          left: 6,
          right: 6,
          bottom: 5,
          child: Align(
            alignment: Alignment.bottomLeft,
            child: MapCredits(
              mapbox: hasMapbox,
              satellite: _satellite,
              controller: _map,
            ),
          ),
        ),
      ],
    );
  }

  Widget _content(List<GroundModel> grounds) {
    final results = _filter.apply(grounds, DateTime.now(), _here);
    if (results.isEmpty) {
      _ready = false;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _filter.nearby
                    ? 'No verified pins within 5 km.'
                    : 'No grounds found.',
                textAlign: TextAlign.center,
              ),
              TextButton(
                onPressed: () => _change(() {
                  _query.clear();
                  _filter = ExploreFilter();
                }),
                child: const Text('Clear filters'),
              ),
            ],
          ),
        ),
      );
    }
    final height = MediaQuery.textScalerOf(context).scale(14) * 6 + 42;
    return LayoutBuilder(
      builder: (context, box) {
        if (_list || box.maxHeight < height + 175) {
          _ready = false;
          return ListView.builder(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            itemCount: results.length,
            itemBuilder: (_, i) => _card(results[i]),
          );
        }
        return Column(
          children: [
            Expanded(child: _canvas(results)),
            SizedBox(
              height: height,
              child: PageView.builder(
                key: ValueKey(results.map((g) => g.id).join('|')),
                controller: _cards,
                itemCount: results.length,
                onPageChanged: (i) {
                  if (i < results.length) _select(results[i], fromCard: true);
                },
                itemBuilder: (_, i) => _card(results[i]),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = ref.watch(exploreGroundsProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'Explore Pitches',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh grounds',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              _ready = false;
              _selected = null;
              ref.invalidate(exploreGroundsProvider);
            },
          ),
          IconButton(
            tooltip: _list ? 'Show map' : 'Show list',
            icon: Icon(_list ? Icons.map_outlined : Icons.view_list_outlined),
            onPressed: () {
              FocusScope.of(context).unfocus();
              setState(() {
                _list = !_list;
                _ready = false;
              });
            },
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: TextField(
                controller: _query,
                onChanged: (value) => _change(() => _filter.query = value),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search by arena name or sector...',
                  hintStyle: const TextStyle(fontSize: 13),
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () => _change(() {
                            _query.clear();
                            _filter.query = '';
                          }),
                          icon: const Icon(Icons.close),
                        ),
                  isDense: true,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
              ),
            ),
            _filters(),
            Expanded(
              child: data.when(
                skipLoadingOnRefresh: false,
                data: _content,
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (_, _) => Center(
                  child: TextButton.icon(
                    onPressed: () => ref.invalidate(exploreGroundsProvider),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Could not load grounds. Retry'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
