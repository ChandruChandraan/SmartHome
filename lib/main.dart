import 'dart:io';
import 'package:flutter/foundation.dart';
import 'dart:async';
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
    if (isLoggedIn == null)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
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

  void _login() async {
    if (_wifiNameController.text.isNotEmpty &&
        _passwordController.text.isNotEmpty) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('wifi_name', _wifiNameController.text);
      await prefs.setString('password', _passwordController.text);
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (context) => const DashboardScreen()),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(40.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Setup',
                style: TextStyle(
                  color: Colors.black,
                  fontSize: 40,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -2,
                ),
              ),
              const Text(
                'Connection',
                style: TextStyle(
                  color: Colors.black54,
                  fontSize: 18,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(height: 60),
              TextField(
                controller: _wifiNameController,
                decoration: InputDecoration(
                  labelText: 'WiFi Name / Username',
                  labelStyle: const TextStyle(color: Colors.black38),
                  filled: true,
                  fillColor: const Color(0xFFF5F5F5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _passwordController,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: 'WiFi Password',
                  labelStyle: const TextStyle(color: Colors.black38),
                  filled: true,
                  fillColor: const Color(0xFFF5F5F5),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(20),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 40),
              SizedBox(
                width: double.infinity,
                height: 64,
                child: ElevatedButton(
                  onPressed: _login,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.black,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                    ),
                  ),
                  child: const Text(
                    'CONNECT HUB',
                    style: TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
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
  bool isLivingRoomLightOn = false;
  bool isAirConditionerOn = false;
  bool isSmartTVOn = true;
  bool isSecuritySystemOn = true;
  Timer? _heartbeatTimer;
  String? userName;

  late AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _loadDeviceStates();
    _initMqtt();
  }

  Future<void> _loadDeviceStates() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      userName = prefs.getString('wifi_name');
      isLivingRoomLightOn = prefs.getBool('isLivingRoomLightOn') ?? false;
      isAirConditionerOn = prefs.getBool('isAirConditionerOn') ?? false;
      isSmartTVOn = prefs.getBool('isSmartTVOn') ?? false;
      isSecuritySystemOn = prefs.getBool('isSecuritySystemOn') ?? false;
    });
  }

  Future<void> _saveDeviceState(String key, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(key, value);
  }

  void _startWatchdog() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer(const Duration(seconds: 10), () {
      if (mounted) {
        setState(() => isDeviceOnline = false);
        NotificationService.showNotification(
          title: 'Device Offline',
          body: 'Your SmartHub connection timed out (10s).',
        );
      }
    });
  }

  Future<void> _initMqtt() async {
    final prefs = await SharedPreferences.getInstance();
    final String currentUserName = prefs.getString('wifi_name') ?? 'chandru';
    _mqttService.setUserName(currentUserName);

    _mqttService.connect(
      onConnected: () {
        if (!mounted) return;
        setState(() => isConnected = true);

        _mqttService.subscribe(_mqttService.lightTopic);
        _mqttService.listen((topic, message) {
          if (!mounted) return;

          if (topic == _mqttService.statusTopic) {
            bool online = message.toLowerCase() == "online";
            setState(() => isDeviceOnline = online);
            if (online) {
              _startWatchdog();
              // 🚀 AUTO-SYNC: Tell the device what the state should be
              _mqttService.publish(isLivingRoomLightOn ? 'ON' : 'OFF');
            } else {
              _heartbeatTimer?.cancel();
            }
          }

          if (topic == _mqttService.lightTopic) {
            setState(() => isLivingRoomLightOn = (message == "ON"));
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
        Future.delayed(const Duration(seconds: 5), () {
          if (mounted) _initMqtt();
        });
      },
    );
  }

  @override
  void dispose() {
    _pulseController.dispose();
    _heartbeatTimer?.cancel();
    super.dispose();
  }

  void _toggleLight(bool value) {
    setState(() => isLivingRoomLightOn = value);
    _saveDeviceState('isLivingRoomLightOn', value);
    _mqttService.publish(value ? 'ON' : 'OFF');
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
        child: Stack(
          children: [
            Align(
              alignment: Alignment.topCenter,
              child: Padding(
                padding: const EdgeInsets.only(top: 40),
                child: _buildHeader(),
              ),
            ),
            Center(child: _buildCentralHub()),
            Positioned(
              top: 20,
              right: 20,
              child: IconButton(
                onPressed: _logout,
                icon: const Icon(Icons.logout_rounded, color: Colors.black26),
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
            fontSize: 12,
            fontWeight: FontWeight.w900,
            letterSpacing: 4,
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 10),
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
                  fontSize: 9,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCentralHub() {
    return GestureDetector(
      onTap: () => _toggleLight(!isLivingRoomLightOn),
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (isLivingRoomLightOn)
            ScaleTransition(
              scale: Tween(begin: 1.0, end: 1.4).animate(
                CurvedAnimation(
                  parent: _pulseController,
                  curve: Curves.easeOut,
                ),
              ),
              child: Container(
                width: 200,
                height: 200,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.black.withOpacity(0.05),
                ),
              ),
            ),
          Container(
            width: 240,
            height: 240,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: isLivingRoomLightOn ? Colors.black : Colors.black12,
                width: 1,
              ),
            ),
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            width: 200,
            height: 200,
            decoration: BoxDecoration(
              color: isLivingRoomLightOn ? Colors.black : Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(
                    isLivingRoomLightOn ? 0.3 : 0.05,
                  ),
                  blurRadius: 40,
                  offset: const Offset(0, 20),
                ),
              ],
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.power_settings_new_rounded,
                  size: 48,
                  color: isLivingRoomLightOn ? Colors.white : Colors.black,
                ),
                const SizedBox(height: 12),
                Text(
                  isLivingRoomLightOn ? 'ON' : 'OFF',
                  style: TextStyle(
                    color: isLivingRoomLightOn ? Colors.white : Colors.black,
                    fontSize: 16,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
