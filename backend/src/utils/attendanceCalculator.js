/**
 * Helper to get date string in YYYY-MM-DD format for a given Date and timezone
 */
function getLocalDateString(date, timezone = 'Asia/Kolkata') {
  // Format to YYYY-MM-DD in the target timezone
  const formatter = new Intl.DateTimeFormat('en-CA', {
    timeZone: timezone,
    year: 'numeric',
    month: '2-digit',
    day: '2-digit'
  });
  return formatter.format(date); // Returns YYYY-MM-DD
}

/**
 * Calculate working days and attendance percentage for a user
 * @param {Object} params
 * @param {Date} params.acceptedAt - When the user was accepted
 * @param {Array<Object>} params.punches - List of attendance punch records
 * @param {number} params.year - Target year (e.g., 2026)
 * @param {number} params.month - Target month (1 - 12)
 * @param {Object} [params.monthConfig] - Admin configured month settings (holidays, half_days)
 * @param {string} [params.timezone] - Default 'Asia/Kolkata'
 */
function calculateAttendanceStats({
  acceptedAt,
  punches = [],
  year,
  month,
  monthConfig = null,
  timezone = 'Asia/Kolkata'
}) {
  const holidays = new Set(monthConfig?.holidays || []);
  const halfDays = new Set(monthConfig?.half_days || []);

  const now = new Date();
  const currentLocalStr = getLocalDateString(now, timezone);
  const [currY, currM, currD] = currentLocalStr.split('-').map(Number);

  // Month bounds
  // Month in JS Date is 0-indexed (month - 1)
  const daysInMonth = new Date(Date.UTC(year, month, 0)).getUTCDate();

  // Determine start day
  let startDay = 1;
  if (acceptedAt) {
    const acceptedLocalStr = getLocalDateString(new Date(acceptedAt), timezone);
    const [accY, accM, accD] = acceptedLocalStr.split('-').map(Number);
    if (accY === year && accM === month) {
      startDay = Math.max(1, accD);
    } else if (new Date(acceptedAt) > new Date(Date.UTC(year, month - 1, daysInMonth))) {
      // User accepted after this month
      return {
        year,
        month,
        workingDays: 0,
        presentDays: 0,
        absentDays: 0,
        percentage: 0.0,
        holidaysCount: 0,
        halfDaysCount: 0
      };
    }
  }

  // Determine end day
  let endDay = daysInMonth;
  const isCurrentMonth = currY === year && currM === month;
  if (isCurrentMonth) {
    endDay = Math.min(daysInMonth, currD);
  } else if (year > currY || (year === currY && month > currM)) {
    // Future month
    endDay = 0;
  }

  // Collect unique punched dates in YYYY-MM-DD
  const punchedDateSet = new Set();
  punches.forEach((p) => {
    const punchStr = getLocalDateString(new Date(p.punch_time), timezone);
    punchedDateSet.add(punchStr);
  });

  let workingDays = 0;
  let presentDays = 0;
  let holidaysCount = 0;
  let halfDaysCount = 0;

  for (let day = startDay; day <= endDay; day++) {
    const dateStr = `${year}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;

    // Non-working / Holiday check (includes any day marked off by admin, including Sundays)
    if (holidays.has(dateStr)) {
      holidaysCount++;
      continue;
    }

    const isHalfDay = halfDays.has(dateStr);
    const dayWeight = isHalfDay ? 0.5 : 1.0;
    if (isHalfDay) halfDaysCount++;

    workingDays += dayWeight;

    if (punchedDateSet.has(dateStr)) {
      presentDays += dayWeight;
    }
  }

  const absentDays = Math.max(0, workingDays - presentDays);
  const percentage = workingDays > 0 ? Math.round((presentDays / workingDays) * 1000) / 10 : 0.0;

  return {
    year,
    month,
    workingDays,
    presentDays,
    absentDays,
    holidaysCount,
    halfDaysCount,
    percentage: parseFloat(percentage.toFixed(1))
  };
}

module.exports = {
  getLocalDateString,
  calculateAttendanceStats
};

