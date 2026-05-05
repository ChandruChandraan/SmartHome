#include <PubSubClient.h>
#include <SPIFFS.h>
#include <WiFi.h>
#include <WiFiManager.h>

// ─── MQTT Broker ─────────────────────────────────────────────────────────────
const char *mqtt_server = "broker.hivemq.com";
const int mqtt_port = 1883;

// ─── Config Variables
// ─────────────────────────────────────────────────────────
char mqtt_user[40] = "Wifi Name";
char mqtt_pass[40] = "Wifi Password";
String topic_status;
String topic_pin_prefix;
String topic_auth_req;
String topic_auth_res;

// ─── GPIO Pins
// ────────────────────────────────────────────────────────────────
const int usablePins[] = {2,  4,  5,  12, 13, 14, 15, 16, 17, 18,
                          19, 21, 22, 23, 25, 26, 27, 32, 33};
const int numPins = sizeof(usablePins) / sizeof(usablePins[0]);

// ─── BOOT Button
// ──────────────────────────────────────────────────────────────
#define RESET_PIN 0

// ─── MQTT
// ─────────────────────────────────────────────────────────────────────
WiFiClient espClient;
PubSubClient client(espClient);

unsigned long lastHeartbeat = 0;
unsigned long lastMqttRetry = 0;

// ─────────────────────────────────────────────────────────────────────────────
// SPIFFS
// ─────────────────────────────────────────────────────────────────────────────
void loadConfig() {
  if (!SPIFFS.begin(true))
    return;
  if (!SPIFFS.exists("/config.txt"))
    return;
  File f = SPIFFS.open("/config.txt", "r");
  if (!f)
    return;
  String u = f.readStringUntil('\n');
  String p = f.readStringUntil('\n');
  f.close();
  u.trim();
  p.trim();
  if (u.length() > 0)
    strlcpy(mqtt_user, u.c_str(), sizeof(mqtt_user));
  if (p.length() > 0)
    strlcpy(mqtt_pass, p.c_str(), sizeof(mqtt_pass));
  Serial.printf("[CONFIG] user='%s'\n", mqtt_user);
}

void saveConfig() {
  if (!SPIFFS.begin(true))
    return;
  File f = SPIFFS.open("/config.txt", "w");
  if (!f)
    return;
  f.println(mqtt_user);
  f.println(mqtt_pass);
  f.close();
  Serial.printf("[CONFIG] Saved user='%s'\n", mqtt_user);
}

// ─────────────────────────────────────────────────────────────────────────────
// Topics
// ─────────────────────────────────────────────────────────────────────────────
void updateTopics() {
  String u = String(mqtt_user);
  u.toLowerCase();
  u.trim();
  u.replace(" ", "_");
  String base = "home/" + u + "/";
  topic_status = base + "status";
  topic_pin_prefix = base + "pin/";
  topic_auth_req = base + "auth/request";
  topic_auth_res = base + "auth/response";
  Serial.println("[MQTT] Topics: " + base);
}

// ─────────────────────────────────────────────────────────────────────────────
// Open Config Portal (ALWAYS works — disconnects WiFi first)
// ─────────────────────────────────────────────────────────────────────────────
void openPortal(bool factoryReset) {
  Serial.println(factoryReset ? "[PORTAL] Factory Reset..."
                              : "[PORTAL] Config Portal...");

  client.disconnect();
  WiFi.disconnect(true);
  WiFi.mode(WIFI_OFF);
  delay(500);
  WiFi.mode(WIFI_STA);
  delay(200);

  if (factoryReset) {
    WiFiManager wmTmp;
    wmTmp.resetSettings();
    SPIFFS.format();
    Serial.println("[PORTAL] All settings erased.");
    delay(200);
  }

  WiFiManager wm;
  WiFiManagerParameter custom_user("user", "SmartHome Username", mqtt_user, 40);
  wm.addParameter(&custom_user);
  wm.setConfigPortalTimeout(180);

  Serial.println("[PORTAL] Started → SSID: SmartHome_Config / Pass: admin123");
  wm.startConfigPortal("SmartHome_Config", "admin123");

  strlcpy(mqtt_user, custom_user.getValue(), sizeof(mqtt_user));
  String wifiPass = WiFi.psk();
  if (wifiPass.length() > 0)
    strlcpy(mqtt_pass, wifiPass.c_str(), sizeof(mqtt_pass));
  saveConfig();

  Serial.println("[PORTAL] Done → Restarting...");
  delay(500);
  ESP.restart();
}

// ─────────────────────────────────────────────────────────────────────────────
// Button check — call this during any long blocking operation
// Returns true if button was pressed and portal was opened (won't return
// actually)
// ─────────────────────────────────────────────────────────────────────────────
void checkButton() {
  if (digitalRead(RESET_PIN) != LOW)
    return;

  // Button is pressed — count how long
  unsigned long t0 = millis();
  while (digitalRead(RESET_PIN) == LOW) {
    delay(50);
    if (millis() - t0 > 6000)
      break;
  }
  unsigned long held = millis() - t0;
  Serial.printf("[BOOT] Held %lu ms\n", held);

  if (held >= 5000) {
    openPortal(true); // Factory reset
  } else if (held >= 500) {
    openPortal(false); // Config portal
  }
  // < 500ms → ignore
}

// ─────────────────────────────────────────────────────────────────────────────
// WiFi connect — NON-BLOCKING loop so button works during connection
// ─────────────────────────────────────────────────────────────────────────────
void connectWiFi() {
  WiFi.mode(WIFI_STA);
  WiFi.begin(); // use saved SSID/pass from NVS

  // Wait up to 2 seconds for ESP32 to load the saved SSID from NVS
  unsigned long ssidWait = millis();
  while (WiFi.SSID().length() == 0 && millis() - ssidWait < 2000) {
    delay(100);
  }

  String savedSSID = WiFi.SSID();
  if (savedSSID.length() == 0) {
    Serial.println("[WIFI] No saved WiFi found → Opening Setup Portal");
    openPortal(false);
    return;
  }

  Serial.println("[WIFI] Attempting to connect to: '" + savedSSID + "'");
  Serial.print("[WIFI] Status: ");

  unsigned long t0   = millis();
  unsigned long dotT = millis();

  while (WiFi.status() != WL_CONNECTED) {
    checkButton(); // Button works during WiFi wait

    if (millis() - dotT >= 500) {
      dotT = millis();
      Serial.print(".");
    }

    delay(100);

    // Timeout after 20 seconds → open setup portal
    if (millis() - t0 > 20000) {
      Serial.println("\n[WIFI] Timeout connecting to '" + savedSSID + "' → Opening Setup Portal");
      openPortal(false);
      return;
    }
  }

  Serial.println("\n[WIFI] Connected to '" + WiFi.SSID() + "' ✔");
  Serial.println("[WIFI] IP Address: " + WiFi.localIP().toString());

  // Use WiFi password as SmartHome password
  String wifiPass = WiFi.psk();
  if (wifiPass.length() > 0)
    strlcpy(mqtt_pass, wifiPass.c_str(), sizeof(mqtt_pass));
  saveConfig();
}

// ─────────────────────────────────────────────────────────────────────────────
// MQTT callback
// ─────────────────────────────────────────────────────────────────────────────
void callback(char *topic, byte *payload, unsigned int length) {
  String msg = "";
  for (unsigned int i = 0; i < length; i++)
    msg += (char)payload[i];
  msg.trim();
  String t = String(topic);

  if (t == topic_auth_req) {
    String stored = String(mqtt_pass);
    stored.trim();
    Serial.printf("[AUTH] recv='%s' stored='%s'\n", msg.c_str(),
                  stored.c_str());
    client.publish(topic_auth_res.c_str(),
                   (msg == stored) ? "SUCCESS" : "FAIL");
    return;
  }

  if (t.startsWith(topic_pin_prefix) && t.endsWith("/set")) {
    String pinStr = t.substring(topic_pin_prefix.length(), t.length() - 4);
    int pin = pinStr.toInt();
    for (int i = 0; i < numPins; i++) {
      if (usablePins[i] == pin) {
        String fb = topic_pin_prefix + pinStr;
        if (msg == "ON") {
          digitalWrite(pin, HIGH);
          client.publish(fb.c_str(), "ON", false);
        }
        if (msg == "OFF") {
          digitalWrite(pin, LOW);
          client.publish(fb.c_str(), "OFF", false);
        }
        Serial.printf("[PIN] GP%d → %s\n", pin, msg.c_str());
        break;
      }
    }
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Non-blocking MQTT handler
// ─────────────────────────────────────────────────────────────────────────────
void handleMqtt() {
  if (client.connected()) {
    client.loop();
    unsigned long now = millis();
    if (now - lastHeartbeat > 1000) {
      lastHeartbeat = now;
      client.publish(topic_status.c_str(), "online", false);
    }
    return;
  }

  // Throttle reconnect attempts
  unsigned long now = millis();
  if (now - lastMqttRetry < 5000)
    return;
  lastMqttRetry = now;

  String cid =
      "SmartHome_" + String(mqtt_user) + "_" + String(random(1000, 9999));
  Serial.printf("[MQTT] Connecting as %s\n", cid.c_str());

  if (client.connect(cid.c_str(), mqtt_user, mqtt_pass, topic_status.c_str(), 1,
                     true, "offline")) {
    Serial.println("[MQTT] Connected ✔");
    client.publish(topic_status.c_str(), "online", true);
    client.subscribe((topic_pin_prefix + "+/set").c_str());
    client.subscribe(topic_auth_req.c_str());
  } else {
    Serial.printf("[MQTT] Failed rc=%d\n", client.state());
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SETUP
// ─────────────────────────────────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);

  // ① BOOT button pin FIRST — before anything else
  pinMode(RESET_PIN, INPUT_PULLUP);
  delay(100);

  // ② Relay pins
  for (int i = 0; i < numPins; i++) {
    pinMode(usablePins[i], OUTPUT);
    digitalWrite(usablePins[i], LOW);
  }

  Serial.println("\n=== SMARTHOME HUB ===");
  loadConfig();

  // ③ Check button at power-on
  if (digitalRead(RESET_PIN) == LOW) {
    Serial.println("[BOOT] Held at startup → Factory Reset Portal");
    openPortal(true);
    // never returns
  }

  // ④ Connect to WiFi (button-aware, non-blocking)
  connectWiFi();

  // ⑤ Setup MQTT
  updateTopics();
  client.setServer(mqtt_server, mqtt_port);
  client.setCallback(callback);
}

// ─────────────────────────────────────────────────────────────────────────────
// LOOP
// ─────────────────────────────────────────────────────────────────────────────
void loop() {
  // Button check
  checkButton();

  // MQTT
  handleMqtt();
}