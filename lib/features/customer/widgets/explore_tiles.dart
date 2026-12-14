import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

const _token = String.fromEnvironment('MAPBOX_PUBLIC_TOKEN');
final hasMapbox = _token.startsWith('pk.') && _token.trim() == _token;

String tileTemplate({
  required bool satellite,
  required bool dark,
  required bool mapbox,
}) {
  if (!mapbox) return 'https://tile.openstreetmap.org/{z}/{x}/{y}.png';
  final style = satellite
      ? 'satellite-streets-v12'
      : dark
      ? 'dark-v11'
      : 'light-v11';
  return 'https://api.mapbox.com/styles/v1/mapbox/$style/tiles/256/{z}/{x}/{y}';
}

// Keep the client token out of TileLayer diagnostics and cache identifiers.
class _TileClient extends http.BaseClient {
  final _client = http.Client();
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request.url.host != 'api.mapbox.com') return _client.send(request);
    final target = request.url.replace(
      queryParameters: {'access_token': _token},
    );
    try {
      final res = await _client
          .send(
            http.Request('GET', target)
              ..headers.addAll(request.headers)
              ..followRedirects = false,
          )
          .timeout(const Duration(seconds: 12));
      final bytes = await res.stream.toBytes().timeout(
        const Duration(seconds: 12),
      );
      return http.StreamedResponse(
        Stream.value(bytes),
        res.statusCode,
        request: request,
        headers: res.headers,
      );
    } catch (_) {
      throw http.ClientException('Map tile unavailable');
    }
  }

  @override
  void close() => _client.close();
}

class ExploreTiles extends StatefulWidget {
  const ExploreTiles({
    super.key,
    required this.satellite,
    required this.onError,
  });
  final bool satellite;
  final VoidCallback onError;
  @override
  State<ExploreTiles> createState() => _ExploreTilesState();
}

class _ExploreTilesState extends State<ExploreTiles> {
  final _client = _TileClient();
  late final _provider = NetworkTileProvider(
    httpClient: _client,
    attemptDecodeOfHttpErrorResponses: false,
  );
  @override
  void dispose() {
    _client.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final layer = TileLayer(
      urlTemplate: tileTemplate(
        satellite: widget.satellite,
        dark: dark,
        mapbox: hasMapbox,
      ),
      userAgentPackageName: 'com.groundzero.ground_zero',
      tileProvider: _provider,
      panBuffer: 0,
      maxNativeZoom: hasMapbox ? 20 : 19,
      errorTileCallback: (_, _, _) {
        if (mounted) widget.onError();
      },
    );
    if (widget.satellite) return layer;
    final toned = ColorFiltered(
      colorFilter: ColorFilter.mode(
        dark ? const Color(0x4216203A) : const Color(0x1929A87C),
        BlendMode.srcATop,
      ),
      child: layer,
    );
    return dark && !hasMapbox
        ? darkModeTilesContainerBuilder(context, toned)
        : toned;
  }
}

class MapCredits extends StatelessWidget {
  const MapCredits({
    super.key,
    required this.mapbox,
    this.satellite = false,
    this.controller,
  });
  final bool mapbox;
  final bool satellite;
  final MapController? controller;

  Uri _link(String url) {
    if (controller != null && url == 'https://apps.mapbox.com/feedback/') {
      final camera = controller!.camera;
      return Uri.parse(
        '$url#/${camera.center.longitude}/${camera.center.latitude}/${camera.zoom}',
      );
    }
    return Uri.parse(url);
  }

  @override
  Widget build(BuildContext context) {
    Widget link(String url, Widget child) => InkWell(
      onTap: () => launchUrl(_link(url), mode: LaunchMode.externalApplication),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 3),
        child: child,
      ),
    );
    return Material(
      color: Colors.white.withValues(alpha: .95),
      borderRadius: BorderRadius.circular(6),
      child: DefaultTextStyle(
        style: const TextStyle(fontSize: 10, color: Color(0xff0b3040)),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (mapbox) ...[
              link(
                'https://www.mapbox.com/',
                SvgPicture.asset(
                  'assets/icons/mapbox-logo.svg',
                  height: 20,
                  semanticsLabel: 'Mapbox',
                ),
              ),
              link('https://www.mapbox.com/', const Text('© Mapbox')),
            ],
            link(
              'https://www.openstreetmap.org/copyright',
              const Text('© OpenStreetMap contributors'),
            ),
            if (mapbox && satellite)
              link('https://www.maxar.com/', const Text('© Maxar')),
            if (mapbox)
              link(
                'https://apps.mapbox.com/feedback/',
                const Text('Improve this map'),
              ),
          ],
        ),
      ),
    );
  }
}
