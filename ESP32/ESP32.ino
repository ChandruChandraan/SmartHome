#include <PubSubClient.h>
#include <SPIFFS.h>
#include <WiFi.h>
#include <WiFiManager.h>

// ─── MQTT Broker ─────────────────────────────────────────────────────────────
const char *mqtt_server = "broker.hivemq.com";
const int mqtt_port = 1883;

// ─── Config Variables
// ─────────────────────────────────────────────────────────
char mqtt_user[40] = "";
char mqtt_pass[40] = "";
String topic_status = "";
String topic_pin_prefix = "";
String topic_auth_req = "";
String topic_auth_res = "";
String topic_pin_subscribe = "";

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
bool initSPIFFS() {
  if (!SPIFFS.begin(true)) {
    Serial.println("[SPIFFS] Failed to mount");
    return false;
  }
  return true;
}

bool loadConfig() {
  if (!initSPIFFS())
    return false;

  if (!SPIFFS.exists("/config.txt")) {
    Serial.println("[CONFIG] No config file found");
    return false;
  }

  File f = SPIFFS.open("/config.txt", "r");
  if (!f) {
    Serial.println("[CONFIG] Failed to open config file");
    return false;
  }

  String u = f.readStringUntil('\n');
  String p = f.readStringUntil('\n');
  f.close();

  u.trim();
  p.trim();

  if (u.length() == 0) {
    Serial.println("[CONFIG] Username is empty");
    return false;
  }

  strlcpy(mqtt_user, u.c_str(), sizeof(mqtt_user));
  if (p.length() > 0) {
    strlcpy(mqtt_pass, p.c_str(), sizeof(mqtt_pass));
  }

  Serial.printf("[CONFIG] Loaded user='%s'\n", mqtt_user);
  return true;
}

bool saveConfig() {
  if (!initSPIFFS())
    return false;

  File f = SPIFFS.open("/config.txt", "w");
  if (!f) {
    Serial.println("[CONFIG] Failed to open config for writing");
    return false;
  }

  f.println(mqtt_user);
  f.println(mqtt_pass);
  bool success = f.close();

  if (success) {
    Serial.printf("[CONFIG] Saved user='%s'\n", mqtt_user);
  } else {
    Serial.println("[CONFIG] Failed to save config");
  }

  return success;
}

// ─────────────────────────────────────────────────────────────────────────────
// Topics (MUST be called after mqtt_user is set)
// ─────────────────────────────────────────────────────────────────────────────
void updateTopics() {
  if (strlen(mqtt_user) == 0) {
    Serial.println("[MQTT] ERROR: mqtt_user is empty!");
    return;
  }

  String u = String(mqtt_user);
  u.toLowerCase();
  u.trim();
  u.replace(" ", "_");

  String base = "home/" + u + "/";
  topic_status = base + "status";
  topic_pin_prefix = base + "pin/";
  topic_pin_subscribe = base + "pin/+/set";
  topic_auth_req = base + "auth/request";
  topic_auth_res = base + "auth/response";

  Serial.println("[MQTT] Topics updated:");
  Serial.println("    Status: " + topic_status);
  Serial.println("    Pin Subscribe: " + topic_pin_subscribe);
  Serial.println("    Auth: " + topic_auth_req);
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
    if (!SPIFFS.format()) {
      Serial.println("[PORTAL] Failed to format SPIFFS");
    }
    Serial.println("[PORTAL] All settings erased.");
    delay(200);
  }

  WiFiManager wm;
  wm.setConfigPortalTimeout(180);
  WiFiManagerParameter custom_user("user", "SmartHome Username", mqtt_user, 40);
  wm.addParameter(&custom_user);

  Serial.println("[PORTAL] Started → SSID: SmartHome_Config / Pass: admin123");

  if (!wm.startConfigPortal("SmartHome_Config", "admin123")) {
    Serial.println("[PORTAL] Config portal timeout or closed");
    delay(500);
    ESP.restart();
  }

  // Portal completed successfully
  strlcpy(mqtt_user, custom_user.getValue(), sizeof(mqtt_user));

  // Get WiFi password from WiFi connection
  String wifiPass = WiFi.psk();
  if (wifiPass.length() > 0 && wifiPass.length() < sizeof(mqtt_pass)) {
    strlcpy(mqtt_pass, wifiPass.c_str(), sizeof(mqtt_pass));
  }

  if (!saveConfig()) {
    Serial.println("[PORTAL] Warning: Failed to save config");
  }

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

  unsigned long t0 = millis();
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
      Serial.println("\n[WIFI] Timeout connecting to '" + savedSSID +
                     "' → Opening Setup Portal");
      openPortal(false);
      return;
    }
  }

  Serial.println("\n[WIFI] Connected to '" + WiFi.SSID() + "' ✔");
  Serial.println("[WIFI] IP Address: " + WiFi.localIP().toString());

  // Try to get WiFi password and save
  String wifiPass = WiFi.psk();
  if (wifiPass.length() > 0 && wifiPass.length() < sizeof(mqtt_pass)) {
    strlcpy(mqtt_pass, wifiPass.c_str(), sizeof(mqtt_pass));
    saveConfig();
  }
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

  // ─── AUTH REQUEST ───
  if (t == topic_auth_req) {
    String stored = String(mqtt_pass);
    stored.trim();
    Serial.printf("[AUTH] recv='%s' stored='%s'\n", msg.c_str(),
                  stored.c_str());
    const char *response = (msg == stored) ? "SUCCESS" : "FAIL";
    client.publish(topic_auth_res.c_str(), response);
    return;
  }

  // ─── PIN CONTROL ───
  if (t.startsWith(topic_pin_prefix) && t.endsWith("/set")) {
    String pinStr = t.substring(topic_pin_prefix.length(), t.length() - 4);
    int pin = pinStr.toInt();

    // Validate pin is in usable list
    bool validPin = false;
    for (int i = 0; i < numPins; i++) {
      if (usablePins[i] == pin) {
        validPin = true;
        break;
      }
    }

    if (!validPin) {
      Serial.printf("[PIN] Invalid pin GP%d\n", pin);
      return;
    }

    // Process pin command
    String fb = topic_pin_prefix + pinStr;
    if (msg == "ON") {
      digitalWrite(pin, HIGH);
      client.publish(fb.c_str(), "ON", false);
      Serial.printf("[PIN] GP%d → ON\n", pin);
    } else if (msg == "OFF") {
      digitalWrite(pin, LOW);
      client.publish(fb.c_str(), "OFF", false);
      Serial.printf("[PIN] GP%d → OFF\n", pin);
    } else {
      Serial.printf("[PIN] Unknown command for GP%d: %s\n", pin, msg.c_str());
    }
    return;
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Non-blocking MQTT handler
// ─────────────────────────────────────────────────────────────────────────────
void handleMqtt() {
  if (client.connected()) {
    client.loop();
    unsigned long now = millis();
    if (now - lastHeartbeat > 5000) {
      lastHeartbeat = now;
      client.publish(topic_status.c_str(), "online", true);
    }
    return;
  }

  // Not connected — attempt reconnection with throttling
  unsigned long now = millis();
  if (now - lastMqttRetry < 5000)
    return;

  lastMqttRetry = now;

  // Check WiFi first
  if (WiFi.status() != WL_CONNECTED) {
    Serial.println("[MQTT] WiFi not connected, skipping MQTT");
    return;
  }

  // Validate config
  if (strlen(mqtt_user) == 0 || strlen(mqtt_pass) == 0) {
    Serial.println("[MQTT] Config incomplete, skipping connection");
    return;
  }

  String cid = "SmartHome_" + String(mqtt_user) + "_" + String(random(1000, 9999));
  Serial.printf("[MQTT] Connecting as %s\n", cid.c_str());

  if (client.connect(cid.c_str(), mqtt_user, mqtt_pass, topic_status.c_str(), 1,
                     true, "offline")) {
    Serial.println("[MQTT] Connected ✔");
    client.publish(topic_status.c_str(), "online", true);
    client.subscribe(topic_pin_subscribe.c_str());
    client.subscribe(topic_auth_req.c_str());
    Serial.println("[MQTT] Subscribed to topics");
  } else {
    Serial.printf("[MQTT] Connection failed (rc=%d)\n", client.state());
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// SETUP
// ─────────────────────────────────────────────────────────────────────────────
void setup() {
  Serial.begin(115200);
  delay(100);
  Serial.println("\n\n=== SMARTHOME HUB ===");

  // ① BOOT button pin FIRST — before anything else
  pinMode(RESET_PIN, INPUT_PULLUP);
  delay(100);

  // ② Check button at power-on (for factory reset)
  if (digitalRead(RESET_PIN) == LOW) {
    Serial.println("[BOOT] Held at startup → Factory Reset Portal");
    openPortal(true);
    // never returns
  }

  // ③ Relay pins initialization
  for (int i = 0; i < numPins; i++) {
    pinMode(usablePins[i], OUTPUT);
    digitalWrite(usablePins[i], LOW);
  }
  Serial.printf("[GPIO] Initialized %d pins\n", numPins);

  // ④ Load saved configuration
  if (!loadConfig()) {
    Serial.println("[CONFIG] No valid config found → Opening Setup Portal");
    openPortal(false);
    // never returns
  }

  // ⑤ Connect to WiFi (button-aware, non-blocking)
  connectWiFi();

  // ⑥ Update MQTT topics (must be after mqtt_user is loaded)
  updateTopics();

  // ⑦ Setup MQTT client
  client.setServer(mqtt_server, mqtt_port);
  client.setCallback(callback);

  Serial.println("[SETUP] Initialization complete ✔");
}

// ─────────────────────────────────────────────────────────────────────────────
// LOOP
// ─────────────────────────────────────────────────────────────────────────────
void loop() {
  // Button check
  checkButton();

  // MQTT handler (non-blocking)
  handleMqtt();

  // Small delay to prevent watchdog issues
  delay(10);
}
