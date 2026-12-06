/*
 * Standalone Bring-Up Sketch 2: R307S Fingerprint Sensor Handshake & Template Count
 * 
 * Hardware Connections:
 *   ESP32 NodeMCU-32S    <--->    R307S Fingerprint Sensor
 *   GPIO 16 (RX2)        <--->    Sensor TX (Green wire typically)
 *   GPIO 17 (TX2)        <--->    Sensor RX (White wire typically)
 *   VIN / 5V             <--->    Sensor VCC (Red wire)
 *   GND                  <--->    Sensor GND (Black wire)
 * 
 * Required Arduino Library:
 *   - "Adafruit Fingerprint Sensor Library" by Adafruit (install via Arduino Library Manager)
 */

#include <Arduino.h>
#include <Adafruit_Fingerprint.h>

#define SENSOR_RX_PIN 16 // ESP32 GPIO 16 connects to Sensor TX
#define SENSOR_TX_PIN 17 // ESP32 GPIO 17 connects to Sensor RX
#define SENSOR_BAUD   57600

// UART2 hardware serial on ESP32
HardwareSerial mySerial(2);
Adafruit_Fingerprint finger = Adafruit_Fingerprint(&mySerial);

// =========================================================================
// DISPLAY LAYER (Serial 16x2 Boxed Output)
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

void setup() {
  Serial.begin(115200);
  delay(1000);
  Serial.println("\n==================================================");
  Serial.println("  R307S Fingerprint Sensor Handshake Test");
  Serial.println("==================================================");

  displayPrint("Fingerprint Test", "Initializing...");

  // Initialize UART2 for R307S
  mySerial.begin(SENSOR_BAUD, SERIAL_8N1, SENSOR_RX_PIN, SENSOR_TX_PIN);

  // Initialize Adafruit Fingerprint driver
  finger.begin(SENSOR_BAUD);

  delay(500);

  // 1. Password Verification Handshake
  Serial.println("[SENSOR] Verifying sensor communication password...");
  if (finger.verifyPassword()) {
    Serial.println("[SENSOR] SUCCESS: Handshake verified with R307S sensor!");
    displayPrint("Sensor Found!", "Handshake OK");
  } else {
    Serial.println("[SENSOR] ERROR: Could not find or communicate with fingerprint sensor.");
    Serial.println("[SENSOR] Please check wiring: Sensor TX->GPIO16, Sensor RX->GPIO17, VCC->5V, GND->GND.");
    displayPrint("Sensor Error", "Check Wiring");
    while (1) {
      delay(1000);
    }
  }

  delay(2000);

  // 2. Read Sensor Parameters
  Serial.println("\n[SENSOR] Reading sensor parameters:");
  finger.getParameters();
  Serial.printf("  - Status code   : 0x%02X\n", finger.status_reg);
  Serial.printf("  - System ID     : 0x%04X\n", finger.system_id);
  Serial.printf("  - Library size  : %d slots\n", finger.capacity);
  Serial.printf("  - Security level: %d\n", finger.security_level);
  Serial.printf("  - Device address: 0x%08X\n", finger.device_addr);
  Serial.printf("  - Packet length : %d bytes\n", finger.packet_len);
  Serial.printf("  - Baud rate multiplier: %d (%d baud)\n", finger.baud_rate, finger.baud_rate * 9600);

  // 3. Read Stored Template Count
  finger.getTemplateCount();
  Serial.println("--------------------------------------------------");
  Serial.printf("[SENSOR] Stored Fingerprint Templates: %d / %d\n", finger.templateCount, finger.capacity);
  Serial.println("--------------------------------------------------");

  char countMsg[17];
  snprintf(countMsg, sizeof(countMsg), "Templates: %d", finger.templateCount);
  displayPrint("Sensor Ready", countMsg);
}

void loop() {
  // Periodically refresh and show template count
  delay(10000);
  finger.getTemplateCount();
  char countMsg[17];
  snprintf(countMsg, sizeof(countMsg), "Templates: %d", finger.templateCount);
  displayPrint("R307S Connected", countMsg);
  Serial.printf("[SENSOR] Heartbeat: Stored template count = %d\n", finger.templateCount);
}

