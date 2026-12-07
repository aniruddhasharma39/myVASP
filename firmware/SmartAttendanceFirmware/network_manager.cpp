#include "network_manager.h"
#include "display.h"
#include "ota_manager.h"
#include "rtc_manager.h"
#include "secrets.h"
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <ArduinoJson.h>
#include <esp_sntp.h>
#include <time.h>

static volatile bool ntpRtcSyncPending = false;
void onNtpTimeSynced(struct timeval* tv) {
  (void)tv;
  ntpRtcSyncPending = true;
}

// Dedicated TLS Client for AWS IoT Core (MQTTS on port 8883)
WiFiClientSecure netClientTls;
PubSubClient mqttClient(netClientTls);

// Client for Backend REST API
#if USE_TLS
  WiFiClientSecure restClient;
#else
  WiFiClient restClient;
#endif

EnrollCommandCallback enrollCallback = nullptr;

unsigned long lastWifiAttempt = 0;
unsigned long lastMqttAttempt = 0;
unsigned long mqttReconnectInterval = 10000; // Starts at 10s backoff
bool ntpConfigured = false;
bool ntpLoggedSync = false;
bool certsConfigured = false;
bool wasWifiConnected = false;

// Internal MQTT message dispatcher for incoming enrollment & OTA requests
void onMqttMessage(char* topic, byte* payload, unsigned int length) {
  if (strncmp(topic, "$aws/things/", 12) == 0) {
    otaOnMqttMessage(mqttClient, topic, payload, length);
    return;
  }

  if (strcmp(topic, TOPIC_ENROLL) == 0) {
    StaticJsonDocument<256> doc;
    DeserializationError error = deserializeJson(doc, payload, length);
    if (error) {
      displayLog("AWS IoT", "Failed to parse incoming ENROLL payload!");
      return;
    }

    const char* command = doc["command"];
    const char* userName = doc["user_name"];
    const char* dbUserId = doc["db_user_id"];

    if (command && strcmp(command, "ENROLL") == 0 && dbUserId && enrollCallback) {
      char msg[160];
      snprintf(msg, sizeof(msg), "Received ENROLL command for '%s' (DB ID: %s)", userName ? userName : "", dbUserId);
      displayLog("AWS IoT", msg);
      enrollCallback(userName, dbUserId);
    }
  }
}

void configureAwsCertificates() {
  if (certsConfigured) return;

  // Check if placeholder is still present
  if (strstr(AWS_CERT_CRT, "PASTE_YOUR_DEVICE_CERTIFICATE_HERE") != nullptr) {
    displayLog("AWS IoT", "WARNING: Device certificate not configured yet in secrets.h.");
    return;
  }

  displayLog("AWS IoT", "Configuring X.509 certificates for AWS IoT Core...");
  netClientTls.setCACert(AWS_CERT_CA); // Full CA chain: Amazon Root CA 1 + Amazon RSA 2048 M01
  netClientTls.setCertificate(AWS_CERT_CRT);
  netClientTls.setPrivateKey(AWS_CERT_PRIVATE);
  certsConfigured = true;
  displayLog("AWS IoT", "X.509 certificates loaded successfully into TLS engine.");
}

void networkInit(EnrollCommandCallback onEnrollCmd) {
  enrollCallback = onEnrollCmd;

  char startMsg[80];
  snprintf(startMsg, sizeof(startMsg), "Connecting to Wi-Fi SSID '%s'...", WIFI_SSID);
  displayLog("WIFI", startMsg);

  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_SSID, WIFI_PASSWORD);

  // Allow up to 10 seconds for initial connection handshake
  int attempts = 0;
  while (WiFi.status() != WL_CONNECTED && attempts < 20) {
    delay(500);
    Serial.print(".");
    attempts++;
  }
  Serial.println();

  if (WiFi.status() == WL_CONNECTED) {
    wasWifiConnected = true;
    displayLog("WIFI", "========================================");
    displayLog("WIFI", "Wi-Fi Connected Successfully!");
    displayLog("WIFI", ("SSID:        " + String(WiFi.SSID())).c_str());
    displayLog("WIFI", ("IP Address:  " + WiFi.localIP().toString()).c_str());
    displayLog("WIFI", ("Gateway:     " + WiFi.gatewayIP().toString()).c_str());
    displayLog("WIFI", ("Subnet Mask: " + WiFi.subnetMask().toString()).c_str());
    displayLog("WIFI", ("Signal RSSI: " + String(WiFi.RSSI()) + " dBm").c_str());
    displayLog("WIFI", "========================================");
  } else {
    displayLog("WIFI", "Wi-Fi not connected yet. Will continue attempting in background...");
  }

  // Configure MQTT with AWS IoT Core endpoint & port 8883
  mqttClient.setServer(MQTT_BROKER, MQTT_PORT);
  mqttClient.setCallback(onMqttMessage);
  mqttClient.setBufferSize(2048);
  mqttClient.setKeepAlive(60);
  mqttClient.setSocketTimeout(15);      // 15 seconds PubSubClient socket timeout
  netClientTls.setTimeout(15000);       // 15,000 ms (15 seconds) TLS socket timeout

#if USE_TLS
  restClient.setInsecure();
#endif
}

void reconnectMqtt() {
  if (mqttClient.connected() || WiFi.status() != WL_CONNECTED) return;

  // Ensure certificates are loaded
  configureAwsCertificates();
  if (!certsConfigured) {
    return;
  }

  // Ensure NTP time is synced before TLS handshake with AWS IoT Core
  if (!timeIsSynced()) {
    displayLog("AWS IoT", "Waiting for NTP time sync before attempting TLS connection...");
    return;
  }

  // Ensure any previous broken TLS socket is cleanly closed
  netClientTls.stop();
  delay(50);

  // Print Wi-Fi status for confirmation
  char wifiStatus[96];
  snprintf(wifiStatus, sizeof(wifiStatus), "Wi-Fi Active: IP %s (RSSI: %d dBm)", WiFi.localIP().toString().c_str(), WiFi.RSSI());
  displayLog("WIFI", wifiStatus);

  char logBuf[128];
  snprintf(logBuf, sizeof(logBuf), "Connecting to AWS IoT Core (%s:%d) as '%s'...", MQTT_BROKER, MQTT_PORT, MQTT_CLIENT_ID);
  displayLog("AWS IoT", logBuf);

  if (mqttClient.connect(MQTT_CLIENT_ID)) {
    displayLog("AWS IoT", "SUCCESS: Connected to AWS IoT Core!");
    mqttClient.subscribe(TOPIC_ENROLL, 1);
    char subLog[64];
    snprintf(subLog, sizeof(subLog), "Subscribed to %s (QoS 1)", TOPIC_ENROLL);
    displayLog("AWS IoT", subLog);
    otaSubscribe(mqttClient);
    mqttReconnectInterval = 10000; // Reset backoff delay on success
  } else {
    netClientTls.stop(); // Cleanly close socket so next retry does not get dirty socket reset
    // Increase backoff delay up to 60 seconds to save AWS requests/bandwidth
    if (mqttReconnectInterval < 60000) {
      mqttReconnectInterval = min(mqttReconnectInterval * 2, (unsigned long)60000);
    }

    char errLog[180];
    char sslErrBuf[100] = {0};
    netClientTls.lastError(sslErrBuf, sizeof(sslErrBuf));
    int rcState = mqttClient.state();

    if (strlen(sslErrBuf) > 0) {
      snprintf(errLog, sizeof(errLog), "AWS IoT connect failed (rc=%d). SSL detail: %s", rcState, sslErrBuf);
    } else {
      snprintf(errLog, sizeof(errLog), "AWS IoT connect failed (rc=%d: socket/TLS handshake error). Retrying in %lu s...", rcState, mqttReconnectInterval / 1000);
    }
    displayLog("AWS IoT", errLog);
  }
}

void networkLoop() {
  bool isConnected = (WiFi.status() == WL_CONNECTED);

  // Monitor Wi-Fi state changes
  if (isConnected && !wasWifiConnected) {
    wasWifiConnected = true;
    displayLog("WIFI", "========================================");
    displayLog("WIFI", "Wi-Fi Connected Successfully!");
    displayLog("WIFI", ("SSID:        " + String(WiFi.SSID())).c_str());
    displayLog("WIFI", ("IP Address:  " + WiFi.localIP().toString()).c_str());
    displayLog("WIFI", ("Gateway:     " + WiFi.gatewayIP().toString()).c_str());
    displayLog("WIFI", ("Subnet Mask: " + WiFi.subnetMask().toString()).c_str());
    displayLog("WIFI", ("Signal RSSI: " + String(WiFi.RSSI()) + " dBm").c_str());
    displayLog("WIFI", "========================================");
  } else if (!isConnected && wasWifiConnected) {
    wasWifiConnected = false;
    displayLog("WIFI", "WARNING: Wi-Fi connection lost! Will attempt reconnect...");
  }

  // Maintain WiFi
  if (isConnected) {
    if (!ntpConfigured) {
      displayLog("NTP", "Synchronizing system clock via NTP (pool.ntp.org)...");
      sntp_set_time_sync_notification_cb(onNtpTimeSynced);
      configTime(TIMEZONE_OFFSET_SEC, DAYLIGHT_OFFSET_SEC, NTP_SERVER);
      ntpConfigured = true;
    }

    if (ntpRtcSyncPending) {
      ntpRtcSyncPending = false;
      if (rtcWriteFromSystemClock()) {
        displayLog("RTC", "Calibrated RTC clock from NTP network time.");
      }
    }

    if (ntpConfigured && !ntpLoggedSync && timeIsSynced()) {
      ntpLoggedSync = true;
      char ntpMsg[64];
      snprintf(ntpMsg, sizeof(ntpMsg), "Clock synced! Current time: %s", timeGetFormattedLocalTime().c_str());
      displayLog("NTP", ntpMsg);
    }

    // Maintain MQTT connection to AWS IoT Core with backoff
    if (!mqttClient.connected()) {
      if (millis() - lastMqttAttempt > mqttReconnectInterval) {
        lastMqttAttempt = millis();
        reconnectMqtt();
      }
      otaTick(mqttClient);
    } else {
      mqttClient.loop();
      otaTick(mqttClient);
    }
  } else {
    if (millis() - lastWifiAttempt > 8000) {
      lastWifiAttempt = millis();
      displayLog("WIFI", "Reconnecting to Wi-Fi...");
      WiFi.reconnect();
    }
  }
}

bool networkIsWiFiConnected() {
  return WiFi.status() == WL_CONNECTED;
}

bool networkIsMqttConnected() {
  return mqttClient.connected();
}

bool timeIsSynced() {
  time_t now = time(nullptr);
  return now > 1600000000; // After year 2020
}

String timeGetFormattedLocalTime() {
  time_t now = time(nullptr);
  if (now < 1600000000) {
    return "Time Syncing...";
  }

  struct tm timeinfo;
  localtime_r(&now, &timeinfo);

  char timeStr[17];
  strftime(timeStr, sizeof(timeStr), "%I:%M:%S %p", &timeinfo);
  return String(timeStr);
}

String timeGetIso8601Utc() {
  time_t now = time(nullptr);
  struct tm timeinfo;
  gmtime_r(&now, &timeinfo);

  char buf[30];
  strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &timeinfo);
  return String(buf);
}

void networkCheckOtaJobs() {
  otaPollJobs(mqttClient);
}

int networkPostPunch(int fingerprintId, const char* isoTimestamp, const char* syncStatus) {
  if (WiFi.status() != WL_CONNECTED) {
    return -1; // Offline
  }

  StaticJsonDocument<200> doc;
  doc["fingerprint_id"] = fingerprintId;
  doc["timestamp"] = isoTimestamp;
  doc["sync_status"] = syncStatus;

  // 1. Primary path: Publish punch to AWS IoT Core over MQTT
  if (!mqttClient.connected()) {
    reconnectMqtt();
  }

  if (mqttClient.connected()) {
    char mqttBuf[256];
    serializeJson(doc, mqttBuf, sizeof(mqttBuf));
    bool ok = mqttClient.publish(TOPIC_PUNCH, mqttBuf, false);
    if (ok) {
      mqttClient.loop();
      char logMsg[96];
      snprintf(logMsg, sizeof(logMsg), "Published PUNCH (ID #%d) to %s.", fingerprintId, TOPIC_PUNCH);
      displayLog("AWS IoT", logMsg);
      return 200;
    }
    displayLog("AWS IoT", "MQTT punch publish failed; falling back to local HTTP...");
  }

  // 2. Fallback: Direct HTTP POST to Backend REST API
  HTTPClient http;
  String url = String(USE_TLS ? "https://" : "http://") + BACKEND_HOST + ":" + String(BACKEND_PORT) + PUNCH_ENDPOINT;

  http.begin(restClient, url);
  http.addHeader("Content-Type", "application/json");
  http.addHeader("x-device-key", DEVICE_KEY);
  http.setTimeout(4000);

  String requestBody;
  serializeJson(doc, requestBody);

  int httpCode = http.POST(requestBody);
  http.end();

  return httpCode;
}

void networkPublishEnrollSuccess(int fingerprintId, const char* dbUserId) {
  // 1. Direct HTTP POST to Backend for guaranteed instantaneous database mapping
  if (WiFi.status() == WL_CONNECTED) {
    HTTPClient http;
    String url = String(USE_TLS ? "https://" : "http://") + BACKEND_HOST + ":" + String(BACKEND_PORT) + "/api/device/enroll-result";
    http.begin(restClient, url);
    http.addHeader("Content-Type", "application/json");
    http.addHeader("x-device-key", DEVICE_KEY);
    http.setTimeout(4000);

    StaticJsonDocument<200> httpDoc;
    httpDoc["status"] = "SUCCESS";
    httpDoc["fingerprint_id"] = fingerprintId;
    httpDoc["db_user_id"] = dbUserId;

    String body;
    serializeJson(httpDoc, body);
    int code = http.POST(body);
    http.end();

    char httpMsg[80];
    snprintf(httpMsg, sizeof(httpMsg), "HTTP enrollment result sent: HTTP %d", code);
    displayLog("BACKEND", httpMsg);
  }

  // 2. Publish to AWS IoT Core over MQTT
  if (!mqttClient.connected()) {
    displayLog("AWS IoT", "MQTT not connected. Re-establishing session before publishing result...");
    reconnectMqtt();
  }

  if (mqttClient.connected()) {
    StaticJsonDocument<256> doc;
    doc["status"] = "SUCCESS";
    doc["fingerprint_id"] = fingerprintId;
    doc["db_user_id"] = dbUserId;

    char buffer[256];
    serializeJson(doc, buffer, sizeof(buffer));

    bool ok = mqttClient.publish(TOPIC_ENROLL_RESULT, buffer, false);
    if (ok) {
      char logMsg[128];
      snprintf(logMsg, sizeof(logMsg), "Published ENROLL SUCCESS (ID #%d) to AWS IoT Core.", fingerprintId);
      displayLog("AWS IoT", logMsg);
      mqttClient.loop();
    }
  }
}

void networkPublishEnrollFailed(const char* dbUserId, const char* reason) {
  if (WiFi.status() == WL_CONNECTED) {
    HTTPClient http;
    String url = String(USE_TLS ? "https://" : "http://") + BACKEND_HOST + ":" + String(BACKEND_PORT) + "/api/device/enroll-result";
    http.begin(restClient, url);
    http.addHeader("Content-Type", "application/json");
    http.addHeader("x-device-key", DEVICE_KEY);
    http.setTimeout(4000);

    StaticJsonDocument<200> httpDoc;
    httpDoc["status"] = "FAILED";
    httpDoc["db_user_id"] = dbUserId;
    httpDoc["reason"] = reason ? reason : "Unknown error";

    String body;
    serializeJson(httpDoc, body);
    http.POST(body);
    http.end();
  }

  if (!mqttClient.connected()) {
    reconnectMqtt();
  }

  if (mqttClient.connected()) {
    StaticJsonDocument<256> doc;
    doc["status"] = "FAILED";
    doc["db_user_id"] = dbUserId;
    doc["reason"] = reason ? reason : "Unknown error";

    char buffer[256];
    serializeJson(doc, buffer, sizeof(buffer));

    bool ok = mqttClient.publish(TOPIC_ENROLL_RESULT, buffer, false);
    if (ok) {
      displayLog("AWS IoT", "Published ENROLL FAILED result to AWS IoT Core.");
      mqttClient.loop();
    }
  }
}
