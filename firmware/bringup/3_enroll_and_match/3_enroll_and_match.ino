/*
 * Standalone Bring-Up Sketch 3: Enroll One Finger and Match It
 * 
 * Target Board: ESP32 NodeMCU-32S
 * Hardware:
 *   - R307S Fingerprint Sensor on GPIO 16 (RX2) and GPIO 17 (TX2) at 57600 baud
 *   - Display Layer: 16x2 Boxed output on Serial Monitor (115200 baud)
 * 
 * Required Library:
 *   - "Adafruit Fingerprint Sensor Library" (install via Arduino Library Manager)
 * 
 * Workflow:
 *   Phase 1: Enrolls a finger to slot #1 (takes 2 scans of the same finger).
 *   Phase 2: Enters continuous matching mode and displays matched ID and confidence.
 */

#include <Arduino.h>
#include <Adafruit_Fingerprint.h>

#define SENSOR_RX_PIN 16
#define SENSOR_TX_PIN 17
#define SENSOR_BAUD   57600

HardwareSerial mySerial(2);
Adafruit_Fingerprint finger = Adafruit_Fingerprint(&mySerial);

// =========================================================================
// DISPLAY LAYER (16x2 Boxed Output on Serial Monitor)
// =========================================================================
void displayPrint(const char* line1, const char* line2) {
  char buf1[17];
  char buf2[17];
  snprintf(buf1, sizeof(buf1), "%-16.16s", line1 ? line1 : "");
  snprintf(buf2, sizeof(buf2), "%-16.16s", line2 ? line2 : "");

  Serial.println("+----------------+");
  Serial.printf("|%s|\n", buf1);
  Serial.printf("|%s|\n", buf2);
  Serial.println("+----------------+");
}

// =========================================================================
// ENROLLMENT HELPER
// =========================================================================
bool enrollFingerprint(uint16_t id) {
  int p = -1;
  char lineBuf[17];
  snprintf(lineBuf, sizeof(lineBuf), "Enroll ID: #%d", id);

  // --- Scan 1 ---
  displayPrint(lineBuf, "Place Finger");
  Serial.printf("\n[ENROLL] Step 1: Place finger on sensor for ID #%d...\n", id);

  while (p != FINGERPRINT_OK) {
    p = finger.getImage();
    if (p == FINGERPRINT_OK) {
      Serial.println("[ENROLL] Image 1 captured.");
    } else if (p == FINGERPRINT_NOFINGER) {
      delay(50);
    } else {
      Serial.printf("[ENROLL] Image error code: 0x%02X\n", p);
    }
  }

  p = finger.image2Tz(1);
  if (p != FINGERPRINT_OK) {
    displayPrint("Enroll Failed", "Image Convert 1");
    Serial.println("[ENROLL] Failed to convert Image 1.");
    return false;
  }

  // --- Prompt to remove finger ---
  displayPrint(lineBuf, "Remove Finger");
  Serial.println("[ENROLL] Remove finger from sensor...");
  delay(1000);
  p = 0;
  while (p != FINGERPRINT_NOFINGER) {
    p = finger.getImage();
    delay(50);
  }

  // --- Scan 2 ---
  displayPrint(lineBuf, "Place Same Again");
  Serial.println("[ENROLL] Step 2: Place SAME finger again on sensor...");

  p = -1;
  while (p != FINGERPRINT_OK) {
    p = finger.getImage();
    if (p == FINGERPRINT_OK) {
      Serial.println("[ENROLL] Image 2 captured.");
    } else if (p == FINGERPRINT_NOFINGER) {
      delay(50);
    }
  }

  p = finger.image2Tz(2);
  if (p != FINGERPRINT_OK) {
    displayPrint("Enroll Failed", "Image Convert 2");
    Serial.println("[ENROLL] Failed to convert Image 2.");
    return false;
  }

  // --- Create Model ---
  Serial.println("[ENROLL] Creating model from both scans...");
  p = finger.createModel();
  if (p == FINGERPRINT_OK) {
    Serial.println("[ENROLL] Prints matched successfully!");
  } else if (p == FINGERPRINT_ENROLLMISMATCH) {
    displayPrint("Enroll Failed", "Prints Mismatched");
    Serial.println("[ENROLL] Error: Scans did not match each other.");
    return false;
  } else {
    displayPrint("Enroll Failed", "Model Error");
    Serial.printf("[ENROLL] Model creation error code: 0x%02X\n", p);
    return false;
  }

  // --- Store Model ---
  Serial.printf("[ENROLL] Storing model to Slot #%d...\n", id);
  p = finger.storeModel(id);
  if (p == FINGERPRINT_OK) {
    char successBuf[17];
    snprintf(successBuf, sizeof(successBuf), "Saved Slot #%d", id);
    displayPrint("Enroll Success!", successBuf);
    Serial.printf("[ENROLL] SUCCESS: Fingerprint stored at ID #%d!\n", id);
    return true;
  } else {
    displayPrint("Enroll Failed", "Storage Error");
    Serial.printf("[ENROLL] Error storing model: 0x%02X\n", p);
    return false;
  }
}

// =========================================================================
// MATCHING HELPER
// =========================================================================
void matchFingerprint() {
  uint8_t p = finger.getImage();
  if (p == FINGERPRINT_NOFINGER) {
    return; // No finger placed
  }

  if (p != FINGERPRINT_OK) {
    return;
  }

  // Convert image to char buffer 1
  p = finger.image2Tz();
  if (p != FINGERPRINT_OK) {
    displayPrint("Scan Error", "Try Again");
    delay(1000);
    return;
  }

  // Search database for match
  p = finger.fingerSearch();
  if (p == FINGERPRINT_OK) {
    char line1[17];
    char line2[17];
    snprintf(line1, sizeof(line1), "Match Found!");
    snprintf(line2, sizeof(line2), "ID:#%d Conf:%d", finger.fingerID, finger.confidence);
    displayPrint(line1, line2);

    Serial.println("\n--------------------------------------------------");
    Serial.printf("[MATCH] MATCH FOUND! ID: #%d (Confidence: %d)\n", finger.fingerID, finger.confidence);
    Serial.println("--------------------------------------------------");
    delay(2500);
    displayPrint("Ready to Scan", "Place Finger...");
  } else if (p == FINGERPRINT_NOTFOUND) {
    displayPrint("Not Recognised", "Try Again");
    Serial.println("[MATCH] Fingerprint NOT recognised in database.");
    delay(2000);
    displayPrint("Ready to Scan", "Place Finger...");
  } else {
    Serial.printf("[MATCH] Search error code: 0x%02X\n", p);
  }
}

// =========================================================================
// SETUP & LOOP
// =========================================================================
void setup() {
  Serial.begin(115200);
  delay(1000);
  Serial.println("\n==================================================");
  Serial.println("  R307S Enroll & Match Standalone Test");
  Serial.println("==================================================");

  displayPrint("Fingerprint Test", "Starting...");

  mySerial.begin(SENSOR_BAUD, SERIAL_8N1, SENSOR_RX_PIN, SENSOR_TX_PIN);
  finger.begin(SENSOR_BAUD);
  delay(500);

  if (!finger.verifyPassword()) {
    displayPrint("Sensor Error", "Check Wiring");
    Serial.println("[ERROR] Sensor not found. Please verify wiring.");
    while (1) delay(1000);
  }

  Serial.println("[SENSOR] Sensor connected OK.");
  finger.getTemplateCount();
  Serial.printf("[SENSOR] Current stored templates: %d\n", finger.templateCount);

  // Enroll slot #1 for testing
  uint16_t testSlot = 1;
  Serial.printf("\n[ACTION] Starting enrollment for Slot #%d...\n", testSlot);
  bool enrolled = enrollFingerprint(testSlot);

  if (enrolled) {
    Serial.println("\n[INFO] Enrollment test finished. Now entering Match Mode.");
  } else {
    Serial.println("\n[WARN] Enrollment did not succeed. Still entering Match Mode to test existing templates.");
  }

  delay(2000);
  displayPrint("Ready to Scan", "Place Finger...");
}

void loop() {
  matchFingerprint();
  delay(100);
}

