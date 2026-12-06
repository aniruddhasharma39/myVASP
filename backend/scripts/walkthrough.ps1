# PowerShell API Walkthrough Script for Smart Attendance System
param(
  [string]$BaseUrl = "http://localhost:5000",
  [string]$DeviceKey = "esp32_device_secret_key_12345"
)

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  Smart Attendance System - Automated Walkthrough" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

# 1. Health Check
Write-Host "`n[1] Checking API Health..." -ForegroundColor Yellow
$health = Invoke-RestMethod -Uri "$BaseUrl/api/health" -Method Get
Write-Host "Health Status: $($health.data.status)" -ForegroundColor Green

# 2. Register Employee
$randomNum = Get-Random -Minimum 1000 -Maximum 9999
$empEmail = "employee$randomNum@attendance.local"
$empPassword = "EmployeePass123!"

Write-Host "`n[2] Registering New Employee ($empEmail)..." -ForegroundColor Yellow
$regBody = @{
  name = "Test Employee $randomNum"
  email = $empEmail
  password = $empPassword
} | ConvertTo-Json

$regResp = Invoke-RestMethod -Uri "$BaseUrl/api/auth/register" -Method Post -Body $regBody -ContentType "application/json"
$empId = $regResp.data.id
Write-Host "Employee Registered: ID=$empId, Status=$($regResp.data.registration_status)" -ForegroundColor Green

# 3. Employee Login (Pending)
Write-Host "`n[3] Logging in as Employee (Pending status)..." -ForegroundColor Yellow
$loginBody = @{
  email = $empEmail
  password = $empPassword
} | ConvertTo-Json

$empLoginResp = Invoke-RestMethod -Uri "$BaseUrl/api/auth/login" -Method Post -Body $loginBody -ContentType "application/json"
$empToken = $empLoginResp.data.token
Write-Host "Employee Login Successful! Status=$($empLoginResp.data.user.registration_status)" -ForegroundColor Green

# 4. Admin Login
Write-Host "`n[4] Logging in as Administrator..." -ForegroundColor Yellow
$adminLoginBody = @{
  email = "admin@attendance.local"
  password = "AdminSecurePassword123!"
} | ConvertTo-Json

$adminLoginResp = Invoke-RestMethod -Uri "$BaseUrl/api/auth/login" -Method Post -Body $adminLoginBody -ContentType "application/json"
$adminToken = $adminLoginResp.data.token
Write-Host "Admin Login Successful!" -ForegroundColor Green

# 5. Admin Lists Pending Users
Write-Host "`n[5] Listing Pending Users as Admin..." -ForegroundColor Yellow
$adminHeader = @{ Authorization = "Bearer $adminToken" }
$pendingUsers = Invoke-RestMethod -Uri "$BaseUrl/api/admin/users/pending" -Method Get -Headers $adminHeader
Write-Host "Found $($pendingUsers.data.Count) pending user(s)." -ForegroundColor Green

# 6. Admin Approves User
Write-Host "`n[6] Approving Employee ($empId)..." -ForegroundColor Yellow
$approveBody = @{ status = "ACCEPTED" } | ConvertTo-Json
$approveResp = Invoke-RestMethod -Uri "$BaseUrl/api/admin/users/$empId/status" -Method Patch -Body $approveBody -ContentType "application/json" -Headers $adminHeader
Write-Host "Employee approved. Current status: $($approveResp.data.registration_status)" -ForegroundColor Green

# 7. Admin Lists Unmapped Users
Write-Host "`n[7] Listing Unmapped Users..." -ForegroundColor Yellow
$unmapped = Invoke-RestMethod -Uri "$BaseUrl/api/admin/users/unmapped" -Method Get -Headers $adminHeader
Write-Host "Found $($unmapped.data.Count) unmapped user(s)." -ForegroundColor Green

# 8. Start Mapping Session
Write-Host "`n[8] Starting Fingerprint Mapping for User..." -ForegroundColor Yellow
$enrollResp = Invoke-RestMethod -Uri "$BaseUrl/api/admin/users/$empId/enroll" -Method Post -Headers $adminHeader
Write-Host "Mapping session status: $($enrollResp.data.status)" -ForegroundColor Green

# 9. Check Mapping Status (Waiting)
$mapStatus = Invoke-RestMethod -Uri "$BaseUrl/api/admin/users/$empId/enroll-status" -Method Get -Headers $adminHeader
Write-Host "Enrollment Status: $($mapStatus.data.status)" -ForegroundColor Green

# 10. Device Punch
$fpId = Get-Random -Minimum 1 -Maximum 50
Write-Host "`n[10] Posting Punch from Device for Fingerprint ID $fpId..." -ForegroundColor Yellow
# Update user in DB directly or via punch test
# If fingerprint is not yet mapped to this user, test punch endpoint response
$deviceHeader = @{ "x-device-key" = $DeviceKey }
$timestamp = (Get-Date).ToUniversalTime().ToString("yyyy-MM-ddTHH:mm:ss.fffZ")
$punchBody = @{
  fingerprint_id = $fpId
  timestamp = $timestamp
  sync_status = "LIVE"
} | ConvertTo-Json

try {
  $punchResp = Invoke-RestMethod -Uri "$BaseUrl/api/device/punch" -Method Post -Headers $deviceHeader -Body $punchBody -ContentType "application/json"
  Write-Host "Punch Response: $($punchResp.message)" -ForegroundColor Green
} catch {
  Write-Host "Punch result: $($_.Exception.Message) (Expected if FP ID $fpId not yet assigned to user)" -ForegroundColor Yellow
}

# 11. Admin Master Attendance
Write-Host "`n[11] Fetching Master Attendance List..." -ForegroundColor Yellow
$attendance = Invoke-RestMethod -Uri "$BaseUrl/api/admin/attendance" -Method Get -Headers $adminHeader
Write-Host "Total attendance records: $($attendance.data.total)" -ForegroundColor Green

Write-Host "`n==========================================================" -ForegroundColor Cyan
Write-Host "  Walkthrough Completed!" -ForegroundColor Cyan
Write-Host "==========================================================" -ForegroundColor Cyan

