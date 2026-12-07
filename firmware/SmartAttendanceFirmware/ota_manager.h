#ifndef OTA_MANAGER_H
#define OTA_MANAGER_H

#include <Arduino.h>
#include <PubSubClient.h>
#include "config.h"

void otaBootCheck();
void otaSubscribe(PubSubClient& mqttClient);
void otaOnMqttMessage(PubSubClient& mqttClient, const char* topic, const byte* payload, unsigned int length);
void otaTick(PubSubClient& mqttClient);
void otaPollJobs(PubSubClient& mqttClient);

#endif // OTA_MANAGER_H
