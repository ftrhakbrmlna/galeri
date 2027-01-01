import 'package:flutter/cupertino.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart' as ll;
import 'package:photo_manager/photo_manager.dart';
import 'main.dart';
import 'motion.dart';

class PlacesPage extends StatefulWidget {
  const PlacesPage(this.all, {super.key});
  final List<AssetEntity> all;
  @override
  State<PlacesPage> createState() => _PlacesPageState();
}

class _PlacesPageState extends State<PlacesPage> {
  // Photos about 1 km apart share one marker.
  final spots = <String, (ll.LatLng, List<AssetEntity>)>{};
  bool loading = true;

  @override
  void initState() {
    super.initState();
    scan();
  }

  Future<void> scan() async {
    await PhotoManager.requestPermissionExtend(
        requestOption: const PermissionRequestOption(
            androidPermission: AndroidPermission(type: RequestType.common, mediaLocation: true)));
    for (final a in widget.all) {
      if (!mounted) return;
      try {
        final p = await a.latlngAsync();
        final lat = p?.latitude, lng = p?.longitude;
        if (lat == null || lng == null || (lat == 0 && lng == 0)) continue;
        (spots['${lat.toStringAsFixed(2)},${lng.toStringAsFixed(2)}'] ??= (ll.LatLng(lat, lng), [])).$2.add(a);
      } catch (_) {
        // No readable location.
      }
    }
    if (mounted) setState(() => loading = false);
  }

  @override
  Widget build(BuildContext context) => CupertinoPageScaffold(
        navigationBar: const CupertinoNavigationBar(middle: Text('Peta Foto')),
        child: loading
            ? const Center(child: CupertinoActivityIndicator())
            : spots.isEmpty
                ? const Center(child: Text('Belum ada foto berlokasi'))
                : Stack(children: [
                    FlutterMap(
                      options: MapOptions(initialCenter: spots.values.first.$1, initialZoom: 9),
                      children: [
                        TileLayer(urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png', userAgentPackageName: 'id.arqode.galeri'),
                        MarkerLayer(markers: [
                          for (final (point, items) in spots.values)
                            Marker(
                              point: point,
                              width: 56,
                              height: 56,
                              child: GestureDetector(
                                onTap: () => Navigator.of(context).push(CupertinoPageRoute<void>(
                                    builder: (_) => CupertinoPageScaffold(child: Gallery(title: '${items.length} di sini', items: items)))),
                                child: Stack(fit: StackFit.expand, children: [
                                  ClipRRect(borderRadius: BorderRadius.circular(10), child: thumb(items.first)),
                                  Center(child: Text('${items.length}', style: const TextStyle(color: CupertinoColors.white, shadows: [Shadow(blurRadius: 4)]))),
                                ]),
                              ),
                            ),
                        ]),
                      ],
                    ),
                    const Positioned(
                        right: 4,
                        bottom: 4,
                        child: Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 11, color: CupertinoColors.black))),
                  ]),
      );
}
