# Smart Fingerprint Attendance System - Backend API

Node.js + Express backend with PostgreSQL (Prisma ORM) and AWS IoT Core (MQTT over TLS) for an ESP32-based Smart Fingerprint Attendance System.

---

## Architecture & Technology Stack

- **Runtime & Framework:** Node.js (v18+) with Express.js
- **Database:** PostgreSQL on AWS Aurora (or local PostgreSQL container) via Prisma ORM
- **Authentication:** Email & Password with `bcryptjs` and JSON Web Tokens (JWT)
- **Role-Based Access Control:** `ADMIN` and `EMPLOYEE` roles
- **Device Communication:**
  - HTTP REST: `POST /api/device/punch` with `x-device-key` header
  - MQTT Broker: AWS IoT Core via WebSockets (port 443) using IAM Role / AWS SigV4 authentication (no certificates needed on the backend)
- **Attendance Calculation:** Standard Monday–Saturday work pattern in `Asia/Kolkata` time, supporting month-level holidays, half-days, and manual entries by administrators.

---

## Database Models

- **`User` (`users` table):**
  - `id`: UUID (Primary Key)
  - `name`: String
  - `email`: String (Unique)
  - `password_hash`: String
  - `role`: Enum (`ADMIN`, `EMPLOYEE`)
  - `registration_status`: Enum (`PENDING`, `ACCEPTED`, `REJECTED`)
  - `fingerprint_id`: Integer (Unique, Nullable)
  - `created_at`: Timestamptz (UTC)
  - `accepted_at`: Timestamptz (UTC, set when Admin accepts)

- **`Attendance` (`attendance` table):**
  - `id`: UUID (Primary Key)
  - `user_id`: UUID (Foreign Key to `User`)
  - `punch_time`: Timestamptz (UTC)
  - `sync_status`: Enum (`LIVE`, `OFFLINE_SYNCED`)
  - `is_manual`: Boolean (True if entered manually by admin)
  - *Unique Constraint:* `[user_id, punch_time]` (Idempotent deduplication for offline retries)

- **`MonthConfig` (`month_configs` table):**
  - `id`: UUID
  - `year`: Integer
  - `month`: Integer (1–12)
  - `work_start_time`: String (e.g. "09:00")
  - `work_end_time`: String (e.g. "18:00")
  - `punch_time_limit`: String (e.g. "09:30")
  - `holidays`: JSON array of date strings `["YYYY-MM-DD", ...]`
  - `half_days`: JSON array of date strings `["YYYY-MM-DD", ...]`
  - `working_days_pattern`: String (Default "MON_SAT")
  - *Unique Constraint:* `[year, month]`

---

## Setup & Running Instructions

### 1. Prerequisites
- Node.js v18 or higher & npm
- PostgreSQL database (or Docker Desktop to run Postgres & Mosquitto locally)

### 2. Environment Variables Configuration
Copy `.env.example` to `.env` and set your credentials:
```bash
cp .env.example .env
```

Ensure your `DATABASE_URL` points to your PostgreSQL / AWS Aurora instance.

For AWS IoT Core connection via IAM:
- **On AWS (EC2 / ECS / App Runner):** Attach an IAM role to the instance/task with the policy below. No access keys needed in `.env`.
- **For local development:** Provide `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, and `AWS_REGION` in `.env`.

#### Required AWS IAM Policy for Backend:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Effect": "Allow",
      "Action": [
        "iot:Connect",
        "iot:Publish",
        "iot:Subscribe",
        "iot:Receive"
      ],
      "Resource": "*"
    }
  ]
}
```

### 3. Spin up PostgreSQL and Mosquitto with Docker (Optional / Local Dev)
If running locally with Docker:
```bash
docker compose up -d
```

### 4. Database Migrations & Initial Admin Seed
Run Prisma migrations and seed the initial administrator:
```bash
# Generate Prisma Client
npm run prisma:generate

# Push schema to PostgreSQL
npx prisma db push

# Seed initial admin user
npm run prisma:seed
```

Default seeded administrator credentials (from `.env`):
- **Email:** `admin@attendance.local`
- **Password:** `AdminSecurePassword123!`

### 5. Start the Server
```bash
# Production mode
npm start

# Development mode with live reload
npm run dev
```
The server will start at `http://localhost:5000`.

---

## Complete cURL Walkthrough

### 1. Health Check
```bash
curl -X GET http://localhost:5000/api/health
```

---

### 2. Register a New Employee
*Note: Registration always creates an `EMPLOYEE` with status `PENDING`. Refused if user count >= 50.*
```bash
curl -X POST http://localhost:5000/api/auth/register \
  -H "Content-Type: application/json" \
  -d '{
    "name": "John Doe",
    "email": "john@attendance.local",
    "password": "Password123!"
  }'
```
*Save the returned user `id` (e.g., `USER_ID="<returned-uuid>"`).*

---

### 3. Employee Login (Pending State)
*Pending employees can log in to view their status.*
```bash
curl -X POST http://localhost:5000/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{
    "email": "john@attendance.local",
    "password": "Password123!"
  }'
```

---

### 4. Administrator Login
```bash
curl -X POST http://localhost:5000/api/auth/login \
  -H "Content-Type: application/json" \
  -d '{
    "email": "admin@attendance.local",
    "password": "AdminSecurePassword123!"
  }'
```
*Copy the returned token to `ADMIN_TOKEN`.*

---

### 5. Admin: List Pending Users
```bash
curl -X GET http://localhost:5000/api/admin/users/pending \
  -H "Authorization: Bearer <ADMIN_TOKEN>"
```

---

### 6. Admin: Accept Employee Registration
```bash
curl -X PATCH http://localhost:5000/api/admin/users/<USER_ID>/status \
  -H "Authorization: Bearer <ADMIN_TOKEN>" \
  -H "Content-Type: application/json" \
  -d '{
    "status": "ACCEPTED"
  }'
```

---

### 7. Admin: List Accepted Users with No Fingerprint ID
```bash
curl -X GET http://localhost:5000/api/admin/users/unmapped \
  -H "Authorization: Bearer <ADMIN_TOKEN>"
```

---

### 8. Admin: Start Fingerprint Mapping
*This starts a 2-minute mapping session in memory and publishes `{"command":"ENROLL","user_name":"John Doe","db_user_id":"<USER_ID>"}` to MQTT topic `attendance/enroll`.*
```bash
curl -X POST http://localhost:5000/api/admin/users/<USER_ID>/enroll \
  -H "Authorization: Bearer <ADMIN_TOKEN>"
```

---

### 9. Admin: Check Mapping Status
*Initially returns `{"status": "waiting"}`.*
```bash
curl -X GET http://localhost:5000/api/admin/users/<USER_ID>/enroll-status \
  -H "Authorization: Bearer <ADMIN_TOKEN>"
```

---

### 10. Simulate ESP32 MQTT Enrollment Result
Publish an enrollment SUCCESS response to AWS IoT Core topic `attendance/enroll/result` via AWS IoT Console (MQTT test client) or the included simulator script:
```bash
# Using node simulator script with your AWS IoT certificates
node scripts/simulate-mqtt-device.js
```
Payload published to `attendance/enroll/result`:
```json
{
  "status": "SUCCESS",
  "fingerprint_id": 4,
  "db_user_id": "<USER_ID>"
}
```
*The backend automatically assigns `fingerprint_id: 4` to the user in PostgreSQL and updates mapping status to `"success"`.*

---

### 11. Admin: Verify Mapping Status is Now Success
```bash
curl -X GET http://localhost:5000/api/admin/users/<USER_ID>/enroll-status \
  -H "Authorization: Bearer <ADMIN_TOKEN>"
```

---

### 12. Device Contract: Post Attendance Punch
*Device sends attendance punches with the secret `x-device-key`.*
```bash
curl -X POST http://localhost:5000/api/device/punch \
  -H "Content-Type: application/json" \
  -H "x-device-key: esp32_device_secret_key_12345" \
  -d '{
    "fingerprint_id": 4,
    "timestamp": "2026-11-04T09:15:00.000Z",
    "sync_status": "LIVE"
  }'
```
Response:
```json
{
  "success": true,
  "data": {
    "attendance_id": "...",
    "user_id": "...",
    "user_name": "John Doe",
    "punch_time": "2026-11-04T09:15:00.000Z",
    "sync_status": "LIVE"
  },
  "message": "Punch stored successfully."
}
```

---

### 13. Device Contract: Offline Retry Deduplication
*Posting the exact same fingerprint_id and timestamp again still returns 200 without creating a duplicate record:*
```bash
curl -X POST http://localhost:5000/api/device/punch \
  -H "Content-Type: application/json" \
  -H "x-device-key: esp32_device_secret_key_12345" \
  -d '{
    "fingerprint_id": 4,
    "timestamp": "2026-11-04T09:15:00.000Z",
    "sync_status": "OFFLINE_SYNCED"
  }'
```

---

### 14. Employee: View Profile, Status & Attendance Percentage
*Login as employee to get `EMPLOYEE_TOKEN`:*
```bash
curl -X GET http://localhost:5000/api/employee/profile \
  -H "Authorization: Bearer <EMPLOYEE_TOKEN>"
```
Returns user details along with calculated `attendance_stats` (working days, present days, percentage).

```bash
curl -X GET http://localhost:5000/api/employee/attendance \
  -H "Authorization: Bearer <EMPLOYEE_TOKEN>"
```

---

### 15. Admin: Master Attendance List (Filterable)
```bash
# Filter by employee
curl -X GET "http://localhost:5000/api/admin/attendance?user_id=<USER_ID>" \
  -H "Authorization: Bearer <ADMIN_TOKEN>"

# Filter by date (YYYY-MM-DD)
curl -X GET "http://localhost:5000/api/admin/attendance?date=2026-11-04" \
  -H "Authorization: Bearer <ADMIN_TOKEN>"
```

---

### 16. Admin: Configure Month (Holidays, Half-Days & Shift Times)
```bash
curl -X POST http://localhost:5000/api/admin/month-config \
  -H "Authorization: Bearer <ADMIN_TOKEN>" \
  -H "Content-Type: application/json" \
  -d '{
    "year": 2026,
    "month": 11,
    "work_start_time": "09:00",
    "work_end_time": "18:00",
    "punch_time_limit": "09:30",
    "holidays": ["2026-11-15", "2026-11-26"],
    "half_days": ["2026-11-10"]
  }'
```

---

### 17. Admin: Manual Attendance Feed
*Manually add attendance for an employee for a past or missing date:*
```bash
curl -X POST http://localhost:5000/api/admin/attendance/manual \
  -H "Authorization: Bearer <ADMIN_TOKEN>" \
  -H "Content-Type: application/json" \
  -d '{
    "user_id": "<USER_ID>",
    "punch_time": "2026-11-03T09:05:00.000Z"
  }'
```

---

## Assumptions Made
1. **Deduplication:** A punch is identified as unique by the composite key `(user_id, punch_time)`. If the same punch arrives again (e.g. offline queue retry), it is handled idempotently, preserving the original record and returning 200 OK.
2. **Attendance Percentage Formula:** Working days default to Monday through Saturday. Sunday is always excluded. Configured holidays in the month config are subtracted from total working days. Half-days count as 0.5 working day. A day with at least one punch counts as present. Percentage = `(present_days / working_days) * 100`.
3. **Enrollment Timeout:** In-memory enrollment session expires after 120 seconds (2 minutes). If the device does not respond within this window, the status changes to `"timed out"`.
4. **Capacity:** Maximum total users in the system is capped at 50 (`MAX_USERS=50`). Once 50 users exist, any registration attempt is rejected with HTTP 403 `CAPACITY_REACHED`.

