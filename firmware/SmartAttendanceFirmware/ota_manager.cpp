#include "ota_manager.h"
#include "display.h"
#include <ArduinoJson.h>
#include <HTTPClient.h>
#include <Preferences.h>
#include <Update.h>
#include <WiFi.h>
#include <WiFiClientSecure.h>
#include <esp_ota_ops.h>
#include <esp_timer.h>
#include "mbedtls/md.h"

// Tunables matching LCGateOTA.ino
static const uint32_t OTA_CONFIRM_MS     = 300000; // 5 min to reconnect after OTA reboot
static const uint8_t  OTA_MAX_BOOT_TRIES = 3;      // unconfirmed boots before rollback
static const uint32_t JOBS_POLL_MS       = 900000; // safety poll every 15 min

static bool otaBusy = false;
static bool otaTrial = false;
static volatile bool otaRollbackRequested = false;
static esp_timer_handle_t otaConfirmTimer = nullptr;

static String jobId, jobRes, jobDet, jobVer;
static bool jobsWanted = false;
static uint32_t jobsLastPoll = 0;
static uint32_t jobUpdLastTry = 0;
static uint8_t jobUpdTries = 0;

static String jobsPrefix() {
  return String("$aws/things/") + MQTT_CLIENT_ID + "/jobs/";
}

static String otaHex(const uint8_t* h, size_t n) {
  String s;
  char b[3];
  for (size_t i = 0; i < n; i++) {
    snprintf(b, sizeof(b), "%02x", h[i]);
    s += b;
  }
  return s;
}

static void jobSave() {
  Preferences op;
  op.begin("ota", false);
  op.putString("jobid", jobId);
  op.putString("jobres", jobRes);
  op.putString("jobdet", jobDet);
  op.putString("jobver", jobVer);
  op.end();
}

static void jobClear() {
  jobId = "";
  jobRes = "";
  jobDet = "";
  jobVer = "";
  jobUpdTries = 0;
  Preferences op;
  op.begin("ota", false);
  op.remove("jobid");
  op.remove("jobres");
  op.remove("jobdet");
  op.remove("jobver");
  op.end();
}

static uint8_t otaAttempts(const String& jid) {
  if (!jid.length()) return 0;
  Preferences op;
  op.begin("ota", true);
  uint8_t n = (op.getString("attid", "") == jid) ? op.getUChar("att", 0) : 0;
  op.end();
  return n;
}

static void otaBumpAttempt(const String& jid) {
  if (!jid.length()) return;
  uint8_t n = otaAttempts(jid) + 1;
  Preferences op;
  op.begin("ota", false);
  op.putString("attid", jid);
  op.putUChar("att", n);
  op.end();
}

static void otaConfirmTimerCb(void*) {
  otaRollbackRequested = true;
}

static void otaStartConfirmTimer() {
  if (otaConfirmTimer) return;
  esp_timer_create_args_t args = {};
  args.callback = otaConfirmTimerCb;
  args.name = "ota_confirm";
  if (esp_timer_create(&args, &otaConfirmTimer) == ESP_OK) {
    esp_timer_start_once(otaConfirmTimer, (uint64_t)OTA_CONFIRM_MS * 1000ULL);
  }
}

static void otaStopConfirmTimer() {
  if (!otaConfirmTimer) return;
  esp_timer_stop(otaConfirmTimer);
  esp_timer_delete(otaConfirmTimer);
  otaConfirmTimer = nullptr;
}

void otaBootCheck() {
  Preferences op;
  op.begin("ota", false);
  jobId = op.getString("jobid", "");
  jobRes = op.getString("jobres", "");
  jobDet = op.getString("jobdet", "");
  jobVer = op.getString("jobver", "");

  const esp_partition_t* running = esp_ota_get_running_partition();
  esp_ota_img_states_t state = ESP_OTA_IMG_UNDEFINED;
  if (running && esp_ota_get_state_partition(running, &state) == ESP_OK &&
      state == ESP_OTA_IMG_PENDING_VERIFY) {
    uint8_t tries = op.getUChar("tries", 0) + 1;
    op.putUChar("tries", tries);
    op.end();

    char msg[96];
    snprintf(msg, sizeof(msg), "Trial firmware v%s (boot %u/%u)", FW_VERSION, tries, OTA_MAX_BOOT_TRIES);
    displayLog("OTA", msg);

    if (tries > OTA_MAX_BOOT_TRIES) {
      displayLog("OTA", "Max unconfirmed boots exceeded — rolling back!");
      op.begin("ota", false);
      op.putUChar("tries", 0);
      if (jobId.length()) {
        jobRes = "FAILED";
        jobDet = "rollback_max_boots";
        op.putString("jobres", jobRes);
        op.putString("jobdet", jobDet);
      }
      op.end();
      delay(200);
      esp_ota_mark_app_invalid_rollback_and_reboot();
      return;
    }
    otaTrial = true;
    otaStartConfirmTimer();
    return;
  }

  if (op.getUChar("tries", 0) != 0) op.putUChar("tries", 0);
  op.end();

  if (jobId.length() && jobRes.isEmpty()) {
    jobRes = "FAILED";
    jobDet = "interrupted_or_rolled_back";
    jobSave();
  }
}

static bool jobPublishUpdate(PubSubClient& mqttClient) {
  if (!jobId.length() || !jobRes.length() || !mqttClient.connected()) return false;
  String topic = jobsPrefix() + jobId + "/update";
  StaticJsonDocument<256> doc;
  doc["status"] = jobRes;
  JsonObject det = doc.createNestedObject("statusDetails");
  det["version"] = FW_VERSION;
  if (jobDet.length()) det["detail"] = jobDet;

  char buf[256];
  serializeJson(doc, buf, sizeof(buf));
  return mqttClient.publish(topic.c_str(), buf);
}

void otaPollJobs(PubSubClient& mqttClient) {
  if (!mqttClient.connected() || otaBusy) return;
  String topic = jobsPrefix() + "start-next";
  if (mqttClient.publish(topic.c_str(), "{}")) {
    jobsLastPoll = millis();
    displayLog("OTA", "Polled AWS IoT Jobs (start-next).");
  }
}

void otaSubscribe(PubSubClient& mqttClient) {
  String pfx = jobsPrefix();
  mqttClient.subscribe((pfx + "start-next/accepted").c_str(), 1);
  mqttClient.subscribe((pfx + "notify-next").c_str(), 1);
  mqttClient.subscribe((pfx + "+/update/accepted").c_str(), 1);
  jobsWanted = true;
  displayLog("OTA", "Subscribed to AWS IoT Jobs OTA topics.");
}

static void performWifiOta(PubSubClient& mqttClient, const String& url, uint32_t expectedSize, const String& expectedSha256, const String& newVersion) {
  otaBusy = true;
  displayPrint("OTA Updating...", ("v" + newVersion).c_str());
  displayLog("OTA", ("Starting HTTPS OTA download -> v" + newVersion).c_str());

  // Disconnect MQTT cleanly to free TLS RAM during download
  mqttClient.disconnect();
  delay(100);

  WiFiClientSecure downloadClient;
  downloadClient.setInsecure();
  HTTPClient http;
  http.setFollowRedirects(HTTPC_STRICT_FOLLOW_REDIRECTS);
  http.setTimeout(20000);

  if (!http.begin(downloadClient, url)) {
    jobRes = "FAILED";
    jobDet = "http_begin_failed";
    jobSave();
    otaBusy = false;
    return;
  }

  int code = http.GET();
  if (code != HTTP_CODE_OK) {
    jobRes = "FAILED";
    jobDet = "http_status_" + String(code);
    jobSave();
    http.end();
    otaBusy = false;
    return;
  }

  int contentLen = http.getSize();
  uint32_t targetSize = (expectedSize > 0) ? expectedSize : (contentLen > 0 ? (uint32_t)contentLen : UPDATE_SIZE_UNKNOWN);
  if (expectedSize > 0 && contentLen > 0 && (uint32_t)contentLen != expectedSize) {
    jobRes = "FAILED";
    jobDet = "size_mismatch";
    jobSave();
    http.end();
    otaBusy = false;
    return;
  }

  if (!Update.begin(targetSize)) {
    jobRes = "FAILED";
    jobDet = "update_begin_failed";
    jobSave();
    http.end();
    otaBusy = false;
    return;
  }

  mbedtls_md_context_t shaCtx;
  mbedtls_md_init(&shaCtx);
  mbedtls_md_setup(&shaCtx, mbedtls_md_info_from_type(MBEDTLS_MD_SHA256), 0);
  mbedtls_md_starts(&shaCtx);

  WiFiClient* stream = http.getStreamPtr();
  uint8_t buf[1024];
  uint32_t written = 0;
  unsigned long lastDataMs = millis();

  while (http.connected() && (targetSize == UPDATE_SIZE_UNKNOWN || written < targetSize)) {
    size_t avail = stream->available();
    if (avail > 0) {
      size_t toRead = min(avail, sizeof(buf));
      int rd = stream->readBytes(buf, toRead);
      if (rd > 0) {
        if (Update.write(buf, rd) != (size_t)rd) {
          Update.abort();
          mbedtls_md_free(&shaCtx);
          jobRes = "FAILED";
          jobDet = "flash_write_err";
          jobSave();
          http.end();
          otaBusy = false;
          return;
        }
        mbedtls_md_update(&shaCtx, buf, rd);
        written += rd;
        lastDataMs = millis();
      }
    } else if (millis() - lastDataMs > 20000) {
      Update.abort();
      mbedtls_md_free(&shaCtx);
      jobRes = "FAILED";
      jobDet = "download_timeout";
      jobSave();
      http.end();
      otaBusy = false;
      return;
    } else {
      delay(10);
    }
  }
  http.end();

  uint8_t digest[32];
  mbedtls_md_finish(&shaCtx, digest);
  mbedtls_md_free(&shaCtx);
  String actualSha = otaHex(digest, 32);

  if (expectedSha256.length() == 64 && !actualSha.equalsIgnoreCase(expectedSha256)) {
    Update.abort();
    jobRes = "FAILED";
    jobDet = "sha256_mismatch";
    jobSave();
    otaBusy = false;
    displayLog("OTA", "ERROR: SHA-256 mismatch! Aborting OTA.");
    return;
  }

  if (!Update.end(true) || !Update.isFinished()) {
    jobRes = "FAILED";
    jobDet = "update_end_failed";
    jobSave();
    otaBusy = false;
    return;
  }

  displayLog("OTA", "Firmware verified & flashed! Rebooting into new slot...");
  displayPrint("OTA Complete!", "Rebooting...");
  delay(800);
  ESP.restart();
}

void otaOnMqttMessage(PubSubClient& mqttClient, const char* topic, const byte* payload, unsigned int length) {
  String t(topic);
  String pfx = jobsPrefix();
  if (!t.startsWith(pfx)) return;

  String sub = t.substring(pfx.length());
  if (sub.endsWith("/update/accepted")) {
    if (jobId.length() && jobRes.length()) {
      displayLog("OTA", ("Job " + jobId + " acknowledged by AWS (" + jobRes + ").").c_str());
      jobClear();
    }
    return;
  }

  if (sub == "notify-next") {
    jobsWanted = true;
    return;
  }

  if (sub == "start-next/accepted") {
    DynamicJsonDocument doc(2048);
    if (deserializeJson(doc, payload, length)) return;
    if (!doc.containsKey("execution")) return;

    JsonObject exec = doc["execution"];
    String jid = exec["jobId"] | "";
    JsonObject jdoc = exec["jobDocument"];
    if (!jid.length() || jdoc.isNull()) return;

    String op = jdoc["operation"] | "";
    String ver = jdoc["version"] | "";
    String url = jdoc["url"] | "";
    String sha = jdoc["sha256"] | "";
    uint32_t sz = jdoc["size"] | 0;

    if (op != "firmware_update" || !ver.length() || !url.length()) return;

    if (ver == FW_VERSION) {
      jobId = jid;
      jobVer = ver;
      jobRes = "SUCCEEDED";
      jobDet = "already_running_version";
      jobSave();
      jobPublishUpdate(mqttClient);
      return;
    }

    if (otaAttempts(jid) >= 3) {
      jobId = jid;
      jobVer = ver;
      jobRes = "FAILED";
      jobDet = "max_attempts_exceeded";
      jobSave();
      jobPublishUpdate(mqttClient);
      return;
    }

    otaBumpAttempt(jid);
    jobId = jid;
    jobVer = ver;
    jobRes = "";
    jobDet = "";
    jobSave();

    performWifiOta(mqttClient, url, sz, sha, ver);
  }
}

void otaTick(PubSubClient& mqttClient) {
  if (otaRollbackRequested) {
    otaRollbackRequested = false;
    displayLog("OTA", "Confirm window expired — rolling back to previous firmware!");
    Preferences op;
    op.begin("ota", false);
    op.putUChar("tries", 0);
    if (jobId.length()) {
      jobRes = "FAILED";
      jobDet = "confirm_timeout";
      op.putString("jobres", jobRes);
      op.putString("jobdet", jobDet);
    }
    op.end();
    delay(200);
    esp_ota_mark_app_invalid_rollback_and_reboot();
    return;
  }

  if (!mqttClient.connected() || otaBusy) return;

  if (otaTrial) {
    otaStopConfirmTimer();
    esp_ota_mark_app_valid_cancel_rollback();
    Preferences op;
    op.begin("ota", false);
    op.putUChar("tries", 0);
    op.end();
    otaTrial = false;
    if (jobId.length() && jobRes.isEmpty()) {
      jobRes = "SUCCEEDED";
      jobDet = "confirmed";
      jobSave();
    }
    displayLog("OTA", ("Confirmed new firmware v" FW_VERSION " running cleanly."));
  }

  if (jobId.length() && jobRes.length()) {
    if (millis() - jobUpdLastTry > 10000 && jobUpdTries < 6) {
      jobUpdLastTry = millis();
      jobUpdTries++;
      jobPublishUpdate(mqttClient);
    }
    return;
  }

  if (jobsWanted || (millis() - jobsLastPoll > JOBS_POLL_MS)) {
    jobsWanted = false;
    otaPollJobs(mqttClient);
  }
}
