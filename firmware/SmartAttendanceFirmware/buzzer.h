#ifndef BUZZER_H
#define BUZZER_H

#include <Arduino.h>
#include "config.h"

void buzzerInit();
void buzzerStartup();
void buzzerSuccess();
void buzzerError();
void buzzerEnrollStep();

#endif // BUZZER_H
