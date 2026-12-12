.pragma library

const suggestions = ("😂 ❤️ 👍 😍 🔥 😭 🤣 😊 " +
    "🥰 😅 🙏 👀 💀 😎 🎉 😘 " +
    "🤔 😁 🤦 🥹 🫶 👏 💪 ✨ " +
    "🙃 😬 🥳 🤝 👋 😴 ✅ 🚀").split(" ");
const halfLife = 30 * 86400000;

function score(record, now) {
    if (!record || !Number.isFinite(record.weight) || !Number.isFinite(record.last)) return 0;
    return record.weight * Math.pow(0.5, Math.max(0, now - record.last) / halfLife);
}

// Each selection adds a point. Store just the decayed total and last use,
// so old favourites slowly give way to new ones without recording an event log.
function record(history, glyph, now) {
    return Object.assign({}, history, {
        [glyph]: {weight: score(history[glyph], now) + 1, last: now}
    });
}

function frequent(catalogue, history, now) {
    const known = {};
    for (const entry of catalogue) known[entry.glyph] = entry;
    const keys = Object.keys(history).filter(key => known[key] && score(history[key], now) > 0);
    keys.sort((a, b) => score(history[b], now) - score(history[a], now)
        || history[b].last - history[a].last);
    for (const key of suggestions) {
        if (keys.length >= suggestions.length) break;
        if (known[key] && !keys.includes(key)) keys.push(key);
    }
    return keys.map(key => known[key]);
}

function display(entry, skin) {
    return skin && entry.pattern ? entry.pattern.split("@").join(String.fromCodePoint(0x1f3fa + skin))
                               : entry.glyph;
}

function clean(s) {
    return s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
        .replace(/[:_\s]+/g, " ").trim();
}

function search(catalogue, query, history, now) {
    const q = clean(query);
    if (!q) return [];
    const tokens = q.split(" ");
    const words = tokens.filter(word => tokens.length === 1 ||
        !["de", "la", "el", "con", "del", "of", "a", "the", "with"].includes(word));
    if (!words.length) return [];
    const matches = [];
    for (const entry of catalogue) {
        const names = " " + entry.names + " ";
        const keywords = " " + entry.keywords + " " + entry.shortcuts + " ";
        let rank = 0;
        for (const word of words) {
            const start = " " + word;
            if (names.includes(start + " ")) rank += 8;
            else if (keywords.includes(start + " ")) rank += 6;
            else if (names.includes(start)) rank += 4;
            else if (keywords.includes(start)) rank += 3;
            else if (word.length >= 3 && (names.includes(word) || keywords.includes(word))) rank++;
            else { rank = 0; break; }
        }
        if (entry.glyph === q || (" " + entry.shortcuts + " ").includes(" " + q + " ")) rank += 30;
        if (rank === 0) continue;
        if (names.includes(" " + q + " ")) rank += 4;
        if (entry.names.startsWith(q)) rank += 2;
        matches.push({entry, rank, weight: score(history[entry.glyph], now)});
    }
    matches.sort((a, b) => b.rank - a.rank || b.weight - a.weight);
    return matches.map(match => match.entry);
}
