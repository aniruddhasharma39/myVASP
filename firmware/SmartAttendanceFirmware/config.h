#ifndef CONFIG_H
#define CONFIG_H

#include <Arduino.h>
#include "secrets.h"

// =========================================================================
// DISPLAY CONFIGURATION
// =========================================================================
// Set to true to enable the physical 16x2 I2C LCD (PCF8574 backpack).
#define USE_LCD true

#define I2C_SDA_PIN 21
#define I2C_SCL_PIN 22

// =========================================================================
// BUZZER & RTC CONFIGURATION
// =========================================================================
#define BUZZER_PIN    25
#define RTC_I2C_ADDR  0x68 // DS3231 / DS1307 sharing I2C (SDA=21, SCL=22)

// =========================================================================
// FIRMWARE VERSION & OTA (Use Minimal SPIFFS 1.9MB APP with OTA)
// =========================================================================
#define FW_VERSION "1.0.0"

// =========================================================================
// HARDWARE PINS - R307S FINGERPRINT SENSOR (UART2)
// =========================================================================
#define SENSOR_RX_PIN 26 // ESP32 GPIO18 connects to Sensor TX (Green wire)
#define SENSOR_TX_PIN 27 // ESP32 GPIO19 connects to Sensor RX (White wire)
#define SENSOR_BAUD   57600

// Hard cap of fingerprint slots (1 to 50)
#define MAX_FINGERPRINT_CAPACITY 50

// Cooldown to prevent accidental double-punching (in milliseconds)
#define SCAN_COOLDOWN_MS 5000

// =========================================================================
// WI-FI CONFIGURATION
// =========================================================================
#define WIFI_SSID     "SHARMAs"
#define WIFI_PASSWORD "06092022"

// =========================================================================
// BACKEND REST API CONFIGURATION
// =========================================================================
// Set to true for HTTPS / TLS, false for plain HTTP (local testing)
#define USE_TLS false

// Backend server IP or hostname (EC2 live backend)
#define BACKEND_HOST "13.234.106.118"
#define BACKEND_PORT 5001

// Device secret key sent in x-device-key header
#define DEVICE_KEY "esp32_device_secret_key_12345"

// Device Punch Endpoint
#define PUNCH_ENDPOINT "/api/device/punch"

// =========================================================================
// MQTT CONFIGURATION (AWS IoT Core)
// =========================================================================
// Uses endpoint and credentials defined in secrets.h
#define MQTT_BROKER    AWS_IOT_ENDPOINT
#define MQTT_PORT      AWS_IOT_PORT  // 8883 (MQTTS over TLS)
#define MQTT_CLIENT_ID AWS_THING_NAME

// MQTT Topics
#define TOPIC_ENROLL        "attendance/enroll"
#define TOPIC_ENROLL_RESULT "attendance/enroll/result"
#define TOPIC_PUNCH         "attendance/punch"

// =========================================================================
// TIME / NTP CONFIGURATION (Asia/Kolkata)
// =========================================================================
#define NTP_SERVER "pool.ntp.org"
// UTC + 5h30m = 5.5 * 3600 = 19800 seconds
#define TIMEZONE_OFFSET_SEC 19800
#define DAYLIGHT_OFFSET_SEC 0

#endif // CONFIG_H
