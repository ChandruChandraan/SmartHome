import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

class MqttService {
  final MqttServerClient client;
  final String broker = "broker.hivemq.com";
  String _userName = "chandru"; // Default

  MqttService(String clientIdentifier)
      : client = MqttServerClient("broker.hivemq.com", clientIdentifier);

  void setUserName(String name) {
    _userName = name.toLowerCase().replaceAll(' ', '_');
  }

  String get lightTopic => "home/$_userName/light";
  String get statusTopic => "home/$_userName/status";

  Future<bool> connect({
    Function? onConnected,
    Function? onDisconnected,
  }) async {
    client.port = 1883;
    client.logging(on: false);
    client.keepAlivePeriod = 20;
    
    client.onDisconnected = () {
      if (onDisconnected != null) onDisconnected();
    };
    
    client.onConnected = () {
      if (onConnected != null) onConnected();
      // Auto-subscribe to status topic upon connection
      client.subscribe(statusTopic, MqttQos.atLeastOnce);
    };

    final connMess = MqttConnectMessage()
        .withClientIdentifier(client.clientIdentifier)
        .startClean();
    client.connectionMessage = connMess;

    try {
      await client.connect();
    } catch (e) {
      print('MQTT Client exception - $e');
      client.disconnect();
      return false;
    }

    return client.connectionStatus!.state == MqttConnectionState.connected;
  }

  void listen(Function(String topic, String message) onMessageReceived) {
    client.updates!.listen((List<MqttReceivedMessage<MqttMessage>> c) {
      final MqttPublishMessage recMess = c[0].payload as MqttPublishMessage;
      final String message = MqttPublishPayload.bytesToStringAsString(recMess.payload.message);
      final String topic = c[0].topic;
      
      print('MQTT Message received on topic: $topic, payload: $message');
      onMessageReceived(topic, message);
    });
  }

  void publish(String message) {
    final builder = MqttClientPayloadBuilder();
    builder.addString(message);
    client.publishMessage(lightTopic, MqttQos.atMostOnce, builder.payload!);
  }

  void subscribe(String topic) {
    client.subscribe(topic, MqttQos.atLeastOnce);
  }
}
