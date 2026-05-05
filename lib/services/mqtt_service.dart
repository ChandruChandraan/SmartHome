import 'dart:async';
import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';
import 'package:flutter/foundation.dart';

class MqttService {
  late MqttServerClient client;
  String _userName = "chandru";
  String _password = "password";

  // Single stream controller to avoid multiple listeners
  final StreamController<Map<String, String>> _messageController =
      StreamController<Map<String, String>>.broadcast();

  Stream<Map<String, String>> get messageStream => _messageController.stream;

  MqttService(String clientIdentifier) {
    _initClient(clientIdentifier);
  }

  void _initClient(String clientIdentifier) {
    client = MqttServerClient("broker.hivemq.com", clientIdentifier);
    client.port = 1883;
    client.logging(on: false);
    client.keepAlivePeriod = 30;
    client.autoReconnect = false;
  }

  void setUserName(String name) {
    _userName = name.trim().toLowerCase().replaceAll(' ', '_');
  }

  void setPassword(String password) {
    _password = password.trim();
  }

  String get statusTopic => "home/$_userName/status";
  String get pinTopicPrefix => "home/$_userName/pin/";
  String get authRequestTopic => "home/$_userName/auth/request";
  String get authResponseTopic => "home/$_userName/auth/response";

  /// Verify credentials against the ESP32 hub.
  Future<bool> verifyCredentials(String password) async {
    if (client.connectionStatus?.state != MqttConnectionState.connected) {
      return false;
    }

    bool? isSuccess;

    // Use a one-time subscription to the auth response
    final sub = client.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
      final msg = c[0].payload as MqttPublishMessage;
      final message = MqttPublishPayload.bytesToStringAsString(msg.payload.message);
      final topic = c[0].topic;
      if (topic == authResponseTopic) {
        isSuccess = (message == "SUCCESS");
      }
    });

    client.subscribe(authResponseTopic, MqttQos.atLeastOnce);

    final builder = MqttClientPayloadBuilder();
    builder.addString(password.trim());
    client.publishMessage(authRequestTopic, MqttQos.atLeastOnce, builder.payload!);

    // Wait for response (max 10 seconds)
    int attempts = 0;
    while (isSuccess == null && attempts < 100) {
      await Future.delayed(const Duration(milliseconds: 100));
      attempts++;
    }

    await sub.cancel();
    return isSuccess ?? false;
  }

  Future<bool> connect({
    VoidCallback? onConnected,
    VoidCallback? onDisconnected,
  }) async {
    client.onDisconnected = onDisconnected;
    client.onConnected = () {
      // Subscribe only to feedback topics (pin/X) and status
      client.subscribe(statusTopic, MqttQos.atLeastOnce);
      client.subscribe("${pinTopicPrefix}+", MqttQos.atLeastOnce);

      // Start routing all messages through the single stream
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

    final connMess = MqttConnectMessage()
        .withClientIdentifier(client.clientIdentifier)
        .authenticateAs(_userName, _password)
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

  /// Send ON/OFF command to the ESP32 via the dedicated /set channel.
  void setPinState(int pin, bool isOn) {
    if (client.connectionStatus?.state != MqttConnectionState.connected) return;
    final builder = MqttClientPayloadBuilder();
    builder.addString(isOn ? 'ON' : 'OFF');
    final topic = "${pinTopicPrefix}$pin/set";
    debugPrint('[MQTT] → $topic: ${isOn ? "ON" : "OFF"}');
    client.publishMessage(topic, MqttQos.atMostOnce, builder.payload!);
  }

  void disconnect() {
    client.disconnect();
  }

  void dispose() {
    _messageController.close();
  }
}
