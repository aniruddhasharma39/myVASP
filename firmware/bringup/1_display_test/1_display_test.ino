/*
 * Standalone Bring-Up Sketch 1: Display Layer & I2C Scanner
 * 
 * Target Board: ESP32 NodeMCU-32S
 * Hardware:
 *   - Serial Monitor at 115200 baud
 *   - Optional 16x2 I2C LCD (PCF8574) on SDA: GPIO 21, SCL: GPIO 22
 * 
 * Behavior:
 *   - USE_LCD is false by default: Every message prints as a 16x2 boxed screen on Serial.
 *   - When USE_LCD is true: Scans I2C bus, auto-detects 0x27 or 0x3F, and mirrors output to LCD.
 *   - If LCD is not attached or USE_LCD is false, it never touches I2C and runs purely on Serial.
 */

#include <Arduino.h>
#include <Wire.h>

// Set to true once the PCF8574 I2C backpack is fitted to the 16x2 LCD
#define USE_LCD false

#define I2C_SDA_PIN 21
#define I2C_SCL_PIN 22

// Optional LCD library inclusion (install "LiquidCrystal_I2C" in Arduino Library Manager when ready)
#if USE_LCD
  #include <LiquidCrystal_I2C.h>
  LiquidCrystal_I2C* lcd = nullptr;
  uint8_t lcdAddress = 0;
#endif

// =========================================================================
// DISPLAY LAYER
// =========================================================================

void displayInit() {
  Serial.begin(115200);
  delay(500);
  Serial.println("\n[SYSTEM] Booting Display Layer Bring-up Test...");

#if USE_LCD
  Serial.println("[DISPLAY] Scanning I2C bus on SDA=21, SCL=22...");
  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN);
  
  // Scan for LCD backpack address (typically 0x27 or 0x3F)
  for (uint8_t addr = 1; addr < 127; addr++) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {
      Serial.printf("[I2C SCAN] Found device at address 0x%02X\n", addr);
      if (addr == 0x27 || addr == 0x3F) {
        lcdAddress = addr;
      }
    }
  }

  if (lcdAddress != 0) {
    Serial.printf("[DISPLAY] LCD backpack detected at 0x%02X. Initializing LCD...\n", lcdAddress);
    lcd = new LiquidCrystal_I2C(lcdAddress, 16, 2);
    lcd->init();
    lcd->backlight();
    lcd->clear();
  } else {
    Serial.println("[DISPLAY] No 16x2 LCD backpack detected. Falling back to Serial only.");
  }
#else
  Serial.println("[DISPLAY] USE_LCD is false. Running in Serial Monitor boxed display mode.");
#endif
}

/**
 * Format and render two 16-character lines through the display layer
 */
void displayPrint(const char* line1, const char* line2) {
  char buf1[17];
  char buf2[17];

  // Truncate or pad line 1 to exactly 16 characters
  snprintf(buf1, sizeof(buf1), "%-16.16s", line1 ? line1 : "");
  // Truncate or pad line 2 to exactly 16 characters
  snprintf(buf2, sizeof(buf2), "%-16.16s", line2 ? line2 : "");

  // 1. Always print boxed 16x2 screen to Serial Monitor
  Serial.println("+----------------+");
  Serial.printf("|%s|\n", buf1);
  Serial.printf("|%s|\n", buf2);
  Serial.println("+----------------+");

#if USE_LCD
  // 2. If LCD is enabled and available, draw on physical LCD
  if (lcd != nullptr) {
    lcd->setCursor(0, 0);
    lcd->print(buf1);
    lcd->setCursor(0, 1);
    lcd->print(buf2);
  }
#endif
}

// =========================================================================
// MAIN SETUP & LOOP
// =========================================================================

void setup() {
  displayInit();
  
  // Test Screen 1: Hello
  displayPrint(" SmartAttendance", "  Display Ready ");
  delay(3000);
}

int screenCounter = 0;

void loop() {
  screenCounter++;

  if (screenCounter % 3 == 1) {
    displayPrint("Current Time:", "10:30:15 IST");
    Serial.println("[EVENT] Status updated: Normal Idle Display");
  } else if (screenCounter % 3 == 2) {
    displayPrint("Employee Scan:", "Place Finger...");
    Serial.println("[EVENT] Prompt: Waiting for scan");
  } else {
    displayPrint("System Online", "WiFi: Connected");
    Serial.println("[EVENT] Network: Online");
  }

  delay(3000);
}

