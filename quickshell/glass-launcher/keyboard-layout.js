const russianKeys = "ёйцукенгшщзхъфывапролджэячсмитьбю";
const englishKeys = "`qwertyuiop[]asdfghjkl;'zxcvbnm,.";
const shiftedEnglishKeys = "~QWERTYUIOP{}ASDFGHJKL:\"ZXCVBNM<>";

function asEnglish(text) {
    return text.replace(/[а-яё]/gi, character => {
        const lower = character.toLowerCase();
        const keys = lower === character ? englishKeys : shiftedEnglishKeys;
        return keys[russianKeys.indexOf(lower)];
    });
}

function search(query, find, key) {
    const literal = find(query);
    const translated = asEnglish(query);
    if (translated === query) return literal;

    const seen = new Set(literal.map(key));
    return literal.concat(find(translated).filter(result => !seen.has(key(result))));
}
