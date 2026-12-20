.pragma library

var DAY_SECONDS = 24 * 60 * 60;
var DAY_PACED_ABOVE_SECONDS = 2 * DAY_SECONDS;
var WEEK_STEPPED_ABOVE_SECONDS = 14 * DAY_SECONDS;

// Days are counted from the reset, not from local midnight: the next
// boundary is the first instant after now at the reset's time of day.
// Right after a weekly reset the marker therefore sits a full day in
// (6/7), instead of at the few hours left until midnight.
function endOfWindowDay(resetsAt, now) {
    var reset = new Date(resetsAt);
    var boundary = new Date(now);
    boundary.setHours(reset.getHours(), reset.getMinutes(), reset.getSeconds(), reset.getMilliseconds());
    if (boundary.getTime() <= now) boundary.setDate(boundary.getDate() + 1);
    return Math.min(boundary.getTime(), reset.getTime());
}

function isDayPaced(windowSeconds) {
    return windowSeconds > DAY_PACED_ABOVE_SECONDS;
}

function validWindow(windowSeconds, resetsAt, now) {
    return typeof windowSeconds === "number" && isFinite(windowSeconds)
        && windowSeconds > 0 && typeof resetsAt === "string"
        && isFinite(now) && new Date(resetsAt).getTime() > now;
}

// The ruler runs from reset (0% budget left) to window start (100%).
function paceMarkerPercent(windowSeconds, resetsAt, now) {
    if (!validWindow(windowSeconds, resetsAt, now)) return null;
    var horizon = isDayPaced(windowSeconds) ? endOfWindowDay(resetsAt, now) : now;
    return Math.max(0, Math.min(100,
        (new Date(resetsAt).getTime() - horizon) / (windowSeconds * 1000) * 100));
}

function paceGridPercents(windowSeconds, resetsAt, now) {
    if (!validWindow(windowSeconds, resetsAt, now) || !isDayPaced(windowSeconds)) return [];
    var reset = new Date(resetsAt).getTime();
    var stepDays = windowSeconds > WEEK_STEPPED_ABOVE_SECONDS ? 7 : 1;
    var horizon = endOfWindowDay(resetsAt, now);
    var marks = [];
    for (var direction = -1; direction <= 1; direction += 2) {
        var cursor = new Date(horizon);
        for (var i = 0; i < 64; i++) {
            // Calendar arithmetic keeps ticks at the reset's time of day across DST.
            // Advance first: the horizon itself belongs to the red marker.
            cursor.setDate(cursor.getDate() + direction * stepDays);
            var percent = (reset - cursor.getTime()) / (windowSeconds * 1000) * 100;
            if (percent <= 0 || percent >= 100) break;
            marks.push(percent);
        }
    }
    return marks.sort(function(a, b) { return a - b; });
}
