#ifndef NETWORK_MANAGER_H
#define NETWORK_MANAGER_H

#include <Arduino.h>
#include <WiFi.h>
#include <PubSubClient.h>
#include "config.h"

typedef void (*EnrollCommandCallback)(const char* userName, const char* dbUserId);

void networkInit(EnrollCommandCallback onEnrollCmd);
void networkLoop();
void reconnectMqtt();
bool networkIsWiFiConnected();
bool networkIsMqttConnected();

// NTP & Time Helpers
bool   timeIsSynced();
String timeGetFormattedLocalTime();
String timeGetIso8601Utc();

// HTTP REST Punch
int networkPostPunch(int fingerprintId, const char* isoTimestamp, const char* syncStatus);

// MQTT Publish & OTA
void networkPublishEnrollSuccess(int fingerprintId, const char* dbUserId);
void networkPublishEnrollFailed(const char* dbUserId, const char* reason);
void networkCheckOtaJobs();

#endif // NETWORK_MANAGER_H

