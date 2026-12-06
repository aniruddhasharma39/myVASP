#ifndef DISPLAY_H
#define DISPLAY_H

#include <Arduino.h>
#include <Wire.h>
#include "config.h"

#if USE_LCD
  #include <LiquidCrystal_I2C.h>
  extern LiquidCrystal_I2C* lcdDevice;
  extern uint8_t lcdFoundAddress;
#endif

void displayInit();
void displayPrint(const char* line1, const char* line2);
void displayUpdateScroll(); // Called in loop() for smooth scrolling of long text
void displayLog(const char* tag, const char* message);

#endif // DISPLAY_H
