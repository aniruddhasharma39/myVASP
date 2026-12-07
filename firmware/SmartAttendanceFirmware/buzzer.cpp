#include "buzzer.h"

void buzzerInit() {
  pinMode(BUZZER_PIN, OUTPUT);
  digitalWrite(BUZZER_PIN, LOW);
}

void buzzerStartup() {
  tone(BUZZER_PIN, 1400, 70);
  delay(90);
  tone(BUZZER_PIN, 1900, 90);
  delay(100);
  noTone(BUZZER_PIN);
}

void buzzerSuccess() {
  // Pleasant two-tone rising chime for valid punch / enrollment
  tone(BUZZER_PIN, 1200, 90);
  delay(100);
  tone(BUZZER_PIN, 1850, 150);
  delay(160);
  noTone(BUZZER_PIN);
}

void buzzerError() {
  // Distinct low double-tone alert for unrecognized finger / error
  tone(BUZZER_PIN, 420, 140);
  delay(170);
  tone(BUZZER_PIN, 300, 220);
  delay(230);
  noTone(BUZZER_PIN);
}

void buzzerEnrollStep() {
  tone(BUZZER_PIN, 1600, 60);
  delay(70);
  noTone(BUZZER_PIN);
}
