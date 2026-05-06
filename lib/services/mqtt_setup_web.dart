import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_browser_client.dart';

MqttClient setupMqttClient(String server, String clientId) {
  // Use WebSockets for the browser client
  final client = MqttBrowserClient('wss://$server/mqtt', clientId);
  client.port = 8884; // Default secure websocket port for HiveMQ
  return client;
}
