function matchScore(name, word) {
    const start = name.indexOf(word);
    if (start >= 0) return start === 0 ? 0 : 10 + start;

    let cursor = 0;
    let first = -1;
    for (const character of word) {
        const index = name.indexOf(character, cursor);
        if (index < 0) return -1;
        if (first < 0) first = index;
        cursor = index + character.length;
    }
    return 100 + first + (cursor - first - word.length) * 2;
}

function matches(folder, query) {
    const words = query.toLowerCase().trim().split(/\s+/).filter(Boolean);
    const entries = folder.entries.map(entry => {
        const name = entry.name.toLowerCase();
        let score = 0;
        for (const word of words) {
            const match = matchScore(name, word);
            if (match < 0) return null;
            score += match;
        }
        return { entry, score };
    }).filter(Boolean).sort((a, b) => a.score - b.score
        || Number(b.entry.directory) - Number(a.entry.directory)
        || a.entry.name.localeCompare(b.entry.name))
      .map(result => result.entry);

    if (folder.parent && (!words.length || query.trim() === ".."))
        entries.unshift({ name: "..", path: folder.parent, directory: true });
    return entries;
}
