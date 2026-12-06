#!/usr/bin/env bash
set -e

BASE_URL="http://localhost:5000"
DEVICE_KEY="esp32_device_secret_key_12345"

echo "=== Smart Attendance API Walkthrough ==="

# 1. Health check
echo "[1] Health check..."
curl -s "$BASE_URL/api/health" | grep -q "healthy" && echo "Health check passed."

# 2. Register Employee
EMP_EMAIL="emp_$(date +%s)@attendance.local"
echo "[2] Registering Employee ($EMP_EMAIL)..."
REG_RESP=$(curl -s -X POST "$BASE_URL/api/auth/register" \
  -H "Content-Type: application/json" \
  -d "{\"name\":\"Sample Employee\",\"email\":\"$EMP_EMAIL\",\"password\":\"Secret123!\"}")
EMP_ID=$(echo "$REG_RESP" | grep -o '"id":"[^"]*' | cut -d'"' -f4)
echo "Registered Employee ID: $EMP_ID"

# 3. Admin Login
echo "[3] Admin Login..."
ADMIN_RESP=$(curl -s -X POST "$BASE_URL/api/auth/login" \
  -H "Content-Type: application/json" \
  -d '{"email":"admin@attendance.local","password":"AdminSecurePassword123!"}')
ADMIN_TOKEN=$(echo "$ADMIN_RESP" | grep -o '"token":"[^"]*' | cut -d'"' -f4)
echo "Admin token obtained."

# 4. Admin Approves Employee
echo "[4] Approving Employee..."
curl -s -X PATCH "$BASE_URL/api/admin/users/$EMP_ID/status" \
  -H "Authorization: Bearer $ADMIN_TOKEN" \
  -H "Content-Type: application/json" \
  -d '{"status":"ACCEPTED"}' > /dev/null
echo "Employee accepted."

# 5. Start Mapping
echo "[5] Starting Enrollment..."
curl -s -X POST "$BASE_URL/api/admin/users/$EMP_ID/enroll" \
  -H "Authorization: Bearer $ADMIN_TOKEN" > /dev/null

STATUS_RESP=$(curl -s -X GET "$BASE_URL/api/admin/users/$EMP_ID/enroll-status" \
  -H "Authorization: Bearer $ADMIN_TOKEN")
echo "Enrollment Status: $STATUS_RESP"

echo "=== Walkthrough Complete ==="

