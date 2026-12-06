# Smart Attendance System - Unified ESP32 Firmware

Complete C++ firmware for the ESP32 NodeMCU-32S and R307S optical fingerprint sensor, connected to **AWS IoT Core** via MQTTS (port 8883) with X.509 client certificates.

---

## Hardware Wiring

| ESP32 NodeMCU-32S | R307S Fingerprint Sensor | Notes |
|---|---|---|
| **GPIO 16 (RX2)** | **Green** wire (TX) | UART2 Receiver |
| **GPIO 17 (TX2)** | **White** wire (RX) | UART2 Transmitter |
| **VIN / 5V** | **Red** wire (VCC) | 5V Power Supply |
| **GND** | **Black** wire (GND) | Ground |
| **GPIO 21 (SDA)** | *(Future)* I2C SDA | 16x2 LCD Backpack |
| **GPIO 22 (SCL)** | *(Future)* I2C SCL | 16x2 LCD Backpack |

---

## AWS IoT Core Certificate Setup

ESP32 connects directly to AWS IoT Core over port 8883 using mutual TLS (mTLS). Follow these steps to obtain and configure your certificates:

### 1. Create a "Thing" in AWS IoT Core
1. Open the **AWS IoT Core Console**.
2. Go to **Manage $\rightarrow$ All devices $\rightarrow$ Things** and click **Create things**.
3. Choose **Create single thing**, name it `ESP32_Attendance_Device`, and click **Next**.
4. Choose **Auto-generate a new certificate (recommended)** and click **Next**.
5. Attach or create a policy (see Policy snippet below) and click **Create thing**.

### 2. Download the Files
Download the generated files to your PC:
- **Device certificate:** `xxxx-certificate.pem.crt`
- **Private key file:** `xxxx-private.pem.key`
*(Amazon Root CA 1 is already included in `secrets.h` for you).*

### 3. AWS IoT Policy
Ensure the attached IoT policy permits connect, publish, and subscribe:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": "iot:Connect",
      "Resource": "arn:aws:iot:*:*:client/ESP32_Attendance_Device"
    },
    {
      "Effect": "Allow",
      "Action": [
        "iot:Publish",
        "iot:Receive"
      ],
      "Resource": [
        "arn:aws:iot:*:*:topic/attendance/enroll",
        "arn:aws:iot:*:*:topic/attendance/enroll/result"
      ]
    },
    {
      "Effect": "Allow",
      "Action": "iot:Subscribe",
      "Resource": "arn:aws:iot:*:*:topicfilter/attendance/enroll"
    }
  ]
}
```

### 4. Paste into `secrets.h`
Open [`firmware/SmartAttendanceFirmware/secrets.h`](file:///c:/Users/PC/Desktop/myVasp/firmware/SmartAttendanceFirmware/secrets.h):
1. Set `AWS_IOT_ENDPOINT` to your endpoint (found under **AWS IoT Core $\rightarrow$ Settings**).
2. Open `xxxx-certificate.pem.crt` in Notepad, copy all text, and paste it inside `AWS_CERT_CRT`.
3. Open `xxxx-private.pem.key` in Notepad, copy all text, and paste it inside `AWS_CERT_PRIVATE`.

---

## Flashing Instructions

1. Install Arduino libraries:
   - **`Adafruit Fingerprint Sensor Library`**
   - **`PubSubClient`**
   - **`ArduinoJson`**
2. In [`config.h`](file:///c:/Users/PC/Desktop/myVasp/firmware/SmartAttendanceFirmware/config.h), enter your **`WIFI_SSID`**, **`WIFI_PASSWORD`**, and **`BACKEND_HOST`** (your PC's local Wi-Fi IP).
3. Connect ESP32 via USB and select **Tools $\rightarrow$ Board $\rightarrow$ NodeMCU-32S** and your **COM Port**.
4. Click **Upload** ($\rightarrow$).
5. Open **Serial Monitor** at **115200 baud** to view the live boxed 16x2 display and logs.
