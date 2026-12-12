import 'dart:async';
import 'dart:convert' show jsonDecode;

import 'package:latlong2/latlong.dart' show LatLng;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:flutter_map_location_marker/flutter_map_location_marker.dart';
import 'package:flutter_map_vector_tiles/flutter_map_vector_tiles.dart' as vt;
import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/database.dart';
import '../screens/tower_screen.dart';
import '../viewmodels/home_viewmodel.dart';
import '../viewmodels/tower_viewmodel.dart';

final tower3 = SvgPicture.asset('assets/tower3.svg');
final tower4 = SvgPicture.asset('assets/tower4.svg');
final tower5 = SvgPicture.asset('assets/tower5.svg');
final tower6 = SvgPicture.asset('assets/tower6.svg');
final tower8 = SvgPicture.asset('assets/tower8.svg');
final tower10 = SvgPicture.asset('assets/tower10.svg');
final tower12 = SvgPicture.asset('assets/tower12.svg');
final towerUnringable = SvgPicture.asset('assets/tower_unringable.svg');

class TowerMarker extends Marker {
  final int towerId;

  const TowerMarker({
    super.key,
    required super.point,
    required super.child,
    super.height = 40,
    super.width = 40,
    super.alignment,
    required this.towerId,
  });
}

class MapWidget extends StatefulWidget {
  const MapWidget({
    super.key,
    required this.viewModel,
    required this.controller,
  });

  final HomeViewModel viewModel;
  final MapController controller;

  @override
  State<MapWidget> createState() => MapWidgetState();
}

class MapWidgetState extends State<MapWidget> {
  late final Future<vt.Style> _remoteStyle;
  late final Future<vt.Theme> _localTheme;

  late final PopupController _popupController;

  late AlignOnUpdate _alignOnUpdate;
  late final StreamController<double?> _alignPositionStreamController;

  late final ListenableBuilder _markerLayer;

  List<TowerMarker> markers = [];

  @override
  void initState() {
    super.initState();

    _remoteStyle = const vt.StyleReader(
      uri: 'https://tiles.openfreemap.org/styles/liberty',
    ).read();
    _localTheme = rootBundle
        .loadString('assets/map_style.json')
        .then((value) => vt.ThemeReader().read(jsonDecode(value)));

    _popupController = PopupController();

    _alignOnUpdate = AlignOnUpdate.never;
    _alignPositionStreamController = StreamController<double?>();

    _markerLayer = markerLayerBuilder();
  }

  @override
  void dispose() {
    final camera = widget.controller.camera;

    Future.delayed(Duration.zero, () async {
      widget.viewModel.saveMapCenter(
        camera.center.latitude,
        camera.center.longitude,
        camera.zoom,
      );
    });

    _alignPositionStreamController.close();
    _popupController.dispose();

    _remoteStyle.then((style) => style.dispose()).ignore();
    super.dispose();
  }

  Future<(vt.Style, vt.Theme)> getStyle() async {
    late final vt.Style style;
    late final vt.Theme theme;

    await Future.wait([
      _remoteStyle.then((value) => style = value),
      _localTheme.then((value) => theme = value),
    ]);

    return (style, theme);
  }

  @override
  Widget build(context) {
    final mapCenter = widget.viewModel.getMapCenter();

    return FutureBuilder(
      future: getStyle(),
      builder: (context, snapshot) {
        if (snapshot.data == null) {
          final error = snapshot.error;
          return Center(
            child: error != null
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text('Failed to load style:\n$error'),
                  )
                : const CircularProgressIndicator(),
          );
        }

        final remoteStyle = snapshot.data!.$1;
        final localTheme = snapshot.data!.$2;

        final flutterMap = FlutterMap(
          mapController: widget.controller,
          options: MapOptions(
            initialCenter: LatLng(mapCenter.latitude, mapCenter.longitude),
            initialZoom: mapCenter.zoom,
            maxZoom: 19,
            minZoom: 2,
            backgroundColor: Colors.transparent,
            interactionOptions: InteractionOptions(
              flags: ~(InteractiveFlag.rotate | InteractiveFlag.doubleTapZoom),
            ),
            onTap: (_, _) => _popupController.hideAllPopups(),
            onPositionChanged: (_, bool hasGesture) {
              if (hasGesture && _alignOnUpdate != AlignOnUpdate.never) {
                setState(() => _alignOnUpdate = AlignOnUpdate.never);
              }
            },
            onMapEvent: (ev) {
              if (ev is MapEventMove && ev.id == "showtower") {
                if (mounted) {
                  setState(() => _alignOnUpdate = AlignOnUpdate.never);
                }
              }
            },
          ),
          children: [
            // Map layer
            vt.VectorTileLayer(
              theme: localTheme,
              tileProviders: remoteStyle.providers,
              rasterSources: remoteStyle.rasterSources,
              sprites: remoteStyle.sprites,
            ),

            // Location marker
            CurrentLocationLayer(
              alignPositionStream: _alignPositionStreamController.stream,
              alignPositionOnUpdate: _alignOnUpdate,
              alignPositionAnimationDuration: const Duration(milliseconds: 500),
              style: LocationMarkerStyle(
                marker: DefaultLocationMarker(color: Colors.green[600]!),
                showAccuracyCircle: false,
                showHeadingSector: false,
              ),
            ),

            // Marker layer
            _markerLayer,

            // Attribution layer
            SafeArea(
              child: ExpandableAttributionLayer(
                alignment: Alignment.bottomLeft,
                forceInitialExpansionDurationElapse: false,
                initialExpansionDuration: widget.viewModel.showAttribution
                    ? const Duration(seconds: 5)
                    : const Duration(seconds: 0),
                foregroundColor: Colors.black54,
                customButtonIconBuilder: (context, isExpanded) => isExpanded
                    ? Icon(Icons.info_outline, color: Colors.white)
                    : Icon(Icons.info_outline),
                expandedBuilder: (context) => Text.rich(
                  maxLines: 1,
                  softWrap: false,
                  TextSpan(
                    children: [
                      TextSpan(
                        text: "OpenFreeMap",
                        style: TextStyle(decoration: TextDecoration.underline),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () =>
                              launchUrl(Uri.parse('https://openfreemap.org')),
                      ),
                      const TextSpan(text: ", "),
                      TextSpan(
                        text: "OpenMapTiles",
                        style: TextStyle(decoration: TextDecoration.underline),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () =>
                              launchUrl(Uri.parse('https://openmaptiles.org')),
                      ),
                      const TextSpan(text: ", "),
                      TextSpan(
                        text: "OpenStreetMap",
                        style: TextStyle(decoration: TextDecoration.underline),
                        recognizer: TapGestureRecognizer()
                          ..onTap = () => launchUrl(
                            Uri.parse(
                              'https://www.openstreetmap.org/copyright',
                            ),
                          ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            // Location button
            Align(
              alignment: Alignment.bottomRight,
              child: Padding(
                padding: EdgeInsets.all(4),
                child: IconButton(
                  icon: (_alignOnUpdate == AlignOnUpdate.never)
                      ? Icon(Icons.location_searching)
                      : Icon(Icons.my_location, color: Colors.deepPurple),
                  onPressed: () {
                    setState(
                      () => _alignOnUpdate =
                          (_alignOnUpdate == AlignOnUpdate.never)
                          ? AlignOnUpdate.always
                          : AlignOnUpdate.never,
                    );
                    _alignPositionStreamController.add(null);
                  },
                ),
              ),
            ),
          ],
        );

        // Only show attribution on first run
        widget.viewModel.doneAttribution();

        return flutterMap;
      },
    );
  }

  ListenableBuilder markerLayerBuilder() {
    return ListenableBuilder(
      listenable: widget.viewModel,
      builder: (context, _) {
        markers = widget.viewModel.towers
            .map(
              (t) => TowerMarker(
                towerId: t.towerId,
                point: LatLng(t.latitude, t.longitude),
                alignment: const Alignment(0, -1),
                child: Stack(
                  alignment: Alignment.bottomRight,
                  children: [
                    ...[
                      t.unringable
                          ? towerUnringable
                          : switch (t.bells) {
                              <= 3 => tower3,
                              4 => tower4,
                              5 => tower5,
                              6 || 7 => tower6,
                              8 || 9 => tower8,
                              10 || 11 => tower10,
                              _ => tower12,
                            },
                    ],
                    ...((widget.viewModel.hasVisit(t.towerId))
                        ? [
                            Icon(
                              Icons.verified,
                              size: IconTheme.of(context).size! * 0.65,
                              color: Colors.black.withValues(alpha: 0.5),
                            ),
                          ]
                        : []),
                  ],
                ),
              ),
            )
            .toList();

        return PopupScope(
          popupController: _popupController,
          child: MarkerClusterLayerWidget(
            options: MarkerClusterLayerOptions(
              markers: markers,
              onMarkerTap: (_) {
                if (_alignOnUpdate != AlignOnUpdate.never) {
                  setState(() => _alignOnUpdate = AlignOnUpdate.never);
                }
              },
              onClusterTap: (_) {
                if (_alignOnUpdate != AlignOnUpdate.never) {
                  setState(() => _alignOnUpdate = AlignOnUpdate.never);
                }
                _popupController.hideAllPopups();
              },
              padding: const EdgeInsets.all(50),
              popupOptions: PopupOptions(
                popupController: _popupController,
                popupBuilder: (_, marker) => popupBuilder(marker),
              ),
              disableClusteringAtZoom: 13,
              showPolygon: false,
              builder: (context, markers) {
                return Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    color: Colors.blue,
                  ),
                  child: Center(
                    child: Text(
                      markers.length.toString(),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget popupBuilder(Marker marker) {
    final tower = widget.viewModel.getTower((marker as TowerMarker).towerId);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        color: Theme.of(context).cardColor,
      ),
      width: 250,
      margin: const EdgeInsets.all(4),
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.all(4),
            child: Text(tower.place, textScaler: TextScaler.linear(1.3)),
          ),
          Padding(
            padding: const EdgeInsets.all(4),
            child: Text(tower.dedication),
          ),
          Padding(
            padding: const EdgeInsets.all(4),
            child: Text(
              "${HomeViewModel.weightCwt(tower.weight).round()} cwt (${tower.bells})",
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                TextButton(
                  child: const Text("Cancel"),
                  onPressed: () => _popupController.hideAllPopups(),
                ),
                TextButton(
                  child: const Text("Info"),
                  onPressed: () {
                    _popupController.hideAllPopups();
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (context) => TowerScreen(
                          viewModel: TowerViewModel(
                            database: context.read<AppDatabase>(),
                            towerId: tower.towerId,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
