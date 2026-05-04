#include <WiFi.h>
#include <PubSubClient.h>

// 🔐 WiFi
const char* ssid = "Chandru";
const char* password = "Chan0712";

// 🌐 MQTT Broker
const char* mqtt_server = "broker.hivemq.com";
const int mqtt_port = 1883;

// 📡 Topics
const char* topic_light = "home/chandru/light";
const char* topic_status = "home/chandru/status";

// 🔌 Device Pin
const int relayPin = 2;

// MQTT client
WiFiClient espClient;
PubSubClient client(espClient);

// ================= WIFI =================
void setup_wifi() {
  Serial.println("\n[WiFi] Connecting...");
  WiFi.begin(ssid, password);

  while (WiFi.status() != WL_CONNECTED) {
    delay(500);
    Serial.print(".");
  }

  Serial.println("\n[WiFi] Connected!");
  Serial.print("[WiFi] IP: ");
  Serial.println(WiFi.localIP());
}

// ================= MQTT CALLBACK =================
void callback(char* topic, byte* payload, unsigned int length) {
  String message = "";
  for (int i = 0; i < length; i++) {
    message += (char)payload[i];
  }

  Serial.print("\n[MQTT] Message received on [");
  Serial.print(topic);
  Serial.print("]: ");
  Serial.println(message);

  if (String(topic) == topic_light) {
    if (message == "ON") {
      digitalWrite(relayPin, HIGH);
      Serial.println("[DEVICE] Light ON");
    } 
    else if (message == "OFF") {
      digitalWrite(relayPin, LOW);
      Serial.println("[DEVICE] Light OFF");
    }
  }
}

// ================= MQTT CONNECT =================
void reconnect() {
  while (!client.connected()) {
    Serial.print("[MQTT] Connecting to Broker...");

    // Last Will and Testament (LWT)
    // Topic: home/chandru/status, Message: offline, Retain: true
    if (client.connect("ESP32_SmartHome_Hub_Chandru", topic_status, 1, true, "offline")) {
      Serial.println("Connected!");

      // Publish ONLINE status
      client.publish(topic_status, "online", true);
      Serial.println("[MQTT] Status updated to: online");

      client.subscribe(topic_light);
      Serial.print("[MQTT] Subscribed to: ");
      Serial.println(topic_light);
    } else {
      Serial.print("Failed, rc=");
      Serial.print(client.state());
      Serial.println(" → retry in 5 sec");
      delay(5000);
    }
  }
}

// ================= SETUP =================
void setup() {
  Serial.begin(115200);
  delay(1000);

  pinMode(relayPin, OUTPUT);
  digitalWrite(relayPin, LOW);

  Serial.println("\n🚀 ESP32 Smart Home Starting...");

  setup_wifi();

  client.setServer(mqtt_server, mqtt_port);
  client.setCallback(callback);
}

unsigned long lastHeartbeat = 0;
const unsigned long heartbeatInterval = 1000; // 1 second

// ================= LOOP =================
void loop() {
  if (!client.connected()) {
    reconnect();
  }
  client.loop();

  // Send heartbeat every second
  unsigned long now = millis();
  if (now - lastHeartbeat > heartbeatInterval) {
    lastHeartbeat = now;
    if (client.connected()) {
      client.publish(topic_status, "online", false); // Not retained for heartbeat
    }
  }
}