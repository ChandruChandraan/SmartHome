import 'package:mqtt_client/mqtt_client.dart';
import 'package:mqtt_client/mqtt_server_client.dart';

MqttClient setupMqttClient(String server, String clientId) {
  final client = MqttServerClient(server, clientId);
  client.port = 1883;
  return client;
}
