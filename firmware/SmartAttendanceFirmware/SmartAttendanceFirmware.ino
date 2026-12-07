/*
 * Smart Fingerprint Attendance System - ESP32 Firmware
 * 
 * Target Board: ESP32 NodeMCU-32S (38-pin)
 * Hardware:
 *   - Fingerprint Sensor: R307S on UART2 (GPIO 16 RX2, GPIO 17 TX2 at 57600 baud)
 *   - Display Layer: 16x2 Boxed output to Serial Monitor (115200 baud).
 *     Ready for 16x2 I2C LCD backpack (PCF8574) by setting USE_LCD to true in config.h.
 *   - Storage: LittleFS on internal flash for offline queue.
 *   - Communication:
 *       - HTTP REST: POST /api/device/punch with x-device-key
 *       - MQTT: attendance/enroll and attendance/enroll/result for mapping
 *       - NTP: Network Time Protocol (Asia/Kolkata)
 */

#include <Arduino.h>
#include "config.h"
#include "buzzer.h"
#include "display.h"
#include "offline_storage.h"
#include "fingerprint_manager.h"
#include "network_manager.h"
#include "ota_manager.h"
#include "rtc_manager.h"

// State tracking for double-punch prevention
int lastPunchedFpId = -1;
unsigned long lastPunchTime = 0;

// Idle display ticker
unsigned long lastIdleUpdate = 0;

// Offline sync timer
unsigned long lastSyncAttempt = 0;

// Enrollment request state
bool isEnrollmentPending = false;
String pendingEnrollName = "";
String pendingEnrollUserId = "";

// Callback invoked when MQTT receives an ENROLL command
void onEnrollCommandReceived(const char* userName, const char* dbUserId) {
  isEnrollmentPending = true;
  pendingEnrollName = userName ? userName : "Employee";
  pendingEnrollUserId = dbUserId ? dbUserId : "";
}

// Callback invoked by offline storage sync helper to POST records
bool postSyncRecord(int fpId, const char* timestamp) {
  int httpCode = networkPostPunch(fpId, timestamp, "OFFLINE_SYNCED");
  // Server returns 200 when stored, or 404 for unknown ID. Both confirm receipt.
  if (httpCode == 200 || httpCode == 404) {
    char msg[64];
    snprintf(msg, sizeof(msg), "Synced offline record: ID %d (HTTP %d)", fpId, httpCode);
    displayLog("SYNC", msg);
    return true;
  }
  return false;
}

// Interactive Serial Monitor command interpreter
void handleSerialCommands() {
  if (!Serial.available()) return;

  String cmd = Serial.readStringUntil('\n');
  cmd.trim();
  if (cmd.length() == 0) return;

  String upperCmd = cmd;
  upperCmd.toUpperCase();

  Serial.println();
  Serial.print("[CMD] Received: ");
  Serial.println(cmd);

  if (upperCmd == "HELP" || upperCmd == "?") {
    Serial.println("==========================================");
    Serial.println("      SERIAL MONITOR COMMAND LIST         ");
    Serial.println("==========================================");
    Serial.println(" STATUS        : Print Wi-Fi, AWS IoT & Sensor state");
    Serial.println(" ENROLL <name> : Register user fingerprint (e.g. ENROLL Aniruddha)");
    Serial.println(" RECONNECT     : Force immediate AWS IoT reconnect");
    Serial.println(" RESET         : Reboot ESP32 hardware");
    Serial.println(" CLEAR         : Erase ALL stored fingerprints");
    Serial.println(" DELETE <id>   : Delete slot # (e.g. DELETE 1)");
    Serial.println(" COUNT         : Show count of enrolled prints");
    Serial.println(" SLOTS         : List which slots (1-50) have saved fingerprints");
    Serial.println(" SECURITY <1-5>: Set sensor security level (1=Easiest match, 5=Strict)");
    Serial.println(" VERIFY <id>   : Run deep biometric diagnostic scan on slot (e.g. VERIFY 1)");
    Serial.println(" TEST          : Send test punch to backend API");
    Serial.println(" HELP or ?     : Show this menu");
    Serial.println("==========================================");
  }
  else if (upperCmd == "STATUS") {
    Serial.println("----- SYSTEM STATUS -----");
    Serial.printf(" Wi-Fi Status   : %s (IP: %s, RSSI: %d dBm)\n",
      networkIsWiFiConnected() ? "CONNECTED" : "DISCONNECTED",
      WiFi.localIP().toString().c_str(), WiFi.RSSI());
    Serial.printf(" AWS IoT Core   : %s (Broker: %s:%d)\n",
      networkIsMqttConnected() ? "CONNECTED" : "DISCONNECTED",
      MQTT_BROKER, MQTT_PORT);
    Serial.printf(" Sensor Enrolled: %d / %d slots\n",
      fingerprintGetCount(), MAX_FINGERPRINT_CAPACITY);
    fingerSensor.getParameters();
    Serial.printf(" Security Level : %d (1=Easiest match/Lowest rejection, 5=Strictest)\n",
      fingerSensor.security_level);
    Serial.printf(" Backend Target : http://%s:%d%s\n",
      BACKEND_HOST, BACKEND_PORT, PUNCH_ENDPOINT);
    Serial.printf(" System Clock   : %s\n",
      timeGetFormattedLocalTime().c_str());
    Serial.println("-------------------------");
  }
  else if (upperCmd.startsWith("SECURITY ")) {
    int lvl = upperCmd.substring(9).toInt();
    if (lvl >= 1 && lvl <= 5) {
      uint8_t res = fingerSensor.setSecurityLevel(lvl);
      if (res == FINGERPRINT_OK) {
        Serial.printf("[CMD] SUCCESS: Sensor security level set to %d\n", lvl);
      } else {
        Serial.printf("[CMD] ERROR: Failed to set security level (code 0x%02X)\n", res);
      }
    } else {
      Serial.println("[CMD] Usage: SECURITY <1-5> (1 = Lowest rejection / Easiest match)");
    }
  }
  else if (upperCmd == "RECONNECT") {
    Serial.println("[CMD] Forcing AWS IoT reconnection attempt...");
    reconnectMqtt();
  }
  else if (upperCmd == "RESET" || upperCmd == "REBOOT") {
    Serial.println("[CMD] Rebooting ESP32 hardware now...");
    Serial.flush();
    delay(500);
    ESP.restart();
  }
  else if (upperCmd == "CLEAR" || upperCmd == "ERASE") {
    Serial.println("[CMD] Erasing ALL fingerprint models from sensor...");
    if (fingerprintEmptyDatabase()) {
      Serial.println("[CMD] SUCCESS: Sensor database cleared (0 templates).");
      displayPrint("Memory Cleared", "Templates: 0");
    } else {
      Serial.println("[CMD] ERROR: Failed to empty sensor database.");
    }
  }
  else if (upperCmd.startsWith("DELETE ")) {
    int slot = upperCmd.substring(7).toInt();
    if (slot >= 1 && slot <= MAX_FINGERPRINT_CAPACITY) {
      if (fingerprintDelete(slot)) {
        Serial.printf("[CMD] SUCCESS: Deleted fingerprint at slot #%d\n", slot);
      } else {
        Serial.printf("[CMD] ERROR: Could not delete slot #%d\n", slot);
      }
    } else {
      Serial.println("[CMD] Invalid slot number (1 - 50). Usage: DELETE <id>");
    }
  }
  else if (upperCmd == "COUNT") {
    int cnt = fingerprintGetCount();
    Serial.printf("[CMD] Sensor templates stored: %d / %d\n", cnt, MAX_FINGERPRINT_CAPACITY);
  }
  else if (upperCmd == "SLOTS" || upperCmd == "PRINTS") {
    fingerprintListSlots();
  }
  else if (upperCmd.startsWith("VERIFY")) {
    int slot = upperCmd.substring(6).toInt();
    if (slot < 1) slot = 1;
    Serial.printf("\n[VERIFY] === BIOMETRIC DIAGNOSTIC SCAN (Testing Slot #%d) ===\n", slot);
    fingerSensor.getParameters();
    Serial.printf("[VERIFY] Sensor Status: 0x%04X, Stored: %d, Security Level: %d\n", 
                  fingerSensor.status_reg, fingerprintGetCount(), fingerSensor.security_level);
    
    uint8_t chk = fingerSensor.loadModel(slot);
    if (chk == FINGERPRINT_OK) {
      Serial.printf("[VERIFY] Slot #%d load test: OK (Valid model exists in flash)\n", slot);
    } else {
      Serial.printf("[VERIFY] Slot #%d load test: FAILED (code 0x%02X). Slot is empty!\n", slot, chk);
    }

    Serial.println("[VERIFY] Place your finger FLAT and FIRMLY on the center of the sensor prism now...");
    unsigned long start = millis();
    bool featuresExtracted = false;
    uint8_t tz1 = 0xFF;
    uint8_t tz2 = 0xFF;

    while (millis() - start < 15000) {
      uint8_t p = fingerSensor.getImage();
      if (p == FINGERPRINT_OK) {
        // Finger detected! Wait 150ms for finger skin to settle and flatten under firm pressure
        delay(150);
        p = fingerSensor.getImage(); // Capture settled image
        
        tz2 = fingerSensor.image2Tz(2); // Convert to CharBuffer 2
        tz1 = fingerSensor.image2Tz(1); // Convert to CharBuffer 1

        if (tz2 == FINGERPRINT_OK || tz1 == FINGERPRINT_OK) {
          featuresExtracted = true;
          Serial.printf("[VERIFY] 1. Image captured! Feature extraction OK (tz1: 0x%02X, tz2: 0x%02X)\n", tz1, tz2);
          break;
        } else {
          Serial.printf("[VERIFY] Feature extraction code: 0x%02X (Press finger flatter and firmer on center)...\n", tz2);
          delay(400);
        }
      }
      delay(50);
    }

    if (!featuresExtracted) {
      Serial.println("[VERIFY] Timed out or could not extract clean features. Wipe prism clean and try again.");
    } else {
      // FastSearch: compare live character file (CharBuffer 1) against stored templates
      uint8_t p = fingerSensor.fingerFastSearch();
      Serial.printf("[VERIFY] 2. fingerFastSearch() => code: 0x%02X, ID: #%d, Confidence: %d\n",
                    p, fingerSensor.fingerID, fingerSensor.confidence);

      if (p == FINGERPRINT_OK) {
        int matchedId = (fingerSensor.fingerID == 0) ? 1 : fingerSensor.fingerID;
        Serial.printf("[VERIFY] >>> MATCH! Sensor identified finger as Slot #%d (Conf: %d)\n",
                      matchedId, fingerSensor.confidence);
      } else {
        Serial.printf("[VERIFY] >>> NOT MATCHED (code 0x%02X). Sensor cannot recognize this finger.\n", p);
        Serial.println("[VERIFY]     >>> ACTION: Try your THUMB. Lick fingertip lightly before pressing.");
        Serial.println("[VERIFY]     >>> ACTION: If thumb also fails, try another person's finger.");
      }
    }
    Serial.println("[VERIFY] ======================================================\n");
  }
  else if (upperCmd.startsWith("DUMP")) {
    int slot = upperCmd.substring(5).toInt();
    if (slot < 1) slot = 1;
    Serial.printf("\n[DUMP] Checking Slot #%d in flash...\n", slot);
    uint8_t res = fingerSensor.loadModel(slot);
    if (res == FINGERPRINT_OK) {
      Serial.printf("[DUMP] Slot #%d contains a VALID template model in flash!\n", slot);
    } else {
      Serial.printf("[DUMP] Slot #%d is EMPTY or corrupted (code 0x%02X)!\n", slot, res);
    }
    Serial.println("[DUMP] ======================================\n");
  }
  else if (upperCmd.startsWith("ENROLL") || upperCmd.startsWith("REGISTER")) {
    String target = "";
    if (upperCmd.startsWith("REGISTER") && upperCmd.length() > 8) {
      target = cmd.substring(8);
      target.trim();
    } else if (upperCmd.startsWith("ENROLL") && upperCmd.length() > 6) {
      target = cmd.substring(6);
      target.trim();
    }

    if (target.length() == 0) {
      target = "System Administrator";
    }

    Serial.printf("[CMD] Initiating direct registration for '%s'...\n", target.c_str());
    Serial.println("[CMD] Follow prompts on the LCD / Serial Monitor:");
    Serial.println("      1. Place finger on optical prism");
    Serial.println("      2. Remove finger when prompted");
    Serial.println("      3. Place SAME finger again firmly to complete mapping");
    
    pendingEnrollName = target;
    pendingEnrollUserId = target;
    isEnrollmentPending = true;
  }
  else if (upperCmd == "TEST") {
    Serial.println("[CMD] Testing backend punch HTTP request...");
    String ts = timeGetIso8601Utc();
    int code = networkPostPunch(1, ts.c_str(), "LIVE_TEST");
    Serial.printf("[CMD] Backend HTTP Response: %d\n", code);
  }
  else if (upperCmd == "RTC") {
    Serial.printf("[RTC] Status: %s | Local: %s\n", rtcGetStatusString().c_str(), timeGetFormattedLocalTime().c_str());
  }
  else if (upperCmd == "OTA" || upperCmd == "OTA_CHECK") {
    Serial.println("[CMD] Polling AWS IoT Jobs for OTA update...");
    networkCheckOtaJobs();
  }
  else {
    Serial.printf("[CMD] Unknown command '%s'. Type 'HELP' for available commands.\n", cmd.c_str());
  }
}

void setup() {
  // 0. OTA rollback / trial boot check (must run first)
  otaBootCheck();

  // 1. Initialize Buzzer & Display Layer
  buzzerInit();
  displayInit();
  displayPrint("SmartAttendance", "FW v" FW_VERSION);
  delay(800);

  // 2. Initialize RTC Clock (shared I2C GPIO 21/22) for immediate offline timekeeping
  rtcInit();

  // 3. Initialize LittleFS Storage
  storageInit();

  // 4. Initialize R307S Sensor
  if (!fingerprintInit()) {
    buzzerError();
    displayPrint("Sensor Error", "Check Wiring!");
    while (1) {
      delay(1000);
    }
  }

  // 5. Initialize Network (WiFi, MQTT, OTA Jobs & NTP)
  networkInit(onEnrollCommandReceived);

  buzzerStartup();
  displayPrint("SmartAttendance", "System Ready");
  delay(1000);
}

void loop() {
  // 0. Process interactive Serial Monitor commands
  handleSerialCommands();

  // 1. Handle background network (WiFi & MQTT reconnects)
  networkLoop();

  // 2. Handle MQTT Enrollment if requested by Admin
  if (isEnrollmentPending) {
    displayLog("ENROLL", "Processing pending enrollment request...");
    int assignedSlot = -1;
    String failureReason = "";

    bool success = fingerprintEnroll(
      pendingEnrollName.c_str(),
      pendingEnrollUserId.c_str(),
      assignedSlot,
      failureReason
    );

    if (success) {
      networkPublishEnrollSuccess(assignedSlot, pendingEnrollUserId.c_str());
    } else {
      networkPublishEnrollFailed(pendingEnrollUserId.c_str(), failureReason.c_str());
    }

    isEnrollmentPending = false;
    lastIdleUpdate = 0; // Force immediate idle redraw
  }

  // 3. Check Fingerprint Sensor for Attendance Punch
  int confidence = 0;
  int scanResult = fingerprintScanMatch(confidence);

  if (scanResult > 0) {
    // A valid template was matched (scanResult = fingerprint ID)
    unsigned long nowMs = millis();

    // Prevent double punch if scanned again within 5 seconds
    if (scanResult == lastPunchedFpId && (nowMs - lastPunchTime < SCAN_COOLDOWN_MS)) {
      displayLog("PUNCH", "Ignored repeated scan within 5 seconds.");
    } else {
      lastPunchedFpId = scanResult;
      lastPunchTime = nowMs;

      String timestampUtc = timeGetIso8601Utc();
      char punchLog[80];
      snprintf(punchLog, sizeof(punchLog), "Fingerprint matched: ID #%d (Conf: %d)", scanResult, confidence);
      displayLog("PUNCH", punchLog);

      // Instant UI & Buzzer acknowledgement - zero wait for employee
      buzzerSuccess();
      char punchAck[17];
      snprintf(punchAck, sizeof(punchAck), "Punch Saved #%d", scanResult);
      displayPrint("Attendance OK", punchAck);

      if (networkIsWiFiConnected()) {
        // Attempt LIVE POST to backend in background
        int httpCode = networkPostPunch(scanResult, timestampUtc.c_str(), "LIVE");

        if (httpCode == 200 || httpCode == 201) {
          displayLog("PUNCH", "Success: Recorded by server.");
        } else if (httpCode == 404) {
          // Cloud mapping pending; cloud will match when user is mapped
          displayLog("PUNCH", "Notice: Fingerprint ID mapped on cloud asynchronously.");
        } else {
          // Server unreachable or transient network error: save offline queue
          storageAppend(scanResult, timestampUtc.c_str());
          displayLog("PUNCH", "Server unreachable. Stored punch to offline queue.");
        }
      } else {
        // WiFi is completely offline: store locally
        storageAppend(scanResult, timestampUtc.c_str());
        displayLog("PUNCH", "WiFi disconnected. Stored punch to offline queue.");
      }

      delay(2500);
      lastIdleUpdate = 0; // Force idle screen refresh
    }
  } else if (scanResult == -2) {
    // Finger was placed on sensor, but no match found in memory
    buzzerError();
    displayPrint("Not Recognised", "Try Again");
    displayLog("PUNCH", "Fingerprint not recognized.");
    delay(2000);
    lastIdleUpdate = 0;
  }

  // 4. Background Sync: Upload offline logs when WiFi is connected
  if (networkIsWiFiConnected() && (millis() - lastSyncAttempt > 10000)) {
    lastSyncAttempt = millis();
    if (storageHasPendingRecords()) {
      displayLog("SYNC", "WiFi active: processing queued offline punches...");
      storageProcessSync(postSyncRecord);
    }
  }

  // 5. Normal Idle Display (Time + Ready to Scan)
  if (millis() - lastIdleUpdate > 1000) {
    lastIdleUpdate = millis();
    String currentTimeStr = timeGetFormattedLocalTime();
    displayPrint(currentTimeStr.c_str(), "Ready to Scan");
  }

  // 6. Smooth LCD text scrolling update
  displayUpdateScroll();

  delay(50);
}

