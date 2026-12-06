#include "offline_storage.h"
#include "display.h"

void storageInit() {
  if (!LittleFS.begin(true)) {
    displayLog("STORAGE", "ERROR: LittleFS mount failed.");
  } else {
    displayLog("STORAGE", "LittleFS mounted successfully.");
    if (LittleFS.exists(OFFLINE_FILE_PATH)) {
      File f = LittleFS.open(OFFLINE_FILE_PATH, FILE_READ);
      size_t sz = f.size();
      f.close();
      char msg[64];
      snprintf(msg, sizeof(msg), "Offline file found (%u bytes).", (unsigned int)sz);
      displayLog("STORAGE", msg);
    }
  }
}

bool storageAppend(int fingerprintId, const char* isoTimestamp) {
  File f = LittleFS.open(OFFLINE_FILE_PATH, FILE_APPEND);
  if (!f) {
    displayLog("STORAGE", "Failed to open offline file for writing!");
    return false;
  }

  f.printf("%d,%s\n", fingerprintId, isoTimestamp);
  f.flush();
  f.close();

  char logBuf[64];
  snprintf(logBuf, sizeof(logBuf), "Appended offline punch: ID %d @ %s", fingerprintId, isoTimestamp);
  displayLog("STORAGE", logBuf);
  return true;
}

bool storageHasPendingRecords() {
  if (!LittleFS.exists(OFFLINE_FILE_PATH)) return false;
  File f = LittleFS.open(OFFLINE_FILE_PATH, FILE_READ);
  if (!f) return false;
  bool hasData = f.size() > 0;
  f.close();
  return hasData;
}

int storageCountPendingRecords() {
  if (!LittleFS.exists(OFFLINE_FILE_PATH)) return 0;
  File f = LittleFS.open(OFFLINE_FILE_PATH, FILE_READ);
  if (!f) return 0;
  int count = 0;
  while (f.available()) {
    String line = f.readStringUntil('\n');
    line.trim();
    if (line.length() > 0) count++;
  }
  f.close();
  return count;
}

bool storageProcessSync(SyncCallback callback) {
  if (!storageHasPendingRecords()) return true;

  File origFile = LittleFS.open(OFFLINE_FILE_PATH, FILE_READ);
  if (!origFile) return false;

  File tmpFile = LittleFS.open(OFFLINE_TMP_PATH, FILE_WRITE);
  if (!tmpFile) {
    origFile.close();
    displayLog("STORAGE", "Failed to open temporary file for sync rewrite.");
    return false;
  }

  bool allSuccess = true;
  int syncedCount = 0;
  int remainingCount = 0;

  while (origFile.available()) {
    String line = origFile.readStringUntil('\n');
    line.trim();
    if (line.length() == 0) continue;

    int commaIdx = line.indexOf(',');
    if (commaIdx == -1) continue; // invalid format

    int fpId = line.substring(0, commaIdx).toInt();
    String timestamp = line.substring(commaIdx + 1);

    // Call sync callback (attempts POST to server)
    bool confirmed = false;
    if (allSuccess) {
      confirmed = callback(fpId, timestamp.c_str());
    }

    if (confirmed) {
      syncedCount++;
    } else {
      // Server not reachable or network broke: keep record in tmpFile
      allSuccess = false;
      tmpFile.printf("%d,%s\n", fpId, timestamp.c_str());
      remainingCount++;
    }
  }

  origFile.close();
  tmpFile.flush();
  tmpFile.close();

  // Atomically replace original file with temp file
  LittleFS.remove(OFFLINE_FILE_PATH);
  if (remainingCount > 0) {
    LittleFS.rename(OFFLINE_TMP_PATH, OFFLINE_FILE_PATH);
  } else {
    LittleFS.remove(OFFLINE_TMP_PATH);
  }

  char summary[64];
  snprintf(summary, sizeof(summary), "Sync cycle: %d synced, %d remaining.", syncedCount, remainingCount);
  displayLog("SYNC", summary);

  return allSuccess;
}

