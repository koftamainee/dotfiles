.import "keyboard-layout.js" as Layout

function durationText(seconds) {
    const hours = Math.floor(seconds / 3600);
    const minutes = Math.floor(seconds / 60) % 60;
    const remainder = seconds % 60;
    return [hours && hours + "h", minutes && minutes + "m", remainder && remainder + "s"]
        .filter(Boolean).join(" ") || "0s";
}

function parse(text) {
    const input = text.trim().match(/^:([^\s]+)\s+(.+)$/);
    if (!input) return null;
    const command = input[1].toLowerCase();
    if (command !== "таймер" && Layout.asEnglish(command) !== "timer") return null;

    const match = input[2].match(/^([0-9]+[hmsрьы](?:\s*[0-9]+[hmsрьы])*)(?:\s+(.+))?$/i);
    const invalid = {error: "Use hours, minutes or seconds, e.g. 1h20m30s tea"};
    if (!match) return invalid;

    const multipliers = {h: 3600, m: 60, s: 1};
    const parts = Layout.asEnglish(match[1].toLowerCase()).match(/[0-9]+[hms]/g);
    const units = new Set();
    let seconds = 0;
    for (const part of parts) {
        const unit = part.slice(-1);
        if (units.has(unit)) return invalid;
        units.add(unit);
        seconds += Number(part.slice(0, -1)) * multipliers[unit];
    }
    if (!Number.isSafeInteger(seconds) || seconds <= 0 || seconds > 9007199254)
        return {error: "Enter a positive timer duration within the supported range"};

    return {seconds, label: match[2] || ""};
}
