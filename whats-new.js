// The page with what is new. Its one island shows the home of version 3.5, and the room behind it follows.
import { Island } from './island.js';
import { House, around } from './house.js';
import { once, say } from './scenes.js';

const $ = selector => document.querySelector(selector);
const still = matchMedia('(prefers-reduced-motion: reduce)');
const island = new Island($('#try-island'), { label: 'What is new in Eiland 3.5' });
const house = island.furnish(new House(island));
around($('#try'), house);
/// In the app this opens this very page.
island.news = () => setTimeout(() => {
  $('#fresh').scrollIntoView({ behavior: still.matches ? 'auto' : 'smooth' });
  $('#fresh').focus({ preventScroll: true });
});

const lamp = house.find('floor'), fan = house.find('fan');
/// What it does, and what someone hears who does not see it.
const TRY = {
  movie: [() => { house.show('all'); house.run('movie'); }, () => 'Movie Night. The lamps are at 15% and the curtains close'],
  night: [() => { house.show('all'); house.run('night'); }, () => 'Good Night. The lamps are off'],
  morning: [() => { house.show('all'); house.run('morning'); }, () => 'Good Morning. The lamps are on and the curtains open'],
  lamp: [() => { house.show('all', 'floor'); house.color(lamp); }, () => `${lamp.name}, now in another color`],
  fan: [() => { house.show('all', 'fan'); house.slide(fan, fan.on && fan.level > 25 ? (fan.level - 25) / 100 : 1); }, () => `${fan.name}, ${house.status(fan)}`],
  door: [() => { house.show('hall'); const door = house.find('door'); door.on = false; house.changed(); house.press(door); }, () => 'Unlock Front Door? It asks before it opens'],
  update: [() => { island.clear(); island.touched = false; island.renew('3.6'); }, () => (island.updates ? 'Eiland 3.6. Updated. Click to see what\'s new' : 'Eiland 3.6. New version. Click to install it')],
};
for (const button of document.querySelectorAll('[data-try]')) button.addEventListener('click', () => {
  const [run, words] = TRY[button.dataset.try];
  island.listeners.forEach(call => call());
  run();
  say(words());
});
once($('#try'), () => island.open('house'));
