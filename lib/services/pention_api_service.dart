import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

class PentionApiService {
  final String baseUrl; // es. "http://10.0.2.2:8005"
  final String wsUrl;   // es. "ws://10.0.2.2:8005/ws"

  WebSocketChannel? _channel;
  final StreamController<Map<String, dynamic>> _wsController =
  StreamController<Map<String, dynamic>>.broadcast();

  PentionApiService({required this.baseUrl, required this.wsUrl});

  Stream<Map<String, dynamic>> get wsStream => _wsController.stream;


  Future<List<Map<String, dynamic>>> searchCity(String query) async {
    if (query.trim().isEmpty) return [];
    final uri = Uri.parse(
      'https://nominatim.openstreetmap.org/search'
          '?q=${Uri.encodeComponent(query)}&format=json&limit=5',
    );
    final res = await http.get(
      uri,
      headers: {'User-Agent': 'PentionMobileApp/1.0'},
    );
    if (res.statusCode != 200) return [];
    final list = jsonDecode(res.body) as List;
    return list.map((e) => e as Map<String, dynamic>).toList();
  }
  // ---------- REST ----------

  Future<Map<String, dynamic>> getMapConfig() async {
    final res = await http.get(Uri.parse('$baseUrl/api/map_config'));
    _checkOk(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> getStatus() async {
    final res = await http.get(Uri.parse('$baseUrl/api/status'));
    _checkOk(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> startSimulation({
    double? vanLat,
    double? vanLon,
    double? sourceLat,
    double? sourceLon,
  }) async {
    return _postSim('/api/start_simulation', vanLat, vanLon, sourceLat, sourceLon);
  }

  Future<Map<String, dynamic>> startSimulationNear({
    double? vanLat,
    double? vanLon,
    double? sourceLat,
    double? sourceLon,
  }) async {
    return _postSim('/api/start_simulation_near', vanLat, vanLon, sourceLat, sourceLon);
  }

  Future<Map<String, dynamic>> _postSim(
      String path,
      double? vanLat,
      double? vanLon,
      double? sourceLat,
      double? sourceLon,
      ) async {
    final body = <String, dynamic>{
      if (vanLat != null) 'van_lat': vanLat,
      if (vanLon != null) 'van_lon': vanLon,
      if (sourceLat != null) 'source_lat': sourceLat,
      if (sourceLon != null) 'source_lon': sourceLon,
    };
    final res = await http.post(
      Uri.parse('$baseUrl$path'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    _checkOk(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> reset() async {
    final res = await http.post(Uri.parse('$baseUrl/api/reset'));
    _checkOk(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> dfsExploration() async {
    final res = await http.post(Uri.parse('$baseUrl/api/dfs_exploration'));
    _checkOk(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  Future<Map<String, dynamic>> egoGraphExploration() async {
    final res = await http.post(Uri.parse('$baseUrl/api/ego_graph_drf_exploration'));
    _checkOk(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  /// payload deve rispettare lo schema TrajectoryRequest del backend
  Future<Map<String, dynamic>> inferTrajectory(Map<String, dynamic> payload) async {
    final res = await http.post(
      Uri.parse('$baseUrl/trajectory/infer'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(payload),
    );
    _checkOk(res);
    return jsonDecode(res.body) as Map<String, dynamic>;
  }

  void _checkOk(http.Response res) {
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('HTTP ${res.statusCode}: ${res.body}');
    }
  }

  // ---------- WebSocket ----------

  void connectWebSocket() {
    _channel = WebSocketChannel.connect(Uri.parse(wsUrl));
    _channel!.stream.listen(
          (message) {
        try {
          final decoded = jsonDecode(message as String) as Map<String, dynamic>;
          _wsController.add(decoded);
        } catch (_) {
          // messaggio non JSON, ignora o logga
        }
      },
      onError: (err) => _wsController.addError(err),
      onDone: () => print('WebSocket chiuso'),
    );
  }

  void disconnectWebSocket() {
    _channel?.sink.close();
  }

  void dispose() {
    disconnectWebSocket();
    _wsController.close();
  }
}