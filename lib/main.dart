import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _supabaseUrl = String.fromEnvironment('SUPABASE_URL');
const _supabasePublishableKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (_supabaseUrl.isEmpty || _supabasePublishableKey.isEmpty) {
    runApp(const SetupRequiredApp());
    return;
  }
  await Supabase.initialize(url: _supabaseUrl, publishableKey: _supabasePublishableKey);
  runApp(const RegistrationApp());
}

class SetupRequiredApp extends StatelessWidget {
  const SetupRequiredApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
        home: const Scaffold(
          body: Center(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'Supabase is not configured. Follow the setup steps in README.md, then rebuild with the SUPABASE_URL and SUPABASE_PUBLISHABLE_KEY dart defines.',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}

final _supabase = Supabase.instance.client;

class GeoPoint {
  const GeoPoint(this.lat, this.lng);
  final double lat;
  final double lng;
}

class Registration {
  const Registration({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.latitude,
    required this.longitude,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final double latitude;
  final double longitude;
  final DateTime createdAt;

  factory Registration.fromMap(Map<String, dynamic> row) => Registration(
        id: row['id'] as String,
        name: row['name'] as String,
        phone: row['phone'] as String,
        email: row['email'] as String,
        latitude: (row['latitude'] as num).toDouble(),
        longitude: (row['longitude'] as num).toDouble(),
        createdAt: DateTime.parse(row['created_at'] as String).toLocal(),
      );
}

class PolygonGeofence {
  const PolygonGeofence(this.vertices);
  final List<GeoPoint> vertices;
  bool get isValid => vertices.length >= 3;

  bool contains(GeoPoint point) {
    if (!isValid) return false;
    var inside = false;
    var j = vertices.length - 1;
    for (var i = 0; i < vertices.length; i++) {
      final a = vertices[i];
      final b = vertices[j];
      final crosses = (a.lng > point.lng) != (b.lng > point.lng) &&
          point.lat < (b.lat - a.lat) * (point.lng - a.lng) / (b.lng - a.lng) + a.lat;
      if (crosses) inside = !inside;
      j = i;
    }
    return inside;
  }
}

enum MapMode { drawFence, placeLocation }

class RegistrationApp extends StatelessWidget {
  const RegistrationApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Geofence Registration',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(colorSchemeSeed: Colors.indigo, useMaterial3: true),
        home: const RegistrationHome(),
      );
}

class RegistrationHome extends StatefulWidget {
  const RegistrationHome({super.key});

  @override
  State<RegistrationHome> createState() => _RegistrationHomeState();
}

class _RegistrationHomeState extends State<RegistrationHome> {
  static const minLat = 17.4380;
  static const maxLat = 17.4490;
  static const minLng = 78.3710;
  static const maxLng = 78.3840;

  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _fence = <GeoPoint>[
    const GeoPoint(17.4460, 78.3745),
    const GeoPoint(17.4460, 78.3805),
    const GeoPoint(17.4410, 78.3775),
  ];

  MapMode _mode = MapMode.drawFence;
  GeoPoint? _userLocation;
  int _tab = 0;
  bool _saving = false;
  bool _loading = false;
  String? _loadError;
  List<Registration> _registrations = const [];

  @override
  void initState() {
    super.initState();
    _loadRegistrations();
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    super.dispose();
  }

  Future<void> _ensureSession() async {
    if (_supabase.auth.currentUser == null) {
      await _supabase.auth.signInAnonymously();
    }
  }

  Future<void> _loadRegistrations() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      await _ensureSession();
      final rows = await _supabase
          .from('geofence_registrations')
          .select('id, name, phone, email, latitude, longitude, created_at')
          .order('created_at', ascending: false);
      if (!mounted) return;
      setState(() => _registrations = rows.map((row) => Registration.fromMap(row)).toList());
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadError = _friendlyError(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String _friendlyError(Object error) {
    final message = error.toString();
    if (message.contains('registrations') || message.contains('permission')) {
      return 'Could not load saved records. Apply the Supabase SQL migration and check your project settings.';
    }
    if (message.toLowerCase().contains('anonymous')) {
      return 'Enable anonymous sign-ins in Supabase Authentication settings, then retry.';
    }
    return 'Could not connect to Supabase. Check your connection and project configuration.';
  }

  GeoPoint _offsetToGeo(Offset point, Size size) => GeoPoint(
        maxLat - (point.dy / size.height).clamp(0.0, 1.0) * (maxLat - minLat),
        minLng + (point.dx / size.width).clamp(0.0, 1.0) * (maxLng - minLng),
      );

  Offset _geoToOffset(GeoPoint point, Size size) => Offset(
        (point.lng - minLng) / (maxLng - minLng) * size.width,
        (maxLat - point.lat) / (maxLat - minLat) * size.height,
      );

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    if (!_formKey.currentState!.validate()) return;
    final location = _userLocation;
    final geofence = PolygonGeofence(_fence);
    if (!geofence.isValid) {
      _showMessage('Draw a geofence with at least 3 points.');
      return;
    }
    if (location == null) {
      _showMessage('Select a user location on the map first.');
      return;
    }
    if (!geofence.contains(location)) {
      _showMessage('This location is outside the geofence, so it was not saved.');
      return;
    }

    setState(() => _saving = true);
    try {
      await _ensureSession();
      await _supabase.from('geofence_registrations').insert({
        'user_id': _supabase.auth.currentUser!.id,
        'name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'email': _email.text.trim(),
        'latitude': location.lat,
        'longitude': location.lng,
      });
      _name.clear();
      _phone.clear();
      _email.clear();
      setState(() {
        _userLocation = null;
        _tab = 1;
      });
      await _loadRegistrations();
      if (mounted) _showMessage('Registration saved.');
    } catch (error) {
      if (mounted) _showMessage(_friendlyError(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _showMessage(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: Text(_tab == 0 ? 'Geofence Registration' : 'Saved registrations')),
        body: SafeArea(
          child: _tab == 0 ? _buildForm() : _buildSaved(),
        ),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (value) => setState(() => _tab = value),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.add_location_alt_outlined), label: 'Register'),
            NavigationDestination(icon: Icon(Icons.table_rows_outlined), label: 'Saved'),
          ],
        ),
      );

  Widget _buildForm() => Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            _textField(_name, 'Name', Icons.person_outline,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Name is required' : null),
            const SizedBox(height: 12),
            _textField(_phone, 'Phone number', Icons.phone_outlined,
                keyboardType: TextInputType.phone,
                validator: (v) => (v ?? '').replaceAll(RegExp(r'\D'), '').length < 10
                    ? 'Enter a valid phone number'
                    : null),
            const SizedBox(height: 12),
            _textField(_email, 'Email address', Icons.mail_outline,
                keyboardType: TextInputType.emailAddress,
                validator: (v) => !RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch((v ?? '').trim())
                    ? 'Enter a valid email address'
                    : null),
            const SizedBox(height: 18),
            SegmentedButton<MapMode>(
              segments: const [
                ButtonSegment(value: MapMode.drawFence, icon: Icon(Icons.polyline), label: Text('Draw zone')),
                ButtonSegment(value: MapMode.placeLocation, icon: Icon(Icons.place_outlined), label: Text('Set location')),
              ],
              selected: {_mode},
              onSelectionChanged: (value) => setState(() => _mode = value.first),
            ),
            const SizedBox(height: 10),
            _buildMap(),
            const SizedBox(height: 8),
            Row(children: [
              TextButton.icon(
                onPressed: _fence.isEmpty ? null : () => setState(() => _fence.removeLast()),
                icon: const Icon(Icons.undo), label: const Text('Undo point'),
              ),
              TextButton.icon(
                onPressed: _fence.isEmpty ? null : () => setState(() => _fence.clear()),
                icon: const Icon(Icons.delete_outline), label: const Text('Clear zone'),
              ),
              const Spacer(),
              Text(_userLocation == null ? 'Location not set' : 'Location set'),
            ]),
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: _saving
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.save_outlined),
              label: Text(_saving ? 'Saving…' : 'Save registration'),
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 15)),
            ),
          ],
        ),
      );

  Widget _textField(TextEditingController controller, String label, IconData icon,
          {TextInputType? keyboardType, String? Function(String?)? validator}) =>
      TextFormField(
        controller: controller,
        keyboardType: keyboardType,
        validator: validator,
        decoration: InputDecoration(labelText: label, prefixIcon: Icon(icon), border: const OutlineInputBorder()),
      );

  Widget _buildMap() => SizedBox(
        height: 290,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: LayoutBuilder(builder: (context, constraints) {
            final size = Size(constraints.maxWidth, constraints.maxHeight);
            final userPoint = _userLocation == null ? null : _geoToOffset(_userLocation!, size);
            final isInside = _userLocation != null && PolygonGeofence(_fence).contains(_userLocation!);
            return GestureDetector(
              onTapDown: (event) {
                final point = _offsetToGeo(event.localPosition, size);
                setState(() {
                  if (_mode == MapMode.drawFence) {
                    _fence.add(point);
                  } else {
                    _userLocation = point;
                  }
                });
              },
              child: CustomPaint(
                size: size,
                painter: _GeofencePainter(
                  fencePoints: _fence.map((point) => _geoToOffset(point, size)).toList(),
                  userPoint: userPoint,
                  isInside: isInside,
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    margin: const EdgeInsets.all(9),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(color: Colors.white.withValues(alpha: .92), borderRadius: BorderRadius.circular(8)),
                    child: Text(_mode == MapMode.drawFence
                        ? 'Tap to add zone corners'
                        : 'Tap once to place the user location'),
                  ),
                ),
              ),
            );
          }),
        ),
      );

  Widget _buildSaved() {
    if (_loading && _registrations.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_loadError != null && _registrations.isEmpty) {
      return Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_outlined, size: 42),
          const SizedBox(height: 12),
          Text(_loadError!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: _loadRegistrations, icon: const Icon(Icons.refresh), label: const Text('Retry')),
        ]),
      ));
    }
    if (_registrations.isEmpty) {
      return RefreshIndicator(
        onRefresh: _loadRegistrations,
        child: ListView(children: const [SizedBox(height: 180), Center(child: Icon(Icons.inbox_outlined, size: 48)), Center(child: Padding(padding: EdgeInsets.all(12), child: Text('No saved registrations yet.'))) ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _loadRegistrations,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _registrations.length,
        separatorBuilder: (_, __) => const SizedBox(height: 10),
        itemBuilder: (context, index) {
          final item = _registrations[index];
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(item.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                  const Chip(avatar: Icon(Icons.verified_outlined, size: 17), label: Text('In zone')),
                ]),
                const Divider(height: 20),
                _detailLine(Icons.phone_outlined, item.phone),
                _detailLine(Icons.email_outlined, item.email),
                _detailLine(Icons.location_on_outlined, '${item.latitude.toStringAsFixed(6)}, ${item.longitude.toStringAsFixed(6)}'),
                _detailLine(Icons.schedule, _formatDate(item.createdAt)),
              ]),
            ),
          );
        },
      ),
    );
  }

  Widget _detailLine(IconData icon, String value) => Padding(
        padding: const EdgeInsets.only(bottom: 7),
        child: Row(children: [Icon(icon, size: 18, color: Colors.blueGrey), const SizedBox(width: 9), Expanded(child: Text(value))]),
      );

  String _formatDate(DateTime date) =>
      '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}  ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
}

class _GeofencePainter extends CustomPainter {
  const _GeofencePainter({required this.fencePoints, required this.userPoint, required this.isInside});
  final List<Offset> fencePoints;
  final Offset? userPoint;
  final bool isInside;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xffeff3f6));
    final road = Paint()..color = Colors.white..strokeWidth = 5;
    for (var i = 1; i < 6; i++) {
      final x = size.width * i / 6;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), road);
    }
    for (var i = 1; i < 5; i++) {
      final y = size.height * i / 5;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), road);
    }
    if (fencePoints.isNotEmpty) {
      final path = Path()..moveTo(fencePoints.first.dx, fencePoints.first.dy);
      for (final point in fencePoints.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      if (fencePoints.length >= 3) {
        path.close();
        canvas.drawPath(path, Paint()..color = Colors.indigo.withValues(alpha: .18));
      }
      canvas.drawPath(path, Paint()..color = Colors.indigo..strokeWidth = 2.5..style = PaintingStyle.stroke);
      for (final point in fencePoints) {
        canvas.drawCircle(point, 6, Paint()..color = Colors.indigo);
        canvas.drawCircle(point, 3, Paint()..color = Colors.white);
      }
    }
    // The map starts without a user marker; draw it only after an explicit tap in Set location mode.
    if (userPoint != null) {
      final color = isInside ? Colors.green.shade700 : Colors.red.shade700;
      canvas.drawCircle(userPoint!, 14, Paint()..color = color.withValues(alpha: .22));
      canvas.drawCircle(userPoint!, 7, Paint()..color = color);
      canvas.drawCircle(userPoint!, 7, Paint()..color = Colors.white..strokeWidth = 2..style = PaintingStyle.stroke);
    }
  }

  @override
  bool shouldRepaint(covariant _GeofencePainter oldDelegate) => true;
}
