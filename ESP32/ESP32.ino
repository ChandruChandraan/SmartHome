#include <WiFi.h>
#include <PubSubClient.h>
#include <WiFiManager.h> // Library: WiFiManager by tablatronix

// 🌐 MQTT Broker
const char* mqtt_server = "broker.hivemq.com";
const int mqtt_port = 1883;

// 📡 Topics
const char* topic_light = "home/chandru/light";
const char* topic_status = "home/chandru/status";

// 🔌 Pins
const int relayPin = 2;
#define RESET_PIN 0  // BOOT button (GPIO 0)

// 📡 MQTT client
WiFiClient espClient;
PubSubClient client(espClient);

unsigned long lastHeartbeat = 0;
const unsigned long heartbeatInterval = 1000; // 1 second

// ================= MQTT CALLBACK =================
void callback(char* topic, byte* payload, unsigned int length) {
  String message = "";
  for (int i = 0; i < length; i++) {
    message += (char)payload[i];
  }

  Serial.print("\n[MQTT] Message received: ");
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
    
    // LWT: Offline message if connection drops
    if (client.connect("ESP32_SmartHome_Hub_Chandru", topic_status, 1, true, "offline")) {
      Serial.println("Connected!");
      client.publish(topic_status, "online", true);
      client.subscribe(topic_light);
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
  pinMode(relayPin, OUTPUT);
  pinMode(RESET_PIN, INPUT_PULLUP);
  
  digitalWrite(relayPin, LOW);

  WiFiManager wm;

  // 🛠️ CHECK FOR MANUAL RESET
  // If button is held down during boot, clear WiFi settings
  if (digitalRead(RESET_PIN) == LOW) {
    Serial.println("\n⚠ MANUAL RESET DETECTED...");
    Serial.println("Erasing WiFi settings...");
    wm.resetSettings();
    delay(3000);
    ESP.restart();
  }

  Serial.println("\n🚀 SmartHome Starting WiFi Portal...");
  
  // autoConnect starts an Access Point "SmartHome_Setup" if it can't find WiFi
  bool res = wm.autoConnect("SmartHome_Setup");

  if (res) {
    Serial.println("✅ WiFi Connected!");
    Serial.print("IP Address: ");
    Serial.println(WiFi.localIP());
  } else {
    Serial.println("❌ WiFi Config Failed. Restarting...");
    ESP.restart();
  }

  client.setServer(mqtt_server, mqtt_port);
  client.setCallback(callback);
}

// ================= LOOP =================
void loop() {
  // Check if WiFi Reset Button is pressed during runtime
  if (digitalRead(RESET_PIN) == LOW) {
    delay(100); 
    if (digitalRead(RESET_PIN) == LOW) { // Confirmed press
       Serial.println("\n⚠ Resetting WiFi Settings...");
       WiFiManager wm;
       wm.resetSettings();
       delay(1000);
       ESP.restart();
    }
  }

  if (!client.connected()) {
    reconnect();
  }
  client.loop();

  // Heartbeat for Flutter App (1s)
  unsigned long now = millis();
  if (now - lastHeartbeat > heartbeatInterval) {
    lastHeartbeat = now;
    if (client.connected()) {
      client.publish(topic_status, "online", false);
    }
  }
}