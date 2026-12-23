// The page with what is new. Its one island shows all of version 3.4.
import { Island, perform, FILM, SITE } from './island.js';
import { louder, once, say } from './scenes.js';

const $ = selector => document.querySelector(selector);
const still = matchMedia('(prefers-reduced-motion: reduce)');
const island = new Island($('#try-island'), { label: 'What is new in Eiland 3.4' });
island.sets = true;
/// In the app this opens this very page.
island.news = () => setTimeout(() => {
  $('#fresh').scrollIntoView({ behavior: still.matches ? 'auto' : 'smooth' });
  $('#fresh').focus({ preventScroll: true });
});

/// Every one of them starts from an island at rest, and the choices of the page Set Up stay as they are.
const clean = () => { island.clear(); island.touched = false; };
const play = film => { island.watch(film); island.open('music'); };
/// What it does, and what someone hears who does not see it.
const TRY = {
  video: [() => play(FILM), () => `${FILM.title}, a video. With buttons to go ten seconds back or forward`],
  sound: [() => { island.titles = false; play(SITE); }, () => 'Safari, Playing sound'],
  titles: [() => { island.titles = true; play(SITE); }, () => `Titles From Every App is on. Now it says ${SITE.known.title}, ${SITE.known.artist}`],
  beat: [() => { island.follows = true; island.play(1); island.open('music'); }, () => 'Bars Follow the Sound is on'],
  setup: [() => island.open('setup'), () => 'Set up Eiland. Four switches'],
  update: [() => island.renew('3.5'), () => (island.updates ? 'Eiland 3.5. Updated. Click to see what\'s new' : 'Eiland 3.5. New version. Click to install it')],
};
for (const button of document.querySelectorAll('[data-try]')) button.addEventListener('click', event => {
  const [run, words] = TRY[button.dataset.try];
  island.listeners.forEach(call => call());
  clean();
  run();
  say(words());
  // Whoever came with the keyboard goes on at the switches.
  if (button.dataset.try === 'setup') { island.touched = true; if (!event.detail) island.view.querySelector('[role=switch]').focus(); }
});
// The key for more volume only shows here once that is turned on.
louder($('#louder'), island, () => { if (!island.alert?.level) clean(); island.levels = true; });
once($('#try'), () => perform(island, [[500, () => island.watch(FILM)], [900, () => island.open('music')]]));
