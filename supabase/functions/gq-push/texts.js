// Texts of the duel push messages, in the player's language (nl, en, fr, de; English otherwise).
const T = {
  nl: { challengeT: 'Nieuwe uitdaging', challenge: '{x} daagt je uit voor een duel van 1 minuut!', resultT: 'Uitslag van je duel',
        won: 'Gewonnen van {x}! {a} – {b}', lost: 'Verloren van {x}: {a} – {b}', draw: 'Gelijkspel tegen {x}: {a} – {b}' },
  en: { challengeT: 'New challenge', challenge: '{x} challenges you to a 1-minute duel!', resultT: 'Your duel result',
        won: 'You beat {x}! {a} – {b}', lost: 'You lost to {x}: {a} – {b}', draw: 'Draw with {x}: {a} – {b}' },
  fr: { challengeT: 'Nouveau défi', challenge: '{x} te défie dans un duel d’une minute !', resultT: 'Résultat de ton duel',
        won: 'Tu as battu {x} ! {a} – {b}', lost: 'Tu as perdu contre {x} : {a} – {b}', draw: 'Égalité avec {x} : {a} – {b}' },
  de: { challengeT: 'Neue Herausforderung', challenge: '{x} fordert dich zu einem 1-Minuten-Duell heraus!', resultT: 'Dein Duell-Ergebnis',
        won: 'Du hast {x} geschlagen! {a} – {b}', lost: 'Du hast gegen {x} verloren: {a} – {b}', draw: 'Unentschieden gegen {x}: {a} – {b}' },
};

// thousands separator like in the game: 12.345 (nl, de), 12 345 (fr), 12,345 (en)
export function fmt(n, lang) {
  const sep = lang === 'en' ? ',' : lang === 'fr' ? ' ' : '.';
  return String(Math.round(+n || 0)).replace(/\B(?=(\d{3})+(?!\d))/g, sep);
}

export function message(m) {
  const lang = T[m.lang] ? m.lang : 'en', t = T[lang];
  const fill = (s) => s.replace('{x}', m.name || '?').replace('{a}', fmt(m.mine, lang)).replace('{b}', fmt(m.theirs, lang));
  if (m.kind === 'challenge') return { title: t.challengeT, body: fill(t.challenge) };
  const k = m.mine > m.theirs ? 'won' : m.mine < m.theirs ? 'lost' : 'draw';
  return { title: t.resultT, body: fill(t[k]) };
}
