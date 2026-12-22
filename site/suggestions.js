// The page for suggestions. Nothing is sent from here: the form only opens GitHub with the words filled in.
import { Island } from './island.js';

const REPO = 'Tomm-ich/MacOS-Dynamic-Island';
const $ = selector => document.querySelector(selector);

// The island shows the idea while someone types it.
const island = new Island($('#idea-island'), { label: 'Your idea in the island' }), title = $('#title');
let pause;
function show() {
  const words = title.value.trim();
  const face = { icon: 'bulb', color: '#ffd60a', title: words || title.placeholder, detail: words ? 'Your idea' : 'An idea, for example' };
  // The same alert with other words, not a new one for every letter.
  if (island.alert) { Object.assign(island.alert, face); island.key = null; island.render(); } else island.show(face, 1e6);
}
setTimeout(show, 500);
title.addEventListener('input', () => { clearTimeout(pause); pause = setTimeout(show, 260); });

$('#idea').addEventListener('submit', event => {
  event.preventDefault();
  const words = title.value.trim(), more = $('#more').value.trim();
  if (!words) return title.focus();
  const link = new URL(`https://github.com/${REPO}/issues/new`);
  link.searchParams.set('template', 'suggestion.yml');
  link.searchParams.set('title', words);
  link.searchParams.set('idea', words);
  if (more) link.searchParams.set('why', more);
  open(link, '_blank', 'noopener');
});

// Only what the owner of the project gave the label "enhancement" is on the list.
async function list() {
  const place = $('#ideas'), note = $('#ideas-note');
  try {
    const answer = await fetch(`https://api.github.com/repos/${REPO}/issues?state=all&labels=enhancement&per_page=50`, { headers: { Accept: 'application/vnd.github+json' } });
    if (!answer.ok) throw new Error(answer.status);
    const all = (await answer.json()).filter(one => !one.pull_request && (one.state === 'open' || one.state_reason === 'completed'));
    all.sort((a, b) => (a.state === b.state ? (b.reactions?.['+1'] ?? 0) - (a.reactions?.['+1'] ?? 0) : a.state === 'open' ? -1 : 1));
    for (const one of all.slice(0, 20)) {
      const votes = one.reactions?.['+1'] ?? 0, item = document.createElement('li'), link = document.createElement('a'), side = document.createElement('span');
      link.href = `https://github.com/${REPO}/issues/${Number(one.number)}`;
      link.textContent = one.title;
      side.textContent = one.state === 'closed' ? 'Done' : votes === 1 ? '1 vote' : `${votes} votes`;
      side.className = one.state === 'closed' ? 'made' : '';
      item.append(link, side);
      place.append(item);
    }
    $('#vote').hidden = !all.length;
    note.hidden = all.length > 0;
    note.textContent = 'Nothing here yet. Yours can be the first.';
  } catch {
    note.innerHTML = `The list is on GitHub. <a href="https://github.com/${REPO}/issues?q=label%3Aenhancement">See it there.</a>`;
  }
  place.removeAttribute('aria-busy');
}
list();
