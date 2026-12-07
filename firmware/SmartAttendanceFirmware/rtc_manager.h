#ifndef RTC_MANAGER_H
#define RTC_MANAGER_H

#include <Arduino.h>
#include "config.h"

bool rtcInit();
bool rtcIsPresent();
bool rtcSyncSystemClockFromRtc();
bool rtcWriteFromSystemClock();
String rtcGetStatusString();

#endif // RTC_MANAGER_H
