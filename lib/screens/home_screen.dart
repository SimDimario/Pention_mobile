import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import '../services/pention_api_service.dart';
import '../widgets/status_pill.dart';
import '../widgets/info_card.dart';
import '../widgets/mini_spectrum_chart.dart';
import 'dart:io';
import 'package:open_filex/open_filex.dart';
import 'package:share_plus/share_plus.dart';
import '../services/report_pdf_service.dart';
import '../widgets/city_search_bar.dart';

enum PickMode { none, pickingVan, pickingSource }

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  static const String _pentionHost = String.fromEnvironment(
    'PENTION_HOST',
    defaultValue: '10.0.2.2',
  );

  late final PentionApiService _api = PentionApiService(
    baseUrl: 'http://$_pentionHost:8005',
    wsUrl: 'ws://$_pentionHost:8005/ws',
  );

  final MapController _mapController = MapController();

  LatLng _center = const LatLng(52.37, 4.9);
  double _zoom = 14;

  PickMode _pickMode = PickMode.none;
  LatLng? _vanPoint;
  LatLng? _sourcePoint;

  LatLng? _consideredPoint;

  LatLng? _liveVan;
  final List<LatLng> _livePath = [];

  SimStatus _status = SimStatus.idle;
  bool _running = false;
  bool _loading = false;
  String? _error;

  Map<String, dynamic>? _simInfo;
  Map<String, dynamic>? _monitoring;
  Map<String, dynamic>? _trajectory;
  Map<String, dynamic>? _bundle;
  Map<String, dynamic>? _classification;
  List<double>? _spectrum;

  int _tabIndex = 0;

  @override
  void initState() {
    super.initState();
    _loadMapConfig();
    _api.connectWebSocket();
    _api.wsStream.listen(_handleWsMessage);
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  Future<void> _loadMapConfig() async {
    try {
      final cfg = await _api.getMapConfig();
      final c = cfg['center'];
      setState(() {
        _center = LatLng((c['lat'] as num).toDouble(), (c['lon'] as num).toDouble());
        _zoom = (cfg['zoom'] as num?)?.toDouble() ?? 14;
      });
      _mapController.move(_center, _zoom);
    } catch (e) {
      setState(() => _error = 'Config non disponibile: $e');
    }
  }

  void _onCitySelected(double lat, double lon, String displayName) {
    final target = LatLng(lat, lon);
    setState(() {
      _center = target;
    });
    _mapController.move(target, 13);
  }

  void _handleWsMessage(Map<String, dynamic> msg) {
    final type = msg['type'];
    setState(() {
      switch (type) {
        case 'init':
          _livePath.clear();
          final van = msg['van'];
          final src = msg['source'];
          _liveVan = LatLng((van['lat'] as num).toDouble(), (van['lon'] as num).toDouble());
          _sourcePoint = LatLng((src['lat'] as num).toDouble(), (src['lon'] as num).toDouble());
          _vanPoint = null; // il marker "scelto" lascia il posto a quello live
          _livePath.add(_liveVan!);
          _status = SimStatus.patrolling;
          _running = true;
          break;
        case 'van_update':
          final lat = (msg['lat'] as num).toDouble();
          final lon = (msg['lon'] as num).toDouble();
          _liveVan = LatLng(lat, lon);
          _livePath.add(_liveVan!);
          _status = msg['status'] == 'detected' ? SimStatus.detected : SimStatus.patrolling;
          break;
        case 'detection_result':
          _status = SimStatus.detected;
          _running = false;
          _monitoring = msg['monitoring'] as Map<String, dynamic>?;
          _bundle = msg['forensic_bundle'] as Map<String, dynamic>?;
          _trajectory = msg['trajectory_analysis'] as Map<String, dynamic>?;

          final classification = msg['classification'] as Map<String, dynamic>?;
          _classification = classification;

          final rawSpectrum = msg['spectrum'] as List?;
          if (rawSpectrum != null) {
            _spectrum = rawSpectrum.map((e) => (e as num).toDouble()).toList();
          }

          final considered = _trajectory?['considered_point'];
          if (considered != null &&
              considered['latitude'] != null &&
              considered['longitude'] != null) {
            _consideredPoint = LatLng(
              (considered['latitude'] as num).toDouble(),
              (considered['longitude'] as num).toDouble(),
            );
          }

          final pred = _trajectory?['predicted_source'];
          if (pred != null) {
            _simInfo = {
              'simulation_id': msg['simulation_id'],
              'confidence': pred['confidence'],
            };
          }
          break;
        case 'sim_end':
          _running = false;
          if (_status != SimStatus.detected) _status = SimStatus.idle;
          break;
        case 'error':
          _status = SimStatus.error;
          _running = false;
          _error = msg['message']?.toString();
          break;
      }
    });
  }

  void _startPicking() {
    setState(() {
      _pickMode = PickMode.pickingVan;
      _vanPoint = null;
      _sourcePoint = null;
      _liveVan = null;
      _livePath.clear();
    });
  }

  void _cancelPicking() {
    setState(() => _pickMode = PickMode.none);
  }

  void _onMapTap(TapPosition tapPos, LatLng point) {
    if (_pickMode == PickMode.pickingVan) {
      setState(() {
        _vanPoint = point;
        _pickMode = PickMode.pickingSource;
      });
    } else if (_pickMode == PickMode.pickingSource) {
      setState(() {
        _sourcePoint = point;
        _pickMode = PickMode.none;
      });
    }
  }

  Future<void> _startSimulation({bool near = false}) async {
    setState(() {
      _loading = true;
      _error = null;
      _livePath.clear();
    });
    try {
      final action = near ? _api.startSimulationNear : _api.startSimulation;
      await action(
        vanLat: _vanPoint?.latitude,
        vanLon: _vanPoint?.longitude,
        sourceLat: _sourcePoint?.latitude,
        sourceLon: _sourcePoint?.longitude,
      );
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      setState(() => _loading = false);
    }
  }

  Future<void> _reset() async {
    try {
      await _api.reset();
      setState(() {
        _running = false;
        _status = SimStatus.idle;
        _livePath.clear();
        _liveVan = null;
        _vanPoint = null;
        _consideredPoint = null;
        _sourcePoint = null;
        _simInfo = null;
        _monitoring = null;
        _trajectory = null;
        _bundle = null;
        _classification = null;
        _spectrum = null;
      });
    } catch (e) {
      setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildMapTab(),
          _buildDashboardTab(),
          _buildReportTab(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tabIndex,
        onTap: (i) => setState(() => _tabIndex = i),
        type: BottomNavigationBarType.fixed,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.map), label: 'Mappa'),
          BottomNavigationBarItem(icon: Icon(Icons.analytics), label: 'Dashboard'),
          BottomNavigationBarItem(icon: Icon(Icons.description), label: 'Report'),
        ],
      ),
    );
  }

  // ---------------- TAB 1: MAPPA ----------------
  Widget _buildMapTab() {
    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: _center,
            initialZoom: _zoom,
            onTap: _onMapTap,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.example.pention',
            ),
            if (_livePath.length > 1)
              PolylineLayer(polylines: [
                Polyline(points: _livePath, strokeWidth: 4, color: Colors.blue),
              ]),
            MarkerLayer(markers: [
              // furgone: mostra SOLO uno dei due, mai entrambi insieme
              if (_liveVan != null)
                Marker(
                  point: _liveVan!,
                  width: 36,
                  height: 36,
                  child: const Icon(Icons.local_shipping, color: Colors.blue, size: 32),
                )
              else if (_vanPoint != null)
                Marker(
                  point: _vanPoint!,
                  width: 36,
                  height: 36,
                  child: const Icon(Icons.local_shipping, color: Colors.blue, size: 32),
                ),
              if (_sourcePoint != null)
                Marker(
                  point: _sourcePoint!,
                  width: 36,
                  height: 36,
                  child: const Icon(Icons.warning_rounded, color: Colors.red, size: 32),
                ),
              if (_consideredPoint != null)
                Marker(
                  point: _consideredPoint!,
                  width: 40,
                  height: 40,
                  child: const Icon(Icons.star, color: Colors.amber, size: 34),
                ),
            ]),
          ],
        ),

        // banner modalità selezione punti
        if (_pickMode != PickMode.none)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Container(
                margin: const EdgeInsets.all(10),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0EA5E9),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        _pickMode == PickMode.pickingVan
                            ? 'Tocca la mappa per il punto del van'
                            : 'Ora tocca la mappa per la sorgente',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ),
                    TextButton(
                      onPressed: _cancelPicking,
                      child: const Text('Annulla', style: TextStyle(color: Colors.white)),
                    ),
                  ],
                ),
              ),
            ),
          ),

        // status pill in alto
        // barra di ricerca città + status pill, solo se non stai selezionando punti
        if (_pickMode == PickMode.none)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CitySearchBar(
                      api: _api,
                      onCitySelected: _onCitySelected,
                    ),
                    const SizedBox(height: 8),
                    StatusPill(status: _status),
                  ],
                ),
              ),
            ),
          ),
        // errore, se presente
        if (_error != null)
          Positioned(
            bottom: 90,
            left: 12,
            right: 12,
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  border: Border.all(color: Colors.red),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
              ),
            ),
          ),

        // pulsanti azione in basso
        Positioned(
          bottom: 12,
          left: 12,
          right: 12,
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _loading || _running ? null : _startPicking,
                  icon: const Icon(Icons.place, size: 18),
                  label: const Text('Punti'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _loading || _running ? null : () => _startSimulation(),
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Start'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _loading ? null : _reset,
                  icon: const Icon(Icons.refresh, size: 18),
                  label: const Text('Reset'),
                ),
              ),
            ],
          ),
        ),

        if (_loading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(),
          ),
      ],
    );
  }

  // ---------------- TAB 2: DASHBOARD ----------------
  Widget _buildDashboardTab() {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Dashboard', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          StatusPill(status: _status),
          const SizedBox(height: 16),
          if (_simInfo != null)
            InfoCard(title: 'Simulation info', rows: [
              ('Simulation ID', '${_simInfo!['simulation_id'] ?? '–'}'),
              ('Confidence', '${_simInfo!['confidence'] ?? '–'}'),
            ]),
          if (_trajectory != null)
            InfoCard(title: 'Trajectory source localization', rows: [
              ('Predicted latitude', '${_trajectory!['predicted_source']?['latitude'] ?? '–'}'),
              ('Predicted longitude', '${_trajectory!['predicted_source']?['longitude'] ?? '–'}'),
              ('Confidence', '${_trajectory!['predicted_source']?['confidence'] ?? '–'}'),
            ]),
          if (_spectrum != null && _spectrum!.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('EI Mass Spectrum', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 8),
            MiniSpectrumChart(values: _spectrum!),
          ],
          if (_simInfo == null && _trajectory == null)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(
                child: Text('Nessun dato ancora — avvia una simulazione',
                    style: TextStyle(color: Colors.black45)),
              ),
            ),
        ],
      ),
    );
  }

  // ---------------- TAB 3: REPORT ----------------
  Widget _buildReportTab() {
    final hasData = _classification != null || _monitoring != null || _bundle != null;
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Report', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          if (hasData)
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _generatingPdf ? null : _downloadReport,
                    icon: const Icon(Icons.download),
                    label: const Text('Scarica PDF'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _generatingPdf ? null : _shareReport,
                    icon: const Icon(Icons.share),
                    label: const Text('Condividi'),
                  ),
                ),
              ],
            ),
          if (_generatingPdf)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(),
            ),
          const SizedBox(height: 16),
          if (_classification != null)
            InfoCard(title: 'Classificazione sostanza', rows: [
              ('Sostanza prevista', '${_classification!['predicted_class'] ?? '–'}'),
              ('Confidenza', '${_classification!['confidence'] ?? '–'}'),
              ('Sostanza reale (sim.)', '${_classification!['true_compound'] ?? '–'}'),
            ]),
          if (_spectrum != null && _spectrum!.isNotEmpty) ...[
            const SizedBox(height: 8),
            const Text('EI Mass Spectrum', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
            const SizedBox(height: 8),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: MiniSpectrumChart(values: _spectrum!),
              ),
            ),
          ],
          if (_bundle != null)
            InfoCard(title: 'Last forensic bundle', rows: [
              ('Bundle', _bundle!['bundle_id']?.toString() ?? 'presente'),
            ]),
          if (_monitoring != null)
            InfoCard(title: 'Monitoring', rows: [
              for (final entry in _monitoring!.entries)
                (entry.key, entry.value.toString()),
            ]),
          if (_bundle == null && _monitoring == null && _classification == null)
            const Padding(
              padding: EdgeInsets.only(top: 40),
              child: Center(
                child: Text('Nessun report ancora disponibile',
                    style: TextStyle(color: Colors.black45)),
              ),
            ),
        ],
      ),
    );
  }
  bool _generatingPdf = false;

  Future<void> _downloadReport() async {
    setState(() => _generatingPdf = true);
    try {
      final file = await ReportPdfService.generateReport(
        simInfo: _simInfo,
        trajectory: _trajectory,
        classification: _classification,
        monitoring: _monitoring,
        bundle: _bundle,
        spectrum: _spectrum,
      );
      await OpenFilex.open(file.path);
    } catch (e) {
      setState(() => _error = 'Errore generazione PDF: $e');
    } finally {
      setState(() => _generatingPdf = false);
    }
  }

  Future<void> _shareReport() async {
    setState(() => _generatingPdf = true);
    try {
      final file = await ReportPdfService.generateReport(
        simInfo: _simInfo,
        trajectory: _trajectory,
        classification: _classification,
        monitoring: _monitoring,
        bundle: _bundle,
        spectrum: _spectrum,
      );
      await Share.shareXFiles([XFile(file.path)]);
    } catch (e) {
      setState(() => _error = 'Errore condivisione PDF: $e');
    } finally {
      setState(() => _generatingPdf = false);
    }
  }

}