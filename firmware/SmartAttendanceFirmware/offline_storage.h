#ifndef OFFLINE_STORAGE_H
#define OFFLINE_STORAGE_H

#include <Arduino.h>
#include <LittleFS.h>

#define OFFLINE_FILE_PATH "/offline_logs.txt"
#define OFFLINE_TMP_PATH  "/offline_tmp.txt"

typedef bool (*SyncCallback)(int fpId, const char* timestamp);

void storageInit();
bool storageAppend(int fingerprintId, const char* isoTimestamp);
bool storageHasPendingRecords();
int  storageCountPendingRecords();
bool storageProcessSync(SyncCallback callback);

#endif // OFFLINE_STORAGE_H

