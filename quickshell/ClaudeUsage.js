//
// ClaudeUsage.js — parses the two reset lines from `claude -p "/usage"`.
//
// Sample lines:
//   Current session: 54% used · resets Dec 1, 1:10am (America/Fortaleza)
//   Current week (all models): 8% used · resets Dec 7, 3pm (America/Fortaleza)
//
// The reset strings carry no year. We build the date with the current year and
// treat a result more than a few hours in the past as next year (handles the
// Dec 31 -> Jan rollover). Times are interpreted in the machine's local zone;
// this machine and the reported (America/Fortaleza) zone match.
//

function parseResetLine(line, nowMs) {
    const m = line.match(/:\s*(\d+)%\s*used[^\n]*?resets\s+([A-Za-z]{3,})\.?\s+(\d{1,2}),\s*(\d{1,2})(?::(\d{2}))?\s*([ap]m)/i)
    if (!m) return null

    const months = {
        jan: 0, feb: 1, mar: 2, apr: 3, may: 4, jun: 5,
        jul: 6, aug: 7, sep: 8, oct: 9, nov: 10, dec: 11
    }
    const mon = months[m[2].slice(0, 3).toLowerCase()]
    if (mon === undefined) return null

    const day = parseInt(m[3], 10)
    let hour = parseInt(m[4], 10) % 12
    const minute = m[5] ? parseInt(m[5], 10) : 0
    if (m[6].toLowerCase() === "pm") hour += 12

    const now = new Date(nowMs)
    let year = now.getFullYear()
    let t = new Date(year, mon, day, hour, minute, 0, 0).getTime()

    // No year in the source. A result well in the past must be next year.
    if (t < nowMs - 3 * 60 * 60 * 1000) {
        year += 1
        t = new Date(year, mon, day, hour, minute, 0, 0).getTime()
    }

    return { usedPct: parseInt(m[1], 10), resetsAt: t }
}

function parseClaudeUsage(text, nowMs) {
    if (!text) return null
    const now = (nowMs === undefined) ? Date.now() : nowMs

    const sessionLine = text.match(/^Current session:.*$/m)
    const weekLine = text.match(/^Current week \(all models\):.*$/m)
    if (!sessionLine || !weekLine) return null

    const session = parseResetLine(sessionLine[0], now)
    const week = parseResetLine(weekLine[0], now)
    if (!session || !week) return null

    return { session: session, week: week }
}

if (typeof module !== "undefined" && module.exports)
    module.exports = { parseClaudeUsage: parseClaudeUsage, parseResetLine: parseResetLine }
