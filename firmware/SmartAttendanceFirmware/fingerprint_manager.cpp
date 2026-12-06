#include "fingerprint_manager.h"
#include "display.h"
#include "network_manager.h"

HardwareSerial sensorSerial(2);
Adafruit_Fingerprint fingerSensor = Adafruit_Fingerprint(&sensorSerial);

bool fingerprintInit() {
  displayLog("SENSOR", "Initializing R307S UART2 at 57600 baud...");
  sensorSerial.begin(SENSOR_BAUD, SERIAL_8N1, SENSOR_RX_PIN, SENSOR_TX_PIN);
  fingerSensor.begin(SENSOR_BAUD);

  delay(500);

  if (fingerSensor.verifyPassword()) {
    displayLog("SENSOR", "R307S Password Handshake Verified successfully.");
    fingerSensor.getParameters();
    // Do not overwrite fingerSensor.capacity so hardware search uses native partition
    fingerSensor.getTemplateCount();
    char msg[96];
    snprintf(msg, sizeof(msg), "Templates stored: %d / %d (Hardware Search Scope: 1-%d slots)", 
             fingerSensor.templateCount, MAX_FINGERPRINT_CAPACITY, MAX_FINGERPRINT_CAPACITY);
    displayLog("SENSOR", msg);
    return true;
  } else {
    displayLog("SENSOR", "ERROR: Could not verify sensor password. Check wiring!");
    return false;
  }
}

int fingerprintFindFirstFreeSlot() {
  for (int slot = 1; slot <= MAX_FINGERPRINT_CAPACITY; slot++) {
    uint8_t res = fingerSensor.loadModel(slot);
    if (res != FINGERPRINT_OK) {
      // Slot is empty
      return slot;
    }
  }
  return -1; // All 50 slots occupied
}

/**
 * 2-Scan Enrollment process with 30-second timeout
 */
bool fingerprintEnroll(const char* userName, const char* dbUserId, int& outSlotId, String& outReason) {
  int freeSlot = fingerprintFindFirstFreeSlot();
  if (freeSlot < 1) {
    outReason = "Fingerprint capacity reached (max 50 users)";
    displayPrint("Enroll Failed", "Cap Reached (50)");
    return false;
  }

  char nameLine[17];
  snprintf(nameLine, sizeof(nameLine), "%-16.16s", userName ? userName : "New Employee");

  displayLog("ENROLL", "Starting enrollment. 30s timeout active...");
  displayPrint(nameLine, "Place Finger");

  unsigned long startTime = millis();
  int p = -1;

  // Clear serial buffer
  while (sensorSerial.available()) sensorSerial.read();

  // --- Scan 1: Wait for finger, with quality retry loop ---
  displayLog("ENROLL", "Scan 1: Waiting for firm finger placement...");
  uint8_t tz1 = 0xFF;
  while (tz1 != FINGERPRINT_OK) {
    if (millis() - startTime > 30000) {
      outReason = "Enrollment timed out after 30 seconds";
      displayPrint("Enroll Timed Out", "No Finger Seen");
      delay(2000);
      return false;
    }
    p = fingerSensor.getImage();
    networkLoop();
    if (p != FINGERPRINT_OK) { delay(50); continue; }

    // Finger detected: wait for it to settle fully flat on glass
    delay(200);
    p = fingerSensor.getImage(); // Re-capture after settling
    if (p != FINGERPRINT_OK) { delay(50); continue; }

    tz1 = fingerSensor.image2Tz(1);
    if (tz1 != FINGERPRINT_OK) {
      displayPrint(nameLine, "Press Harder!");
      char qMsg[64];
      snprintf(qMsg, sizeof(qMsg), "Scan 1 image quality low (0x%02X). Press FLAT & HARD.", tz1);
      displayLog("ENROLL", qMsg);
      // Wait for finger to lift before retrying
      while (fingerSensor.getImage() != FINGERPRINT_NOFINGER) { delay(50); }
      delay(400);
      displayPrint(nameLine, "Place Finger");
    }
  }
  displayLog("ENROLL", "Scan 1 OK! Good quality image captured.");

  // --- Prompt removal ---
  displayPrint(nameLine, "Remove Finger");
  delay(1000);
  while (fingerSensor.getImage() != FINGERPRINT_NOFINGER) {
    networkLoop();
    delay(50);
  }
  delay(300);

  // --- Scan 2: Wait for same finger, with quality retry loop ---
  displayLog("ENROLL", "Scan 2: Place same finger again...");
  displayPrint(nameLine, "Place Same Again");
  startTime = millis();
  uint8_t tz2 = 0xFF;
  while (tz2 != FINGERPRINT_OK) {
    if (millis() - startTime > 30000) {
      outReason = "Timed out waiting for second scan";
      displayPrint("Enroll Timed Out", "Scan 2 Missing");
      delay(2000);
      return false;
    }
    p = fingerSensor.getImage();
    networkLoop();
    if (p != FINGERPRINT_OK) { delay(50); continue; }

    // Finger detected: wait for it to settle
    delay(200);
    p = fingerSensor.getImage(); // Re-capture after settling
    if (p != FINGERPRINT_OK) { delay(50); continue; }

    tz2 = fingerSensor.image2Tz(2);
    if (tz2 != FINGERPRINT_OK) {
      displayPrint(nameLine, "Press Harder!");
      char qMsg[64];
      snprintf(qMsg, sizeof(qMsg), "Scan 2 image quality low (0x%02X). Press FLAT & HARD.", tz2);
      displayLog("ENROLL", qMsg);
      while (fingerSensor.getImage() != FINGERPRINT_NOFINGER) { delay(50); }
      delay(400);
      displayPrint(nameLine, "Place Same Again");
    }
  }
  displayLog("ENROLL", "Scan 2 OK! Good quality image captured.");

  // --- Create intermediate model from Scan 1 + Scan 2 ---
  // This merges them into Buffer 1 (the base template)
  p = fingerSensor.createModel();
  if (p != FINGERPRINT_OK) {
    outReason = (p == FINGERPRINT_ENROLLMISMATCH) ? "Scans 1+2 did not match - use same finger!" : "Model creation failed";
    displayPrint("Enroll Error", "Mismatch 1+2!");
    delay(2500);
    return false;
  }
  displayLog("ENROLL", "Scan 1+2 merged. Now capturing Scan 3 for richer template...");

  // --- Scan 3: Merge again for a 3-sample template ---
  // After createModel, Buffer1 = merged template. 
  // Now get a 3rd scan into Buffer2 and merge again.
  displayPrint(nameLine, "Remove Finger");
  delay(800);
  while (fingerSensor.getImage() != FINGERPRINT_NOFINGER) { networkLoop(); delay(50); }
  delay(300);

  displayPrint(nameLine, "Place 3rd Time!");
  displayLog("ENROLL", "Scan 3: Place same finger a third time...");
  startTime = millis();
  uint8_t tz3 = 0xFF;
  while (tz3 != FINGERPRINT_OK) {
    if (millis() - startTime > 20000) {
      displayLog("ENROLL", "Scan 3 timed out — using 2-scan template only.");
      break;
    }
    p = fingerSensor.getImage();
    networkLoop();
    if (p != FINGERPRINT_OK) { delay(50); continue; }
    delay(200);
    p = fingerSensor.getImage();
    if (p != FINGERPRINT_OK) { delay(50); continue; }

    tz3 = fingerSensor.image2Tz(2);  // Scan 3 goes into Buffer 2
    if (tz3 != FINGERPRINT_OK) {
      char qMsg[64];
      snprintf(qMsg, sizeof(qMsg), "Scan 3 quality low (0x%02X). Press FLAT & HARD.", tz3);
      displayLog("ENROLL", qMsg);
      while (fingerSensor.getImage() != FINGERPRINT_NOFINGER) { delay(50); }
      delay(300);
      displayPrint(nameLine, "Place 3rd Time!");
    }
  }

  // If we got a 3rd scan, merge it with the existing combined template in Buffer1
  if (tz3 == FINGERPRINT_OK) {
    uint8_t merge3 = fingerSensor.createModel();
    if (merge3 == FINGERPRINT_OK) {
      displayLog("ENROLL", "Scan 3 merged! 3-scan template ready.");
    } else {
      displayLog("ENROLL", "Scan 3 merge skipped (different placement). Using 2-scan template.");
    }
  }

  // --- Store the final merged model ---
  p = fingerSensor.storeModel(freeSlot);
  if (p != FINGERPRINT_OK) {
    outReason = "Failed to store template in sensor memory";
    displayPrint("Enroll Error", "Store Failed");
    delay(2000);
    return false;
  }
  displayLog("ENROLL", "Template stored in flash. Self-verification skipped (optical sensor).");
  outSlotId = freeSlot;
  char succMsg[17];
  snprintf(succMsg, sizeof(succMsg), "Assigned ID #%d", freeSlot);
  displayPrint("Enroll Success!", succMsg);
  delay(2500);
  return true;
}


// Direct 1-to-1 match between CharBuffer 1 and CharBuffer 2 using opcode 0x03 (PS_Match)
uint8_t fingerprintMatchBuffers(uint16_t& matchScore) {
  uint8_t cmd[] = { 0x03 };
  Adafruit_Fingerprint_Packet packet(FINGERPRINT_COMMANDPACKET, sizeof(cmd), cmd);
  fingerSensor.writeStructuredPacket(packet);
  if (fingerSensor.getStructuredPacket(&packet) != FINGERPRINT_OK) {
    return FINGERPRINT_PACKETRECIEVEERR;
  }
  if (packet.type != FINGERPRINT_ACKPACKET) {
    return FINGERPRINT_PACKETRECIEVEERR;
  }
  uint8_t code = packet.data[0];
  if (code == FINGERPRINT_OK) {
    matchScore = ((uint16_t)packet.data[1] << 8) | packet.data[2];
  } else {
    matchScore = 0;
  }
  return code;
}

/**
 * Scan for a finger match. Returns matched fingerprint ID or -1 (no finger) or -2 (not recognized)
 * Uses FastSearch (CharBuffer 1 character file vs stored template library) — the ONLY correct method.
 */
int fingerprintScanMatch(int& confidence) {
  while (sensorSerial.available()) sensorSerial.read();

  uint8_t p = fingerSensor.getImage();
  if (p == FINGERPRINT_NOFINGER) return -1;
  if (p != FINGERPRINT_OK) return -1;

  // Wait 150ms for finger skin to fully flatten against the prism
  delay(150);
  p = fingerSensor.getImage();
  if (p != FINGERPRINT_OK) return -1;

  displayLog("PUNCH", "Finger detected! Extracting features...");

  // Convert live scan into CharBuffer 1 (required for fingerFastSearch)
  uint8_t tz = fingerSensor.image2Tz(1);
  if (tz != FINGERPRINT_OK) {
    // Retry once after a brief re-capture
    delay(80);
    p = fingerSensor.getImage();
    if (p == FINGERPRINT_OK) tz = fingerSensor.image2Tz(1);
  }
  if (tz != FINGERPRINT_OK) {
    char errMsg[64];
    snprintf(errMsg, sizeof(errMsg), "Poor image (0x%02X). Clean glass, press flat.", tz);
    displayLog("PUNCH", errMsg);
    return -2;
  }

  // FastSearch: compare CharBuffer 1 character file against stored template library
  p = fingerSensor.fingerFastSearch();
  char dbg[100];
  snprintf(dbg, sizeof(dbg), "FastSearch => code=0x%02X fingerID=%d conf=%d",
           p, fingerSensor.fingerID, fingerSensor.confidence);
  displayLog("PUNCH", dbg);

  if (p == FINGERPRINT_OK && fingerSensor.fingerID >= 0) {
    int matchedId = (fingerSensor.fingerID == 0) ? 1 : fingerSensor.fingerID;
    if (matchedId >= 1 && matchedId <= MAX_FINGERPRINT_CAPACITY) {
      confidence = fingerSensor.confidence;
      char succLog[80];
      snprintf(succLog, sizeof(succLog), "Match! ID #%d Confidence: %d", matchedId, fingerSensor.confidence);
      displayLog("PUNCH", succLog);
      return matchedId;
    }
  }

  // Fallback: standard fingerSearch (searches full capacity range)
  uint8_t sp = fingerSensor.fingerSearch();
  snprintf(dbg, sizeof(dbg), "fingerSearch => code=0x%02X fingerID=%d conf=%d",
           sp, fingerSensor.fingerID, fingerSensor.confidence);
  displayLog("PUNCH", dbg);

  if (sp == FINGERPRINT_OK && fingerSensor.fingerID >= 0) {
    int matchedId = (fingerSensor.fingerID == 0) ? 1 : fingerSensor.fingerID;
    if (matchedId >= 1 && matchedId <= MAX_FINGERPRINT_CAPACITY) {
      confidence = fingerSensor.confidence;
      char succLog[80];
      snprintf(succLog, sizeof(succLog), "Match via Search! ID #%d Confidence: %d", matchedId, fingerSensor.confidence);
      displayLog("PUNCH", succLog);
      return matchedId;
    }
  }

  char failLog[80];
  snprintf(failLog, sizeof(failLog), "Fingerprint not found (FastSearch=0x%02X, Search=0x%02X).", p, sp);
  displayLog("PUNCH", failLog);
  return -2;
}

void fingerprintListSlots() {
  Serial.println("\n--- Fingerprint Storage Check (Slots 1-50) ---");
  int count = 0;
  for (int slot = 1; slot <= MAX_FINGERPRINT_CAPACITY; slot++) {
    uint8_t res = fingerSensor.loadModel(slot);
    if (res == FINGERPRINT_OK) {
      Serial.printf("  [SLOT #%02d] -> OCCUPIED (Template Valid)\n", slot);
      count++;
    }
  }
  Serial.printf("Total occupied slots: %d / %d\n", count, MAX_FINGERPRINT_CAPACITY);
  Serial.println("----------------------------------------------\n");
}

bool fingerprintDelete(int slot) {
  if (slot < 1 || slot > MAX_FINGERPRINT_CAPACITY) return false;
  uint8_t p = fingerSensor.deleteModel(slot);
  return (p == FINGERPRINT_OK);
}

bool fingerprintEmptyDatabase() {
  uint8_t p = fingerSensor.emptyDatabase();
  return (p == FINGERPRINT_OK);
}

int fingerprintGetCount() {
  fingerSensor.getTemplateCount();
  return fingerSensor.templateCount;
}
