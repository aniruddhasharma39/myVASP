const assert = require('assert');
const { calculateAttendanceStats, getLocalDateString } = require('../src/utils/attendanceCalculator');

console.log('--- Testing Attendance Calculator ---');

// Test 1: Local Date Formatting
const testDate = new Date('2026-11-04T10:00:00.000Z');
const localStr = getLocalDateString(testDate, 'Asia/Kolkata');
console.log('Local date string in Asia/Kolkata:', localStr);
assert.strictEqual(typeof localStr, 'string');
assert.strictEqual(localStr.length, 10);

// Test 2: Calculate Attendance for a user accepted on Nov 1, 2026 with 3 punches
const mockPunches = [
  { punch_time: new Date('2026-11-02T03:30:00.000Z') }, // Mon
  { punch_time: new Date('2026-11-03T04:00:00.000Z') }, // Tue
  { punch_time: new Date('2026-11-04T03:45:00.000Z') }  // Wed
];

const stats = calculateAttendanceStats({
  acceptedAt: new Date('2026-11-01T00:00:00.000Z'),
  punches: mockPunches,
  year: 2026,
  month: 11,
  monthConfig: {
    holidays: ['2026-11-15'],
    half_days: ['2026-11-10']
  },
  timezone: 'Asia/Kolkata'
});

console.log('Attendance stats calculation result:', stats);
assert.strictEqual(stats.year, 2026);
assert.strictEqual(stats.month, 11);
assert.ok(stats.workingDays > 0, 'Working days should be > 0');
assert.ok(stats.presentDays >= 3, 'Present days should be >= 3');
assert.ok(stats.percentage >= 0 && stats.percentage <= 100, 'Percentage must be between 0 and 100');

// Test 3: Deduplication check
const duplicatePunches = [
  { punch_time: new Date('2026-11-02T03:30:00.000Z') },
  { punch_time: new Date('2026-11-02T08:30:00.000Z') } // Same day punch
];
const dedupStats = calculateAttendanceStats({
  acceptedAt: new Date('2026-11-01T00:00:00.000Z'),
  punches: duplicatePunches,
  year: 2026,
  month: 11,
  timezone: 'Asia/Kolkata'
});
console.log('Dedup stats (same day two punches count as 1 present day):', dedupStats.presentDays);
assert.strictEqual(dedupStats.presentDays, 1);

console.log('All Attendance Calculator unit tests passed successfully!\n');

