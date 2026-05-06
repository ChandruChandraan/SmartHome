import 'dart:io';
import 'package:flutter/foundation.dart';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:device_preview/device_preview.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'theme/app_theme.dart';
import 'services/mqtt_service.dart';
import 'services/notification_service.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await NotificationService.init();
  runApp(
    DevicePreview(
      enabled:
          !kIsWeb &&
          (Platform.isWindows || Platform.isMacOS || Platform.isLinux),
      builder: (context) => const SmartHomeApp(),
    ),
  );
}

class SmartHomeApp extends StatelessWidget {
  const SmartHomeApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SmartHome',
      debugShowCheckedModeBanner: false,
      locale: DevicePreview.locale(context),
      builder: DevicePreview.appBuilder,
      theme: AppTheme.lightTheme,
      home: const AuthWrapper(),
    );
  }
}

class AuthWrapper extends StatefulWidget {
  const AuthWrapper({super.key});

  @override
  State<AuthWrapper> createState() => _AuthWrapperState();
}

class _AuthWrapperState extends State<AuthWrapper> {
  bool? isLoggedIn;

  @override
  void initState() {
    super.initState();
    _checkLogin();
  }

  void _checkLogin() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      isLoggedIn = prefs.getString('wifi_name') != null;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (isLoggedIn == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    return isLoggedIn! ? const DashboardScreen() : const LoginScreen();
  }
}

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final TextEditingController _wifiNameController = TextEditingController();
  final TextEditingController _passwordController = TextEditingController();
  final MqttService _mqttService = MqttService('login_checker_${DateTime.now().millisecondsSinceEpoch}');
  bool _isObscured = true;
  bool _isLoading = false;

  void _login() async {
    final user = _wifiNameController.text;
    final pass = _passwordController.text;

    if (user.isNotEmpty && pass.isNotEmpty) {
      setState(() => _isLoading = true);
      
      try {
        _mqttService.setUserName(user);
        _mqttService.setPassword(pass);
        
        bool connected = await _mqttService.connect();
        if (!connected) {
          throw Exception('Could not connect to Hub.');
        }

        bool verified = await _mqttService.verifyCredentials(pass);
        
        if (verified) {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString('wifi_name', user);
          await prefs.setString('password', pass);
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(builder: (context) => const DashboardScreen()),
            );
          }
        } else {
          throw Exception('Invalid Hub Credentials.');
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(e.toString().replaceAll('Exception: ', '')),
              backgroundColor: Colors.redAccent,
              behavior: SnackBarBehavior.floating,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Stack(
        children: [
          // Background Gradient Orbs
          Positioned(
            top: -100,
            right: -100,
            child: Container(
              width: 300,
              height: 300,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.03),
              ),
            ),
          ),
          Positioned(
            bottom: -50,
            left: -50,
            child: Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.02),
              ),
            ),
          ),
          SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 32.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const SizedBox(height: 80),
                  Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: Colors.black,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Icon(Icons.hub_rounded,
                        color: Colors.white, size: 32),
                  ),
                  const SizedBox(height: 40),
                  const Text(
                    'SmartHome',
                    style: TextStyle(
                      color: Colors.black,
                      fontSize: 42,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -2,
                      height: 1,
                    ),
                  ),
                  const Text(
                    'Experience the future of living.',
                    style: TextStyle(
                      color: Colors.black38,
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 60),
                  _buildTextField(
                    controller: _wifiNameController,
                    label: 'Hub Username',
                    hint: 'Username set in config portal',
                    icon: Icons.person_outline_rounded,
                  ),
                  const SizedBox(height: 24),
                  _buildTextField(
                    controller: _passwordController,
                    label: 'WiFi Password',
                    hint: 'Your WiFi network password',
                    icon: Icons.wifi_password_rounded,
                    isPassword: true,
                    isObscured: _isObscured,
                    onToggleObscure: () =>
                        setState(() => _isObscured = !_isObscured),
                  ),
                  const SizedBox(height: 48),
                  SizedBox(
                    width: double.infinity,
                    height: 72,
                    child: ElevatedButton(
                      onPressed: _login,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.black,
                        foregroundColor: Colors.white,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                      child: _isLoading
                          ? const SizedBox(
                              width: 24,
                              height: 24,
                              child: CircularProgressIndicator(
                                color: Colors.white,
                                strokeWidth: 3,
                              ),
                            )
                          : const Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'INITIALIZE HUB',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 1.5,
                                  ),
                                ),
                                SizedBox(width: 12),
                                Icon(Icons.arrow_forward_rounded, size: 20),
                              ],
                            ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  // Helper note: aligns with ESP32 config portal setup
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F5F5),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.info_outline_rounded, size: 16, color: Colors.black26),
                        SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Use the username from the SmartHome Config Portal and your WiFi network password.',
                            style: TextStyle(
                              color: Colors.black38,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              height: 1.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  const Center(
                    child: Text(
                      'SECURED · ESP32 SMARTHOME HUB',
                      style: TextStyle(
                        color: Colors.black12,
                        fontSize: 10,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 2,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTextField({
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    bool isPassword = false,
    bool isObscured = false,
    VoidCallback? onToggleObscure,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            label.toUpperCase(),
            style: const TextStyle(
              color: Colors.black26,
              fontSize: 11,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.5,
            ),
          ),
        ),
        Container(
          decoration: BoxDecoration(
            color: const Color(0xFFF8F8F8),
            borderRadius: BorderRadius.circular(22),
          ),
          child: TextField(
            controller: controller,
            obscureText: isPassword && isObscured,
            style: const TextStyle(fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(color: Colors.black12, fontSize: 14),
              prefixIcon: Icon(icon, color: Colors.black26, size: 22),
              suffixIcon: isPassword
                  ? IconButton(
                      icon: Icon(
                        isObscured
                            ? Icons.visibility_off_rounded
                            : Icons.visibility_rounded,
                        color: Colors.black26,
                        size: 20,
                      ),
                      onPressed: onToggleObscure,
                    )
                  : null,
              border: InputBorder.none,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
            ),
          ),
        ),
      ],
    );
  }
}

class SmartDevice {
  final String name;
  final int pin;
  bool isOn;
  final IconData icon;

  SmartDevice({
    required this.name,
    required this.pin,
    this.isOn = false,
    required this.icon,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'pin': pin,
        'icon': icon.codePoint,
      };

  factory SmartDevice.fromJson(Map<String, dynamic> json) => SmartDevice(
        name: json['name'],
        pin: json['pin'],
        icon: IconData(json['icon'], fontFamily: 'MaterialIcons'),
      );
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  final MqttService _mqttService = MqttService(
    'flutter_client_${DateTime.now().millisecondsSinceEpoch}',
  );
  bool isConnected = false;
  bool isDeviceOnline = false;
  StreamSubscription? _mqttSubscription;
  bool _isMqttConnecting = false;

  List<SmartDevice> assignedDevices = [];
  bool isEditMode = false;

  // All possible pins
  final List<int> availablePins = [
    2, 4, 5, 12, 13, 14, 15, 16, 17, 18, 19, 21, 22, 23, 25, 26, 27, 32, 33
  ];

  Timer? _heartbeatTimer;
  String? userName;

  @override
  void initState() {
    super.initState();
    _loadDeviceStates();
    _initMqtt();
  }

  Future<void> _loadDeviceStates() async {
    final prefs = await SharedPreferences.getInstance();
    final String? devicesJson = prefs.getString('assigned_devices');

    setState(() {
      userName = prefs.getString('wifi_name');
      if (devicesJson != null) {
        final List<dynamic> decoded = jsonDecode(devicesJson);
        assignedDevices =
            decoded.map((item) => SmartDevice.fromJson(item)).toList();
      }

      // Load ON/OFF states
      for (var device in assignedDevices) {
        device.isOn = prefs.getBool('pin_${device.pin}') ?? false;
      }
    });
  }

  Future<void> _saveAssignedDevices() async {
    final prefs = await SharedPreferences.getInstance();
    final String encoded =
        jsonEncode(assignedDevices.map((d) => d.toJson()).toList());
    await prefs.setString('assigned_devices', encoded);
  }

  Future<void> _savePinState(int pin, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('pin_$pin', value);
  }

  void _startWatchdog() {
    _heartbeatTimer?.cancel();
    // ESP32 publishes heartbeat every 5 s → allow 3 missed beats (15 s)
    _heartbeatTimer = Timer(const Duration(seconds: 15), () {
      if (mounted) {
        setState(() => isDeviceOnline = false);
        NotificationService.showNotification(
          title: 'Device Offline',
          body: 'Your SmartHub has not responded in 15 seconds.',
        );
      }
    });
  }

  @override
  void dispose() {
    _heartbeatTimer?.cancel();
    _mqttSubscription?.cancel();
    _mqttService.dispose();
    super.dispose();
  }

  Future<void> _initMqtt() async {
    if (_isMqttConnecting) return;
    _isMqttConnecting = true;

    final prefs = await SharedPreferences.getInstance();
    final String currentUserName = prefs.getString('wifi_name') ?? 'chandru';
    final String currentPassword = prefs.getString('password') ?? 'password';
    _mqttService.setUserName(currentUserName);
    _mqttService.setPassword(currentPassword);

    // Cancel any existing stream subscription before reconnecting
    await _mqttSubscription?.cancel();
    _mqttSubscription = null;

    final connected = await _mqttService.connect(
      onConnected: () {
        if (!mounted) return;
        setState(() => isConnected = true);

        // Subscribe to the single message stream ONCE
        _mqttSubscription = _mqttService.messageStream.listen((data) {
          if (!mounted) return;
          final topic = data['topic']!;
          final message = data['message']!;

          // ─── Status heartbeat / LWT offline ───
          if (topic == _mqttService.statusTopic) {
            final normalized = message.trim().toLowerCase();
            final online = normalized == 'online';
            setState(() => isDeviceOnline = online);
            if (online) {
              _startWatchdog(); // reset 15 s watchdog on every heartbeat
            } else {
              // 'offline' = ESP32 LWT or graceful shutdown
              _heartbeatTimer?.cancel();
            }
            return;
          }

          // ─── Pin feedback from ESP32: home/<user>/pin/<pin> (no /set) ───
          // The ESP32 echoes back the state after executing the command.
          if (topic.startsWith(_mqttService.pinTopicPrefix) &&
              !topic.endsWith('/set')) {
            final pinStr = topic.replaceFirst(_mqttService.pinTopicPrefix, '');
            final pin = int.tryParse(pinStr);
            if (pin != null) {
              final idx = assignedDevices.indexWhere((d) => d.pin == pin);
              if (idx != -1) {
                final newState = (message.trim().toUpperCase() == 'ON');
                if (assignedDevices[idx].isOn != newState) {
                  setState(() => assignedDevices[idx].isOn = newState);
                  _savePinState(pin, newState);
                }
              }
            }
          }
        });
      },
      onDisconnected: () {
        if (!mounted) return;
        setState(() {
          isConnected = false;
          isDeviceOnline = false;
        });
        _heartbeatTimer?.cancel();
        _isMqttConnecting = false;
        Future.delayed(const Duration(seconds: 5), () {
          if (mounted) _initMqtt();
        });
      },
    );

    _isMqttConnecting = false;
    if (!connected && mounted) {
      Future.delayed(const Duration(seconds: 5), () {
        if (mounted) _initMqtt();
      });
    }
  }

  void _toggleDevice(SmartDevice device) {
    if (isEditMode) return;

    final index = assignedDevices.indexWhere((d) => d.pin == device.pin);
    if (index == -1) return;

    final newState = !assignedDevices[index].isOn;
    setState(() => assignedDevices[index].isOn = newState);
    _savePinState(device.pin, newState);
    _mqttService.setPinState(device.pin, newState);
  }

  void _addDevice() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (context) => _AddDeviceSheet(
        availablePins: availablePins,
        alreadyAssigned: assignedDevices.map((d) => d.pin).toList(),
        onAdded: (name, pin, icon) {
          setState(() {
            assignedDevices.add(SmartDevice(name: name, pin: pin, icon: icon));
          });
          _saveAssignedDevices();
          _mqttService.setPinState(pin, false); // Sync new pin
        },
      ),
    );
  }

  void _removeDevice(int pin) {
    setState(() {
      assignedDevices.removeWhere((d) => d.pin == pin);
    });
    _saveAssignedDevices();
  }

  void _logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('wifi_name');
    await prefs.remove('password');
    if (mounted) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (context) => const LoginScreen()),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF9F9F9),
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    onPressed: () => setState(() => isEditMode = !isEditMode),
                    icon: Icon(
                      isEditMode ? Icons.done_all_rounded : Icons.edit_note_rounded,
                      color: isEditMode ? Colors.green : Colors.black26,
                    ),
                  ),
                  _buildHeader(),
                  IconButton(
                    onPressed: _logout,
                    icon:
                        const Icon(Icons.logout_rounded, color: Colors.black26),
                  ),
                ],
              ),
            ),
            Expanded(
              child: assignedDevices.isEmpty
                  ? _buildEmptyState()
                  : GridView.builder(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      gridDelegate:
                          const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 2,
                        crossAxisSpacing: 16,
                        mainAxisSpacing: 16,
                        childAspectRatio: 1,
                      ),
                      itemCount: assignedDevices.length + 1,
                      itemBuilder: (context, index) {
                        if (index == assignedDevices.length) {
                          return _buildAddButton();
                        }
                        return _buildDeviceCard(assignedDevices[index]);
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Column(
      children: [
        Text(
          userName?.toUpperCase() ?? 'SMART HUB',
          style: const TextStyle(
            color: Colors.black,
            fontSize: 10,
            fontWeight: FontWeight.w900,
            letterSpacing: 4,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05), blurRadius: 10),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  color: isDeviceOnline ? Colors.green : Colors.red,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isDeviceOnline ? 'ONLINE' : 'OFFLINE',
                style: TextStyle(
                  color: isDeviceOnline ? Colors.green : Colors.red,
                  fontSize: 8,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.add_home_work_outlined, size: 64, color: Colors.black12),
          const SizedBox(height: 16),
          Text(
            'No devices assigned',
            style: TextStyle(
                color: Colors.black26, fontSize: 16, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 24),
          ElevatedButton.icon(
            onPressed: _addDevice,
            icon: Icon(Icons.add, color: Colors.white),
            label: Text('ASSIGN PIN', style: TextStyle(color: Colors.white)),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.black,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(20)),
              padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAddButton() {
    return GestureDetector(
      key: const ValueKey('add_button'),
      onTap: _addDevice,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.black12, width: 1, style: BorderStyle.none),
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.02), blurRadius: 20),
          ],
        ),
        child: Center(
          child: Icon(Icons.add_rounded, size: 32, color: Colors.black26),
        ),
      ),
    );
  }

  Widget _buildDeviceCard(SmartDevice device) {
    return GestureDetector(
      key: ValueKey(device.pin),
      onTap: () => _toggleDevice(device),
      onLongPress: () => _showDeviceOptions(device),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        decoration: BoxDecoration(
          color: device.isOn ? Colors.black : Colors.white,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: device.isOn
                  ? Colors.black.withValues(alpha: 0.2)
                  : Colors.black.withValues(alpha: 0.02),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(
                  device.icon,
                  size: 32,
                  color: device.isOn ? Colors.white : Colors.black,
                ),
                if (isEditMode)
                  GestureDetector(
                    onTap: () => _removeDevice(device.pin),
                    child: Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: Colors.redAccent.withValues(alpha: 0.2),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.close_rounded,
                        size: 16,
                        color: Colors.redAccent,
                      ),
                    ),
                  )
                else
                  Text(
                    'GP${device.pin}',
                    style: TextStyle(
                      color: device.isOn ? Colors.white38 : Colors.black12,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
              ],
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name,
                  style: TextStyle(
                    color: device.isOn ? Colors.white : Colors.black,
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  device.isOn ? 'ON' : 'OFF',
                  style: TextStyle(
                    color: device.isOn ? Colors.white60 : Colors.black38,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  void _showDeviceOptions(SmartDevice device) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(30))),
      builder: (context) => Container(
        padding: EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Device Options', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 24),
            ListTile(
              leading: Icon(Icons.delete_outline, color: Colors.red),
              title: Text('Remove Device', style: TextStyle(color: Colors.red)),
              onTap: () {
                _removeDevice(device.pin);
                Navigator.pop(context);
              },
            ),
            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }
}

class _AddDeviceSheet extends StatefulWidget {
  final List<int> availablePins;
  final List<int> alreadyAssigned;
  final Function(String, int, IconData) onAdded;

  const _AddDeviceSheet({
    required this.availablePins,
    required this.alreadyAssigned,
    required this.onAdded,
  });

  @override
  State<_AddDeviceSheet> createState() => _AddDeviceSheetState();
}

class _AddDeviceSheetState extends State<_AddDeviceSheet> {
  final TextEditingController _nameController = TextEditingController();
  int? selectedPin;
  IconData selectedIcon = Icons.lightbulb_outline;

  final List<IconData> icons = [
    Icons.lightbulb_outline,
    Icons.power_settings_new,
    Icons.air,
    Icons.tv,
    Icons.security,
    Icons.kitchen,
    Icons.toys,
    Icons.router,
  ];

  @override
  Widget build(BuildContext context) {
    final List<int> usablePins = widget.availablePins
        .where((p) => !widget.alreadyAssigned.contains(p))
        .toList();

    return Container(
      padding: EdgeInsets.only(
        top: 32,
        left: 32,
        right: 32,
        bottom: MediaQuery.of(context).viewInsets.bottom + 32,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(40)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Assign New Pin',
              style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
          const SizedBox(height: 24),
          TextField(
            controller: _nameController,
            decoration: InputDecoration(
              labelText: 'Device Name',
              filled: true,
              fillColor: Color(0xFFF5F5F5),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(20),
                  borderSide: BorderSide.none),
            ),
          ),
          const SizedBox(height: 24),
          Text('Select Pin',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black54)),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: usablePins.map((pin) {
              final isSelected = selectedPin == pin;
              return ChoiceChip(
                label: Text('GP$pin'),
                selected: isSelected,
                onSelected: (val) => setState(() => selectedPin = val ? pin : null),
                selectedColor: Colors.black,
                labelStyle: TextStyle(color: isSelected ? Colors.white : Colors.black),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              );
            }).toList(),
          ),
          const SizedBox(height: 24),
          Text('Select Icon',
              style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black54)),
          const SizedBox(height: 12),
          SizedBox(
            height: 50,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              itemCount: icons.length,
              itemBuilder: (context, index) {
                final icon = icons[index];
                final isSelected = selectedIcon == icon;
                return GestureDetector(
                  onTap: () => setState(() => selectedIcon = icon),
                  child: Container(
                    margin: EdgeInsets.only(right: 12),
                    padding: EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.black : Color(0xFFF5F5F5),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(icon, color: isSelected ? Colors.white : Colors.black54),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 40),
          SizedBox(
            width: double.infinity,
            height: 64,
            child: ElevatedButton(
              onPressed: () {
                if (_nameController.text.isNotEmpty && selectedPin != null) {
                  widget.onAdded(_nameController.text, selectedPin!, selectedIcon);
                  Navigator.pop(context);
                }
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.black,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
              ),
              child: Text('ADD TO DASHBOARD',
                  style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}
