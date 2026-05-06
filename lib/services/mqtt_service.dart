import 'dart:async';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:flutter/foundation.dart';
import 'mqtt_setup_stub.dart'
    if (dart.library.io) 'mqtt_setup_io.dart'
    if (dart.library.html) 'mqtt_setup_web.dart';

// ─── MqttService ─────────────────────────────────────────────────────────────
// Aligned with SmartHome_Hub_Corrected_1.ino firmware:
//   - Broker  : broker.hivemq.com:1883
//   - Auth    : MQTT user = SmartHome username (lowercased/trimmed)
//               MQTT pass = WiFi PSK (stored by ESP32 in SPIFFS)
//   - Topics  : home/<user>/status           → heartbeat ("online" / "offline")
//               home/<user>/pin/+/set        → ESP32 subscribes (commands)
//               home/<user>/pin/+            → ESP32 publishes (feedback)
//               home/<user>/auth/request     → ESP32 subscribes (auth verify)
//               home/<user>/auth/response    → ESP32 publishes ("SUCCESS"/"FAIL")
//   - Heartbeat: ESP32 publishes "online" every 5 s; LWT = "offline" (retained)
// ─────────────────────────────────────────────────────────────────────────────

class MqttService {
  late MqttClient client;
  String _userName = '';
  String _password = '';

  // Broadcast stream — single point of truth for all incoming messages
  final StreamController<Map<String, String>> _messageController =
      StreamController<Map<String, String>>.broadcast();

  Stream<Map<String, String>> get messageStream => _messageController.stream;

  MqttService(String clientIdentifier) {
    _initClient(clientIdentifier);
  }

  void _initClient(String clientIdentifier) {
    client = setupMqttClient('broker.hivemq.com', clientIdentifier);
    client.logging(on: false);
    // ESP32 heartbeat = 5 s; keepAlive = 15 s (3× heartbeat) for stable LWT
    client.keepAlivePeriod = 15;
    client.autoReconnect = false;
  }

  // ── Setters ────────────────────────────────────────────────────────────────
  /// Username is lowercased + spaces replaced with '_' to match ESP32 logic.
  void setUserName(String name) {
    _userName = name.trim().toLowerCase().replaceAll(' ', '_');
  }

  /// Password must be the WiFi PSK — this is what the ESP32 stores in SPIFFS
  /// and uses for both MQTT authentication AND the auth/request verification.
  void setPassword(String password) {
    _password = password.trim();
  }

  // ── Topics (mirror firmware's updateTopics()) ──────────────────────────────
  String get statusTopic       => 'home/$_userName/status';
  String get pinTopicPrefix    => 'home/$_userName/pin/';
  String get pinSubscribeTopic => 'home/$_userName/pin/+';     // feedback
  String get authRequestTopic  => 'home/$_userName/auth/request';
  String get authResponseTopic => 'home/$_userName/auth/response';

  // ── Auth verification ──────────────────────────────────────────────────────
  /// Sends the WiFi password to auth/request and waits for ESP32's response.
  /// The ESP32 checks msg == mqtt_pass (WiFi PSK) and replies SUCCESS or FAIL.
  Future<bool> verifyCredentials(String wifiPassword) async {
    if (client.connectionStatus?.state != MqttConnectionState.connected) {
      return false;
    }

    bool? isSuccess;

    // One-time listener on auth/response — unsubscribed after verification
    client.subscribe(authResponseTopic, MqttQos.atLeastOnce);
    final sub = client.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
      final msg = c[0].payload as MqttPublishMessage;
      final message = MqttPublishPayload.bytesToStringAsString(msg.payload.message);
      final topic = c[0].topic;
      if (topic == authResponseTopic) {
        isSuccess = (message == 'SUCCESS');
        debugPrint('[MQTT] Auth response: $message');
      }
    });

    // Publish the WiFi password for the ESP32 to verify
    final builder = MqttClientPayloadBuilder();
    builder.addString(wifiPassword.trim());
    client.publishMessage(authRequestTopic, MqttQos.atLeastOnce, builder.payload!);
    debugPrint('[MQTT] Auth request sent → $authRequestTopic');

    // Wait up to 15 seconds (150 × 100 ms) for the ESP32 to reply
    int attempts = 0;
    while (isSuccess == null && attempts < 150) {
      await Future.delayed(const Duration(milliseconds: 100));
      attempts++;
    }

    await sub.cancel();
    client.unsubscribe(authResponseTopic);
    return isSuccess ?? false;
  }

  // ── Connect ────────────────────────────────────────────────────────────────
  Future<bool> connect({
    VoidCallback? onConnected,
    VoidCallback? onDisconnected,
  }) async {
    client.onDisconnected = onDisconnected;
    client.onConnected = () {
      // Subscribe to status heartbeat + pin feedback (NOT /set — that's for ESP32)
      client.subscribe(statusTopic, MqttQos.atLeastOnce);
      client.subscribe(pinSubscribeTopic, MqttQos.atLeastOnce);

      // Route all incoming messages through the broadcast stream
      client.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
        final msg = c[0].payload as MqttPublishMessage;
        final message =
            MqttPublishPayload.bytesToStringAsString(msg.payload.message);
        final topic = c[0].topic;
        debugPrint('[MQTT] ← $topic: $message');
        if (!_messageController.isClosed) {
          _messageController.add({'topic': topic, 'message': message});
        }
      });

      if (onConnected != null) onConnected();
    };

    // Build connect message with LWT mirroring the ESP32's own LWT
    // so the broker publishes "offline" (retained) if this client drops too.
    final connMess = MqttConnectMessage()
        .withClientIdentifier(client.clientIdentifier)
        .authenticateAs(_userName, _password)
        .withWillTopic(statusTopic)
        .withWillMessage('offline')
        .withWillRetain()
        .withWillQos(MqttQos.atLeastOnce)
        .startClean();
    client.connectionMessage = connMess;

    try {
      await client.connect();
    } catch (e) {
      debugPrint('[MQTT] Connection error: $e');
      client.disconnect();
      return false;
    }

    return client.connectionStatus?.state == MqttConnectionState.connected;
  }

  // ── Pin control ────────────────────────────────────────────────────────────
  /// Publishes ON or OFF to `home/<user>/pin/<pin>/set`.
  /// The ESP32 acts on this and echoes back on `home/<user>/pin/<pin>` (no /set).
  void setPinState(int pin, bool isOn) {
    if (client.connectionStatus?.state != MqttConnectionState.connected) return;
    final builder = MqttClientPayloadBuilder();
    builder.addString(isOn ? 'ON' : 'OFF');
    final topic = '$pinTopicPrefix$pin/set';
    debugPrint('[MQTT] → $topic: ${isOn ? "ON" : "OFF"}');
    client.publishMessage(topic, MqttQos.atMostOnce, builder.payload!);
  }

  // ── Lifecycle ──────────────────────────────────────────────────────────────
  void disconnect() {
    client.disconnect();
  }

  void dispose() {
    if (!_messageController.isClosed) {
      _messageController.close();
    }
  }
}
