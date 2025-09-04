import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../services/api_client.dart';
import '../services/auth_storage.dart';

class TrackerPage extends StatefulWidget {
  static const routeName = '/tracker';
  const TrackerPage({Key? key}) : super(key: key);

  @override
  State<TrackerPage> createState() => _TrackerPageState();
}

class _TrackerPageState extends State<TrackerPage> {
  static const kPrimary = Color(0xFF3A7AFE);

  final TextEditingController _vehicleIdCtrl = TextEditingController();
  StreamSubscription<Position>? _sub;

  bool _tracking = false;
  bool _sending = false;
  String _status = 'Idle';
  DateTime? _lastSentAt;
  Position? _prevForBearing;

  // ↓↓↓  Make it feel “real-time”
  DateTime _lastThrottle = DateTime.fromMillisecondsSinceEpoch(0);
  final Duration _minInterval = const Duration(milliseconds: 250); // was 1s

  @override
  void dispose() {
    _sub?.cancel();
    _vehicleIdCtrl.dispose();
    super.dispose();
  }

  Future<bool> _ensurePermissionAndService() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      _snack('Please enable Location Services (GPS).');
      return false;
    }

    LocationPermission perm = await Geolocator.checkPermission();
    if (perm == LocationPermission.denied) {
      perm = await Geolocator.requestPermission();
    }
    if (perm == LocationPermission.denied) {
      _snack('Location permission denied.');
      return false;
    }
    if (perm == LocationPermission.deniedForever) {
      _snack('Location permission permanently denied. Enable in Settings.');
      return false;
    }
    return true;
  }

  void _startTracking() async {
    final idText = _vehicleIdCtrl.text.trim();
    final vehicleId = int.tryParse(idText);
    if (vehicleId == null || vehicleId <= 0) {
      _snack('Enter a valid numeric Vehicle ID.');
      return;
    }

    final ok = await _ensurePermissionAndService();
    if (!ok) return;

    setState(() {
      _tracking = true;
      _status = 'Starting...';
      _lastSentAt = null;
      _prevForBearing = null;
      _lastThrottle = DateTime.fromMillisecondsSinceEpoch(0);
    });

    // Request very frequent fixes
    final LocationSettings locSettings = Platform.isAndroid
        ? AndroidSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      intervalDuration: const Duration(milliseconds: 250),
      // forceLocationManager: true, // uncomment only if needed on old devices
    )
        : AppleSettings(
      accuracy: LocationAccuracy.bestForNavigation,
      distanceFilter: 0,
      activityType: ActivityType.automotiveNavigation,
      pauseLocationUpdatesAutomatically: false,
      allowBackgroundLocationUpdates: false, // demo: foreground only
    );

    _sub?.cancel();
    _sub = Geolocator.getPositionStream(locationSettings: locSettings).listen(
          (pos) async {
        if (!_tracking) return;

        final now = DateTime.now();
        if (now.difference(_lastThrottle) < _minInterval) return;
        _lastThrottle = now;

        await _sendUpdate(vehicleId, pos);
      },
      onError: (e) {
        _snack('Location stream error: $e');
        setState(() => _status = 'Error: $e');
      },
      cancelOnError: false,
    );

    setState(() => _status = 'Tracking...');
  }

  Future<void> _sendUpdate(int vehicleId, Position p) async {
    if (_sending) return;
    _sending = true;

    try {
      // Heading (bearing)
      double heading = p.heading;
      if (!heading.isFinite || heading < 0) {
        if (_prevForBearing != null) {
          heading = _bearing(
            _prevForBearing!.latitude,
            _prevForBearing!.longitude,
            p.latitude,
            p.longitude,
          );
        } else {
          heading = 0.0;
        }
      }

      // Speed (m/s)
      double speed = p.speed;
      if (!speed.isFinite || speed <= 0) {
        final DateTime? prevTs = _prevForBearing?.timestamp;
        final DateTime? currTs = p.timestamp;
        if (_prevForBearing != null && prevTs != null && currTs != null) {
          final double dt = currTs.difference(prevTs).inMilliseconds / 1000.0;
          if (dt > 0) {
            final meters = Geolocator.distanceBetween(
              _prevForBearing!.latitude,
              _prevForBearing!.longitude,
              p.latitude,
              p.longitude,
            );
            speed = meters / dt;
          } else {
            speed = 0.0;
          }
        } else {
          speed = 0.0;
        }
      }

      _prevForBearing = p;

      final payload = {
        "vehicleId": vehicleId,
        "latitude": p.latitude,
        "longitude": p.longitude,
        "speed": double.parse(speed.toStringAsFixed(2)),
        "heading": double.parse(heading.toStringAsFixed(2)),
        "accuracy": double.parse((p.accuracy).toStringAsFixed(2)),
        "timestamp": DateTime.now().toUtc().toIso8601String(),
      };

      final token = await AuthStorage.getToken();
      final options = Options(
        headers: token != null ? {'Authorization': 'Bearer $token'} : null,
        sendTimeout: const Duration(seconds: 5),
        receiveTimeout: const Duration(seconds: 5),
      );

      await ApiClient.I.dio.put('/vehicle/location/location',
          data: payload, options: options);

      if (mounted) {
        setState(() {
          _lastSentAt = DateTime.now();
          _status =
          'Sent  lat:${p.latitude.toStringAsFixed(5)}  lon:${p.longitude.toStringAsFixed(5)}  spd:${speed.toStringAsFixed(2)}m/s  head:${heading.toStringAsFixed(0)}°';
        });
      }
    } on DioException catch (e) {
      final msg = e.response?.data is Map && e.response?.data['message'] != null
          ? e.response?.data['message'].toString()
          : (e.message ?? 'Send failed');
      _snack(msg!);
      if (mounted) setState(() => _status = 'Error: $msg');
    } catch (e) {
      _snack('Send error: $e');
      if (mounted) setState(() => _status = 'Error: $e');
    } finally {
      _sending = false;
    }
  }

  void _stopTracking() {
    _sub?.cancel();
    _sub = null;
    setState(() {
      _tracking = false;
      _status = 'Stopped';
    });
  }

  // ------------ helpers -------------
  void _snack(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  double _bearing(double lat1, double lon1, double lat2, double lon2) {
    final double phi1 = _deg2rad(lat1);
    final double phi2 = _deg2rad(lat2);
    final double dLambda = _deg2rad(lon2 - lon1);

    final double y = math.sin(dLambda) * math.cos(phi2);
    final double x = math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLambda);

    final double theta = math.atan2(y, x);
    final double deg = (_rad2deg(theta) + 360.0) % 360.0;
    return deg;
  }

  double _deg2rad(double d) => d * math.pi / 180.0;
  double _rad2deg(double r) => r * 180.0 / math.pi;

  // ------------- UI -----------------
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final spacing = const SizedBox(height: 14);

    return Scaffold(
      appBar: AppBar(title: const Text('Tracker')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Vehicle ID', style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            TextField(
              controller: _vehicleIdCtrl,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                hintText: 'e.g. 123',
                filled: true,
                fillColor: const Color(0xFFF2F4F7),
                contentPadding:
                const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade300),
                ),
                focusedBorder: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(12)),
                  borderSide: BorderSide(color: kPrimary, width: 1.4),
                ),
              ),
            ),
            spacing,
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: _tracking ? null : _startTracking,
                    style: ButtonStyle(
                      backgroundColor:
                      MaterialStateProperty.all(Colors.green),
                      foregroundColor:
                      MaterialStateProperty.all(Colors.white),
                      padding: MaterialStateProperty.all(
                        const EdgeInsets.symmetric(vertical: 14),
                      ),
                      shape: MaterialStateProperty.all(
                        RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    child: const Text('Start'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: _tracking ? _stopTracking : null,
                    style: ButtonStyle(
                      backgroundColor: MaterialStateProperty.all(Colors.red),
                      foregroundColor:
                      MaterialStateProperty.all(Colors.white),
                      padding: MaterialStateProperty.all(
                        const EdgeInsets.symmetric(vertical: 14),
                      ),
                      shape: MaterialStateProperty.all(
                        RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                    child: const Text('Stop'),
                  ),
                ),
              ],
            ),
            spacing,
            const Divider(),
            const SizedBox(height: 8),
            Text(
              'Status',
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(_status, style: const TextStyle(color: Colors.black87)),
            const SizedBox(height: 6),
            if (_lastSentAt != null)
              Text(
                'Last sent: ${_lastSentAt!.toLocal()}',
                style: const TextStyle(color: Colors.black54, fontSize: 12),
              ),
          ],
        ),
      ),
    );
  }
}

