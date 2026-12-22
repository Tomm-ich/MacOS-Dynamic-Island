// The page with what is new. Its one island shows all of version 3.3.
import { Island, perform } from './island.js';
import { FILES, MEETING, once } from './scenes.js';

const $ = selector => document.querySelector(selector);
const island = new Island($('#try-island'), { label: 'What is new in Eiland 3.3' });
island.calendar = true;

const TRY = {
  calendar: () => island.open('calendar'),
  meeting: () => island.show(MEETING, 12),
  file: () => island.offer(FILES[0]),
  minutes: () => { island.end('timer'); island.open('home'); },
  music: () => { island.shuffle = true; island.play(1); island.open('music'); },
  small: () => { island.close(); island.dismiss(); island.play(1); island.setSmall(true); },
};
for (const button of document.querySelectorAll('[data-try]')) button.addEventListener('click', () => {
  island.listeners.forEach(call => call());
  island.touched = false;
  island.small = button.dataset.try === 'small';
  TRY[button.dataset.try]();
  if (button.dataset.try === 'minutes') setTimeout(() => island.glide(5, 18), 500);
});
once($('#try'), () => perform(island, [[500, () => island.open('calendar')]]));
