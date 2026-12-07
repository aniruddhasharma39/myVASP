#include "rtc_manager.h"
#include "display.h"
#include <Wire.h>
#include <sys/time.h>
#include <time.h>

static bool _rtcFound = false;

static uint8_t bcdToDec(uint8_t val) {
  return ((val / 16) * 10) + (val % 16);
}

static uint8_t decToBcd(uint8_t val) {
  return ((val / 10) * 16) + (val % 10);
}

// Convert broken-down UTC time to Unix epoch (seconds since 1970-01-01)
static time_t makeUtcTime(int year, int month, int day, int hour, int minute, int second) {
  static const int daysBeforeMonth[] = { 0, 31, 59, 90, 120, 151, 181, 212, 243, 273, 304, 334 };
  if (year < 1970 || month < 1 || month > 12 || day < 1 || day > 31) return 0;

  long y = year - 1970;
  long leaps = (year - 1969) / 4 - (year - 1901) / 100 + (year - 1601) / 400;
  long days = y * 365 + leaps + daysBeforeMonth[month - 1] + (day - 1);
  bool isLeap = (year % 4 == 0 && (year % 100 != 0 || year % 400 == 0));
  if (isLeap && month > 2) days++;

  return (time_t)(days * 86400L + hour * 3600L + minute * 60L + second);
}

bool rtcInit() {
  // Ensure Asia/Kolkata timezone is active even before NTP/configTime runs
  setenv("TZ", "IST-5:30", 1);
  tzset();

  Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN);
  Wire.beginTransmission(RTC_I2C_ADDR);
  uint8_t err = Wire.endTransmission();

  if (err == 0) {
    _rtcFound = true;
    displayLog("RTC", "DS3231/DS1307 detected at I2C 0x68 (shared GPIO 21/22).");
    if (rtcSyncSystemClockFromRtc()) {
      displayLog("RTC", "System clock initialized offline from RTC battery backup.");
    } else {
      displayLog("RTC", "RTC time not set yet; will calibrate once NTP syncs.");
    }
    return true;
  }

  _rtcFound = false;
  displayLog("RTC", "WARNING: No RTC found at 0x68. Falling back to NTP when WiFi connects.");
  return false;
}

bool rtcIsPresent() {
  return _rtcFound;
}

bool rtcSyncSystemClockFromRtc() {
  if (!_rtcFound) return false;

  Wire.beginTransmission(RTC_I2C_ADDR);
  Wire.write(0x00);
  if (Wire.endTransmission() != 0) return false;

  if (Wire.requestFrom((uint8_t)RTC_I2C_ADDR, (uint8_t)7) != 7) return false;

  uint8_t sec   = bcdToDec(Wire.read() & 0x7F);
  uint8_t min   = bcdToDec(Wire.read() & 0x7F);
  uint8_t hour  = bcdToDec(Wire.read() & 0x3F);
  Wire.read(); // day of week (unused)
  uint8_t day   = bcdToDec(Wire.read() & 0x3F);
  uint8_t month = bcdToDec(Wire.read() & 0x1F);
  int year      = 2000 + bcdToDec(Wire.read());

  if (year < 2024 || year > 2099 || month < 1 || month > 12 || day < 1 || day > 31) {
    return false;
  }

  time_t utcEpoch = makeUtcTime(year, month, day, hour, min, sec);
  if (utcEpoch < 1704067200) return false; // Before 2024-01-01

  struct timeval tv = { .tv_sec = utcEpoch, .tv_usec = 0 };
  settimeofday(&tv, nullptr);
  return true;
}

bool rtcWriteFromSystemClock() {
  if (!_rtcFound) return false;
  time_t now = time(nullptr);
  if (now < 1704067200) return false;

  struct tm utcTm;
  gmtime_r(&now, &utcTm);

  Wire.beginTransmission(RTC_I2C_ADDR);
  Wire.write(0x00);
  Wire.write(decToBcd((uint8_t)utcTm.tm_sec));
  Wire.write(decToBcd((uint8_t)utcTm.tm_min));
  Wire.write(decToBcd((uint8_t)utcTm.tm_hour));
  Wire.write(decToBcd((uint8_t)(utcTm.tm_wday + 1)));
  Wire.write(decToBcd((uint8_t)utcTm.tm_mday));
  Wire.write(decToBcd((uint8_t)(utcTm.tm_mon + 1)));
  Wire.write(decToBcd((uint8_t)(utcTm.tm_year + 1900 - 2000)));
  return Wire.endTransmission() == 0;
}

String rtcGetStatusString() {
  if (!_rtcFound) return "Not Detected (0x68)";
  time_t now = time(nullptr);
  struct tm utcTm;
  gmtime_r(&now, &utcTm);
  char buf[40];
  snprintf(buf, sizeof(buf), "OK (UTC %04d-%02d-%02d %02d:%02d:%02d)",
           utcTm.tm_year + 1900, utcTm.tm_mon + 1, utcTm.tm_mday,
           utcTm.tm_hour, utcTm.tm_min, utcTm.tm_sec);
  return String(buf);
}
