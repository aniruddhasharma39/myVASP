#ifndef FINGERPRINT_MANAGER_H
#define FINGERPRINT_MANAGER_H

#include <Arduino.h>
#include <Adafruit_Fingerprint.h>
#include "config.h"

extern Adafruit_Fingerprint fingerSensor;

bool fingerprintInit();
int  fingerprintFindFirstFreeSlot();
bool fingerprintEnroll(const char* userName, const char* dbUserId, int& outSlotId, String& outReason);
int  fingerprintScanMatch(int& confidence);
bool fingerprintDelete(int slot);
bool fingerprintEmptyDatabase();
int  fingerprintGetCount();
void fingerprintListSlots();
uint8_t fingerprintMatchBuffers(uint16_t& matchScore);

#endif // FINGERPRINT_MANAGER_H

