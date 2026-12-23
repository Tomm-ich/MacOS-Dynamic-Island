// The page with what is new. Its one island shows all of version 3.3.
import { Island, perform, NOTCH, PILL } from './island.js';
import { FILES, MEETING, once } from './scenes.js';

const $ = selector => document.querySelector(selector);
const island = new Island($('#try-island'), { label: 'What is new in Eiland 3.3' });
island.calendar = true;

const TRY = {
  calendar: () => island.open('calendar'),
  meeting: () => island.event(MEETING, 12),
  file: () => island.offer(FILES[0]),
  minutes: () => { island.open('home'); setTimeout(() => island.glide(5, 75), 500); },
  music: () => { island.shuffle = true; island.play(1); island.open('music'); },
  songs: () => { island.play(0); island.setNewSongs(true); },
  small: () => { island.start(272); island.play(1); },
  glass: () => { island.play(2); island.open('music'); },
};
for (const button of document.querySelectorAll('[data-try]')) button.addEventListener('click', () => {
  const what = button.dataset.try;
  island.listeners.forEach(call => call());
  // Every one of them starts from an island at rest.
  island.clear();
  Object.assign(island, { touched: false, newSongs: false, shuffle: false, small: what === 'small' });
  island.setMetrics(what === 'glass' ? PILL : NOTCH, what === 'glass');
  TRY[what]();
});
once($('#try'), () => perform(island, [[500, () => island.open('calendar')]]));
