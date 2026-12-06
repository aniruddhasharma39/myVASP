# ESP32 & R307S Hardware Bring-Up Sketches

Three standalone test sketches to verify hardware connections step-by-step in the Arduino IDE before building the full firmware.

---

## Hardware Wiring Reference

| ESP32 NodeMCU-32S Pin | Component / Pin | Notes |
|---|---|---|
| **GPIO 16 (RX2)** | R307S **TX** (Green wire) | UART2 Receiver |
| **GPIO 17 (TX2)** | R307S **RX** (White wire) | UART2 Transmitter |
| **VIN / 5V** | R307S **VCC** (Red wire) | 5V Power Supply |
| **GND** | R307S **GND** (Black wire) | Ground |
| **GPIO 21 (SDA)** | *(Future)* I2C Backpack SDA | Optional 16x2 LCD |
| **GPIO 22 (SCL)** | *(Future)* I2C Backpack SCL | Optional 16x2 LCD |

---

## Required Arduino IDE Libraries
Open **Arduino IDE $\rightarrow$ Tools $\rightarrow$ Manage Libraries...** and install:
1. **`Adafruit Fingerprint Sensor Library`** by Adafruit (Required for R307S)
2. **`LiquidCrystal_I2C`** by Frank de Brabander (Only needed once you fit the I2C LCD backpack)

---

## Bring-Up Sequence

### Sketch 1: Display Layer & I2C Scanner
**Path:** `firmware/bringup/1_display_test/1_display_test.ino`
- **Purpose:** Verifies the 16x2 boxed display on the Serial Monitor (115200 baud).
- **Behavior:** `USE_LCD` is `false` by default, so it runs purely on Serial Monitor. Once you fit the I2C backpack, changing `USE_LCD` to `true` activates the automatic I2C scan (0x27 / 0x3F) and mirrors output to the LCD.

### Sketch 2: Sensor Handshake & Template Count
**Path:** `firmware/bringup/2_sensor_handshake/2_sensor_handshake.ino`
- **Purpose:** Verifies ESP32 UART2 communication with the R307S sensor at 57600 baud.
- **Output:** Verifies the sensor password handshake, reads hardware parameters, and prints the count of currently stored fingerprint templates.

### Sketch 3: Enroll One Finger and Match
**Path:** `firmware/bringup/3_enroll_and_match/3_enroll_and_match.ino`
- **Purpose:** Performs a complete 2-scan enrollment to Slot #1, then transitions into continuous matching mode.
- **Output:** When a finger is placed, prints the matched ID and confidence score in a boxed 16x2 display on the Serial Monitor.

