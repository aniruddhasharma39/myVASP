#include "display.h"

#if USE_LCD
  LiquidCrystal_I2C* lcdDevice = nullptr;
  uint8_t lcdFoundAddress = 0;
#endif

// Smooth scrolling state per row
struct RowScrollState {
  String text = "";
  int pos = 0;
  unsigned long lastStepTime = 0;
  unsigned long pauseUntil = 0;
  bool isPausingAtEnd = false;
};

static RowScrollState row1State;
static RowScrollState row2State;

// Track what was last drawn to prevent LCD flicker
static String lastDrawnLine1 = "";
static String lastDrawnLine2 = "";

// Track last serial clock print to prevent serial monitor flooding
static String lastSerialLine1 = "";
static String lastSerialLine2 = "";
static unsigned long lastSerialPrintTime = 0;

const unsigned long SCROLL_SPEED_MS = 350;       // Milliseconds per character shift
const unsigned long SCROLL_PAUSE_START_MS = 1500; // Pause at beginning before scrolling
const unsigned long SCROLL_PAUSE_END_MS = 1500;   // Pause at end so user can finish reading

void displayInit() {
  Serial.begin(115200);
  delay(500);
  Serial.println();
  Serial.println(F("\n=========================================="));
  Serial.println(F("  ESP32 SMART ATTENDANCE FIRMWARE BOOT   "));
  Serial.println(F("=========================================="));
  displayLog("DISPLAY", "Display layer initialized at 115200 baud.");

#if USE_LCD
  displayLog("DISPLAY", "Scanning I2C bus for 16x2 LCD backpack (SDA=21, SCL=22)...");
  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN);

  // Scan standard I2C address range for PCF8574 (usually 0x27 or 0x3F)
  for (uint8_t addr = 0x08; addr <= 0x77; addr++) {
    Wire.beginTransmission(addr);
    if (Wire.endTransmission() == 0) {
      char foundMsg[64];
      snprintf(foundMsg, sizeof(foundMsg), "Found I2C device at 0x%02X", addr);
      displayLog("I2C SCAN", foundMsg);
      if (addr == 0x27 || addr == 0x3F || lcdFoundAddress == 0) {
        lcdFoundAddress = addr;
      }
    }
  }

  if (lcdFoundAddress != 0) {
    char logBuf[64];
    snprintf(logBuf, sizeof(logBuf), "Initializing 16x2 LCD at address 0x%02X...", lcdFoundAddress);
    displayLog("DISPLAY", logBuf);

    lcdDevice = new LiquidCrystal_I2C(lcdFoundAddress, 16, 2);
    lcdDevice->init();
    lcdDevice->backlight();
    lcdDevice->clear();
    displayLog("DISPLAY", "LCD initialized and backlight activated.");
  } else {
    displayLog("DISPLAY", "WARNING: No I2C LCD detected! Check SDA(21), SCL(22), VCC, GND.");
  }
#else
  displayLog("DISPLAY", "USE_LCD is false. Serial Monitor boxed display active.");
#endif
}

/**
 * Calculates a 16-character window with smooth start/end pause scrolling
 */
static String computeRowWindow(RowScrollState& state) {
  int len = state.text.length();

  // If text fits within 16 characters, pad with spaces and return
  if (len <= 16) {
    char buf[17];
    snprintf(buf, sizeof(buf), "%-16.16s", state.text.c_str());
    return String(buf);
  }

  // Text is longer than 16 characters -> smooth marquee scrolling
  unsigned long now = millis();

  // Handle start or end pause
  if (now < state.pauseUntil) {
    return state.text.substring(state.pos, state.pos + 16);
  }

  // Step scroll position
  if (now - state.lastStepTime >= SCROLL_SPEED_MS) {
    state.lastStepTime = now;

    if (state.isPausingAtEnd) {
      // Finished pausing at the end, restart from beginning
      state.pos = 0;
      state.isPausingAtEnd = false;
      state.pauseUntil = now + SCROLL_PAUSE_START_MS;
    } else {
      state.pos++;
      int maxPos = len - 16;
      if (state.pos >= maxPos) {
        state.pos = maxPos;
        state.isPausingAtEnd = true;
        state.pauseUntil = now + SCROLL_PAUSE_END_MS; // Pause at end
      }
    }
  }

  String win = state.text.substring(state.pos, min(len, state.pos + 16));
  while (win.length() < 16) {
    win += ' ';
  }
  return win;
}

void displayPrint(const char* line1, const char* line2) {
  String newLine1 = line1 ? String(line1) : "";
  String newLine2 = line2 ? String(line2) : "";

  // Reset row 1 if text changed
  if (newLine1 != row1State.text) {
    row1State.text = newLine1;
    row1State.pos = 0;
    row1State.lastStepTime = millis();
    row1State.pauseUntil = millis() + SCROLL_PAUSE_START_MS;
    row1State.isPausingAtEnd = false;
  }

  // Reset row 2 if text changed
  if (newLine2 != row2State.text) {
    row2State.text = newLine2;
    row2State.pos = 0;
    row2State.lastStepTime = millis();
    row2State.pauseUntil = millis() + SCROLL_PAUSE_START_MS;
    row2State.isPausingAtEnd = false;
  }

  String win1 = computeRowWindow(row1State);
  String win2 = computeRowWindow(row2State);

  // Render to physical LCD if content changed (avoids I2C flicker)
#if USE_LCD
  if (lcdDevice != nullptr) {
    if (win1 != lastDrawnLine1) {
      lcdDevice->setCursor(0, 0);
      lcdDevice->print(win1);
      lastDrawnLine1 = win1;
    }
    if (win2 != lastDrawnLine2) {
      lcdDevice->setCursor(0, 1);
      lcdDevice->print(win2);
      lastDrawnLine2 = win2;
    }
  }
#endif

  // Serial Monitor output:
  // Print box on content change, or at most once every 5 seconds for idle clock
  unsigned long now = millis();
  bool isIdleTick = (newLine2 == "Ready to Scan");
  bool shouldPrintSerial = (!isIdleTick && (newLine1 != lastSerialLine1 || newLine2 != lastSerialLine2)) ||
                           (isIdleTick && (now - lastSerialPrintTime >= 5000));

  if (shouldPrintSerial) {
    lastSerialLine1 = newLine1;
    lastSerialLine2 = newLine2;
    lastSerialPrintTime = now;

    Serial.println("+----------------+");
    Serial.printf("|%s|\n", win1.c_str());
    Serial.printf("|%s|\n", win2.c_str());
    Serial.println("+----------------+");
  }
}

void displayUpdateScroll() {
  // If either row is longer than 16 characters, update display window
  if (row1State.text.length() > 16 || row2State.text.length() > 16) {
    String win1 = computeRowWindow(row1State);
    String win2 = computeRowWindow(row2State);

#if USE_LCD
    if (lcdDevice != nullptr) {
      if (win1 != lastDrawnLine1) {
        lcdDevice->setCursor(0, 0);
        lcdDevice->print(win1);
        lastDrawnLine1 = win1;
      }
      if (win2 != lastDrawnLine2) {
        lcdDevice->setCursor(0, 1);
        lcdDevice->print(win2);
        lastDrawnLine2 = win2;
      }
    }
#endif
  }
}

void displayLog(const char* tag, const char* message) {
  Serial.printf("[%s] %s\n", tag ? tag : "LOG", message ? message : "");
}
