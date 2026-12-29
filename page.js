// What this page does around its islands. Nothing here talks to a server.
import { Island, perform, FILM, NOTCH, PILL, BELOW } from './island.js';
import { call, CHARGED, BUDS, GOAL, MEETING, download, held, louder, once, say } from './scenes.js';
import { files } from './files.js';
import { House, around } from './house.js';

const $ = selector => document.querySelector(selector), $$ = selector => [...document.querySelectorAll(selector)];
const still = matchMedia('(prefers-reduced-motion: reduce)');
const clamp = (value, low = 0, high = 1) => Math.min(high, Math.max(low, value));
const ease = t => t * t * (3 - 2 * t);
/// From 0 to 1 while `value` goes from a to b.
const part = (value, a, b) => ease(clamp((value - a) / (b - a)));

// MARK: Hero

const hero = new Island($('#hero-island'), { label: 'A working copy of Eiland' });
const intro = perform(hero, [
  [700, i => i.play(0)],
  [1500, i => i.open('music')],
]);

const bar = new Island($('#bar-island'), { metrics: PILL, label: 'Eiland, on this page' });
$('#bar-island').classList.add('away');
bar.away = true;

/// The page has one island at a time. What runs in the first one goes on in the bar while you read.
function hand(from, to) {
  Object.assign(to, { order: [...from.order], tasks: { ...from.tasks }, timer: from.timer, song: from.song, film: from.film, playing: from.playing, position: from.position, since: from.since, page: null, alert: null });
  to.key = null;
  to.render();
}
let above = true;
new IntersectionObserver(([entry]) => {
  const now = entry.isIntersecting;
  if (now === above) return;
  above = bar.away = now;
  if (now) { hand(bar, hero); bar.wind(); } else hand(hero, bar);
  $('#bar-island').classList.toggle('away', now);
}, { rootMargin: '-52px 0px 0px 0px' }).observe($('#hero'));

const section = $('#hero'), stage = $('.stage'), mac = $('#hero-mac'), first = $('.hero-text'), second = $('.rest-text');
section.classList.add('moves');
let scene = 0;
function zoom() {
  scene = 0;
  const box = stage.getBoundingClientRect(), long = section.offsetHeight - stage.offsetHeight, p = clamp((52 - section.getBoundingClientRect().top) / Math.max(1, long));
  if (box.bottom < 0) return;
  const wide = mac.offsetWidth, tall = mac.offsetHeight, top = second.offsetHeight + clamp(box.height * 0.05, 24, 56);
  // The whole Mac, or on a low screen as much of it as shows what matters.
  const small = Math.min(Math.min(box.width * 0.86, 1240) / (wide * 1.13), Math.max(0.2, (box.height - top - 40) / tall));
  const air = Math.max(0, (box.height - top - tall * small) / 2 - 24);
  let t = part(p, 0.06, 0.74);
  // Zooming is what Reduce Motion is about. Then the one picture makes way for the other.
  if (still.matches) t = p > 0.4 ? 1 : 0;
  const scale = Math.exp(Math.log(small) * t);
  mac.style.transform = `translateY(${(top + air) * part(t, 0.25, 1)}px) scale(${scale})`;
  stage.style.setProperty('--near', 1 - part(t, 0.1, 0.55));
  first.style.opacity = 1 - part(p, 0.03, 0.2);
  first.style.visibility = p > 0.2 ? 'hidden' : '';
  second.style.opacity = part(p, 0.58, 0.78);
  if (still.matches) { first.style.opacity = 1 - t; first.style.visibility = t ? 'hidden' : ''; second.style.opacity = t; }
  second.style.transform = `translateY(${air}px)`;
  // At rest there is nothing to see, and that is what this part is about.
  if (p > 0.3 && hero.page && !hero.held) { intro.stop(); hero.held = true; hero.close(); }
  if (p > 0.4 && !hero.quiet) { hero.quiet = hero.order; hero.order = []; hero.render(); }
  if (p > 0.86 && hero.quiet?.length !== 0 && hero.quiet && !hero.order.length) { hero.order = hero.quiet.length ? hero.quiet : ['music']; hero.playing = true; hero.since = performance.now() / 1000; hero.quiet = []; hero.render(); }
  if (p < 0.2 && hero.quiet) { if (!hero.order.length) hero.order = hero.quiet.length ? hero.quiet : ['music']; hero.quiet = null; hero.held = false; if (!hero.touched) hero.page = hero.order[0]; hero.render(); }
}
const queue = () => { scene ||= requestAnimationFrame(zoom); };
addEventListener('scroll', queue, { passive: true });
addEventListener('resize', queue);
zoom();

// MARK: Cards

const SHOTS = {
  music: [[300, i => i.play(1)], [900, i => i.open('music')]],
  minutes: [[300, i => i.open('home')], [900, i => i.glide(5, 12)]],
  call: [[300, i => i.task('call', call())], [900, i => i.open('call')]],
  download: [[300, i => i.task('download', { title: 'Road trip.zip', detail: '1.24 GB of 2 GB', icon: 'fetch', color: 'var(--sky)', progress: 0.62, attached: true })], [900, i => i.open('download')]],
  news: [[300, i => i.show(CHARGED, 1e6)], [3200, i => i.show(BUDS, 1e6)]],
  calendar: [[300, i => { i.calendar = true; i.open('calendar'); }]],
  meeting: [[300, i => i.event(MEETING, 1e6)]],
  three: [[300, i => i.play(0)], [700, i => i.start(272)], [700, i => i.task('build', { title: 'Building firmware', icon: 'hammer', color: 'var(--cyan)', dark: true, attached: true, started: performance.now() / 1000 - 84 })]],
};
const shots = {};
for (const shot of $$('[data-shot]')) {
  const host = document.createElement('div');
  shot.append(host);
  const island = new Island(host, { label: shot.parentElement.querySelector('h3').textContent });
  shots[shot.dataset.shot] = island;
  const scene = () => { island.clear(); return perform(island, SHOTS[shot.dataset.shot]); };
  let soon = 0;
  once(shot, () => {
    // Nobody finds a bare notch where a call should be: a moment after it is over, the scene comes back.
    island.onRender = () => {
      clearTimeout(soon);
      if (island.seen && !island.order.length && !island.page && !island.alert) soon = setTimeout(scene, 1800);
    };
    scene();
  });
}

// Off until you turn it on. Then it shows what it does right away.
const songs = $('#songs'), watch = $('#watch'), { music } = shots;
const take = () => { music.listeners.forEach(call => call()); music.touched = true; };
music.onChange = () => { songs.checked = music.newSongs; watch.textContent = music.film ? 'Play a song' : 'Play a video'; };
songs.addEventListener('change', () => { take(); music.setNewSongs(songs.checked); music.onChange(); });
// The island has room for one of them. The video takes the place of the song.
watch.addEventListener('click', () => { take(); if (music.film) music.play(); else music.watch(FILM); music.open('music'); music.onChange(); say(`Now playing: ${music.track.title}, ${music.track.artist}`); });

// MARK: Files

const desktop = new Island($('#files-island'));
const shelf = files($('#files'), desktop);
once($('#files'), shelf.show, 0.75);

// MARK: Home

const living = new Island($('#living-island'), { label: 'A working copy of the page Home' });
around($('#living'), living.furnish(new House(living)));
once($('#living'), () => {
  let soon = 0;
  // Beside a dark room a bare notch would tell nothing, so the page comes back.
  living.onRender = () => { clearTimeout(soon); if (living.seen && !living.page && !living.alert) soon = setTimeout(() => living.open('house'), 1800); };
  living.open('house');
}, 0.4);

// MARK: With and without a notch

const play = new Island($('#play-island'), { metrics: PILL });
once($('#play'), () => perform(play, [[300, i => i.play(2)], [1000, i => i.open('music')]]));
$$('[name=kind]').forEach(input => {
  input.checked = input.value === 'pill';
  input.addEventListener('change', () => {
    const { value } = input;
    play.setMetrics(value === 'notch' ? NOTCH : PILL, value === 'glass');
    for (const [wall, kind] of [['dusk', 'notch'], ['lagoon', 'pill'], ['sand', 'glass']]) $('#play').classList.toggle(wall, value === kind);
  });
});
const TRY = {
  music: i => { i.play(i.song + (i.playing ? 1 : 0)); i.open('music'); },
  timer: i => { i.start(300); i.open('timer'); },
  download: i => { i.close(); download(i); },
  goal: i => i.show(GOAL, 4),
};
/// What someone hears who does not see it.
const HEARD = {
  music: i => `Now playing: ${i.track.title}, ${i.track.artist}`,
  timer: () => 'A timer of 5 minutes has started',
  download: i => `${i.tasks.download.title} is downloading`,
  goal: () => `${GOAL.title}, ${GOAL.value}. ${GOAL.detail}`,
};
$$('[data-try]').forEach(button => button.addEventListener('click', () => {
  const what = button.dataset.try;
  play.listeners.forEach(call => call());
  TRY[what](play);
  say(HEARD[what](play));
}));
louder($('#turn-up'), play);

// MARK: Focus

const blocks = [...$('#rounds').children];
$('#round').addEventListener('click', () => {
  if (bar.timer?.name === 'Focus') { bar.end('timer'); follow(); return say('The round has stopped.'); }
  bar.start(1500, 'Focus');
  bar.open('timer');
  setTimeout(() => { if (bar.page === 'timer' && !bar.hovering) bar.close(); }, 3200);
  $('#round-note').textContent = 'Your round has started. Look at the top of this page.';
  say('A focus round of 25 minutes has started.');
  follow();
});
/// The first round on the page runs along with the island at the top, as long as someone can see it.
let along = 0, near = false;
function follow() {
  // On the smallest screens there is no island at the top that would ring.
  if (bar.timer?.name === 'Focus' && !bar.left()) return bar.tick();
  const runs = bar.timer?.name === 'Focus', left = runs ? bar.left() : 0, block = blocks[0];
  $('#rounds').classList.toggle('runs', runs);
  block.firstChild.textContent = runs ? `${Math.floor(left / 60)}:${String(left % 60).padStart(2, '0')}` : '25';
  block.style.setProperty('--done', runs ? `${Math.max(3, (1 - left / bar.timer.total) * 100)}%` : '0%');
  $('#round').textContent = runs ? 'Stop the round' : 'Start a round';
  if (!runs) $('#round-note').textContent = 'It runs in the island at the top of this page, while you read on.';
  const counts = near && left > 0 && bar.timer.left == null;
  if (counts === !!along) return;
  clearInterval(along);
  along = counts ? setInterval(follow, 500) : 0;
}
bar.onRender = follow;
new IntersectionObserver(([entry]) => { near = entry.isIntersecting; follow(); }).observe($('#rounds'));

// MARK: Menu bar icons

const GLYPHS = {
  wifi: '<path d="M2.6 9.4a13.3 13.3 0 0 1 18.8 0M6 13.2a8.5 8.5 0 0 1 12 0" fill="none" stroke="currentColor" stroke-width="2.6"/><circle cx="12" cy="17.5" r="2.3"/>',
  search: '<circle cx="10.5" cy="10.5" r="6.5" fill="none" stroke="currentColor" stroke-width="2.2"/><path d="M15.5 15.5l5 5" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"/>',
  cloud: '<path d="M7 19a5 5 0 0 1-.6-9.96A6.5 6.5 0 0 1 19 10.5 4.3 4.3 0 0 1 18 19z"/>',
  clip: '<rect x="5" y="4.5" width="14" height="16.5" rx="3"/><rect x="8.5" y="2.5" width="7" height="4.5" rx="1.5"/>',
  bell: '<path d="M12 2.5a6 6 0 0 0-6 6v4.2L4.3 16c-.4.8.1 1.7 1 1.7h13.4c.9 0 1.4-.9 1-1.7L18 12.7V8.5a6 6 0 0 0-6-6zM9.7 19.2a2.4 2.4 0 0 0 4.6 0z"/>',
  key: '<path fill-rule="evenodd" d="M8 6a6 6 0 1 0 5.7 8H15v3h3.5v-3H21v-3.5h-7.3A6 6 0 0 0 8 6zm0 4a2 2 0 1 1 0 4 2 2 0 0 1 0-4z"/>',
  more: '<path d="M11 6l-6 6 6 6M19 6l-6 6 6 6" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>',
};
const icons = new Island($('#icons-island')), tray = $('#icons .tray'), kinds = ['wifi', 'search', 'cloud', 'clip', 'bell', 'key'];
/// How many icons fit between the island, as wide as it is now, and the corner.
function room(side) {
  // The same sizes as .tray in the style, which is tighter on the smallest phones.
  const { width } = tray.parentElement.getBoundingClientRect(), tight = width < 300, pitch = tight ? 26 : 30, edge = tight ? 10 : 15;
  return Math.max(1, Math.min(kinds.length, Math.floor((width / 2 - (92.5 + side) * (icons.u || 1) - edge) / pitch)));
}
function layTray() {
  const all = kinds.slice(0, room(0)), fits = room(icons.order.length && !icons.small ? 40 : 0), hides = all.length > fits;
  const shown = hides ? all.slice(0, fits - 1) : all;
  tray.innerHTML = [...shown, ...(hides ? ['more'] : [])].map(name => `<svg viewBox="0 0 24 24">${GLYPHS[name]}</svg>`).join('');
  return all.length - shown.length;
}
new ResizeObserver(layTray).observe($('#icons'));
$('#make-room').addEventListener('click', () => {
  const plays = icons.order.length > 0;
  // The icons go first, and only come back once the island is small again.
  if (plays) { icons.clear(); setTimeout(layTray, 260); say('The island is small again, and all icons are back.'); return label(); }
  icons.order = ['music'];
  const hidden = layTray();
  icons.order = [];
  setTimeout(() => { icons.play(0); label(); }, 140);
  say(`The island grows.${hidden === 1 ? ' 1 icon steps aside.' : hidden ? ` ${hidden} icons step aside.` : ''}`);
});
$('#small').addEventListener('change', event => {
  // Growing: first the icons, then the island. Getting smaller goes the other way around.
  const small = event.target.checked;
  if (!small) { icons.small = false; layTray(); icons.small = true; }
  setTimeout(() => icons.setSmall(small), small ? 0 : 140);
  if (small) { icons.small = true; setTimeout(layTray, 260); }
});
const label = () => { $('#make-room').textContent = icons.order.length ? 'Stop the song' : 'Play a song'; };
layTray();

// MARK: Volume

const loud = new Island($('#volume-island')), popup = $('#volume .popup'), only = $('#once');
let leaving, steps;
/// The pop-up of macOS goes from step to step, also while the key is held.
function step() {
  if (loud.volume >= 1 && !popup.classList.contains('on')) loud.volume = 0.25;
  loud.volume = Math.min(1, loud.volume + 1 / 16);
  popup.querySelector('i').style.width = `${loud.volume * 100}%`;
  popup.classList.add('on');
  clearTimeout(leaving);
  leaving = setTimeout(() => popup.classList.remove('on'), 1400);
}
const press = () => { if (only.checked) { popup.classList.remove('on'); loud.louder(); } else step(); };
held($('#louder'), {
  press,
  hold: () => { if (only.checked) loud.hold(); else steps = setInterval(step, 100); },
  release: () => { clearInterval(steps); loud.letGo(); say(`Volume ${Math.round(loud.volume * 100)}%`); },
});
only.addEventListener('change', () => { loud.dismiss(); press(); });
once($('#volume'), press);

// MARK: Terminal

const desk = new Island($('#desk-island')), log = $('#log');
const COLORS = { green: '#30d158', orange: '#ff9230', red: '#ff4245', yellow: '#ffd600', blue: '#3cd3fe', purple: '#db34f2', pink: '#ff375f', white: '#ffffff', cyan: '#3cd3fe' };
const DARK = ['yellow', 'white', 'cyan', 'blue'];
const ICONS = { bicycle: 'bike', 'soccerball': 'ball', 'cup.and.saucer.fill': 'cup', 'timer': 'timer', 'bolt.fill': 'bolt', 'phone.fill': 'phone', 'music.note': 'note', house: 'house' };
function print(text, said = true) {
  const line = document.createElement('p');
  // A command breaks between its words, never inside "--title".
  if (said) line.textContent = text;
  else for (const word of `% ${text}`.split(/(?<= )/)) line.append(Object.assign(document.createElement('span'), { textContent: word }));
  line.className = said ? 'said' : '';
  log.append(line);
  while (log.children.length > 40) log.firstChild.remove();
  log.scrollTop = log.scrollHeight;
}
/// In seconds, for what the app understands: 25, 90s, 5:00, 1h15.
function length(text) {
  let m;
  if (/^\d+([.,]\d+)?$/.test(text)) return parseFloat(text.replace(',', '.')) * 60;
  if ((m = text.match(/^(\d+):(\d\d)(?::(\d\d))?$/))) return m[3] ? m[1] * 3600 + m[2] * 60 + +m[3] : m[1] * 60 + +m[2];
  if ((m = text.match(/^(?:(\d+)h)?(?:(\d+)m?)?(?:(\d+)s)?$/)) && (m[1] || m[2] || m[3])) return (m[1] || 0) * 3600 + (/^\d+s$/.test(text) ? parseInt(text) : (m[2] || 0) * 60 + +(m[3] || 0));
  return null;
}
function moment(text) {
  const clock = text.match(/^(\d\d?):(\d\d)$/);
  if (!clock) return length(text);
  const then = new Date();
  then.setHours(+clock[1], +clock[2], 0, 0);
  if (then <= new Date()) then.setDate(then.getDate() + 1);
  return (then - Date.now()) / 1000;
}
const split = line => [...line.matchAll(/"([^"]*)"|'([^']*)'|(\S+)/g)].map(m => m[1] ?? m[2] ?? m[3]);
let following;
function run(line) {
  print(line, false);
  const words = split(line.replace(/[“”]/g, '"').replace(/—/g, '--'));
  if (!words.length) return;
  if (words[0] === 'clear') return log.replaceChildren();
  if (words[0] !== 'eiland') return print('This little Terminal only knows eiland. Try: eiland timer 1');
  const [, verb, ...rest] = words, seconds = performance.now() / 1000;
  const options = {}, names = [];
  for (let k = 0; k < rest.length; k++) {
    if (!rest[k].startsWith('--')) { names.push(rest[k]); continue; }
    const [name, ...value] = rest[k].slice(2).split('=');
    options[name] = ['alert', 'done', 'failed', 'if-running'].includes(name) ? true : value.length ? value.join('=') : rest[++k] ?? '';
  }
  const own = () => {
    const news = {};
    if (options.title) news.title = options.title;
    if (options.text != null) news.detail = options.text;
    if (options.value != null) news.value = options.value.slice(0, 12);
    if (options.icon) news.icon = ICONS[options.icon] ?? 'terminal';
    if (options.color) { news.color = COLORS[options.color] ?? COLORS.cyan; news.dark = DARK.includes(options.color); }
    if (options.progress != null) news.progress = options.progress === 'unknown' ? null : clamp(parseFloat(options.progress) / 100);
    if (options.until) { const left = moment(options.until); if (left) news.until = seconds + left; }
    return news;
  };
  switch (verb) {
    case 'timer': {
      if (names[0] === 'stop') return desk.timer ? desk.end('timer') : print('No timer is running');
      if (names[0] === 'focus') { desk.dismiss(); desk.close(); return desk.start(1500, 'Focus'); }
      const left = length(names[0] ?? '');
      if (!left || left > 86400) return print("give a duration, for example 25, 90s or 1h15m, or 'focus' or 'stop'");
      desk.dismiss();
      desk.close();
      return desk.start(left);
    }
    case 'run': {
      if (!names.length) return print('usage: eiland run [options] <command>');
      clearTimeout(following);
      const title = options.title || names.slice(0, 2).join(' ');
      desk.dismiss();
      desk.close();
      desk.task('run', { title, detail: null, icon: 'terminal', color: COLORS.cyan, dark: true, attached: true, started: seconds, ...own() });
      desk.first('run');
      following = setTimeout(() => {
        if (!desk.tasks.run) return;
        const color = desk.tasks.run.color, icon = desk.tasks.run.icon;
        desk.end('run');
        desk.show({ icon, color, title, detail: 'Done after 0:06', good: true }, 5);
      }, 6000);
      return;
    }
    case 'start': case 'update': {
      const id = names[0];
      if (names.length !== 1) return print(`usage: eiland ${verb} <name> [options]`);
      // The match of the example may not have begun yet. In the app it would have.
      if (verb === 'update' && !desk.tasks[id]) { if (id !== 'match') return print('This activity is not running'); desk.task('match', { title: 'Ajax – PSV', icon: 'ball', color: COLORS.red, value: '0-0' }); }
      desk.dismiss();
      desk.close();
      desk.task(id, { ...(verb === 'start' ? { title: id } : {}), ...own() });
      if (verb === 'start') desk.first(id);
      const task = desk.tasks[id];
      if (options.alert) desk.show({ icon: task.icon, color: task.color, title: task.title, detail: task.detail ?? '', value: task.value }, 5);
      return;
    }
    case 'stop': {
      const task = desk.tasks[names[0]];
      if (!task) return print('This activity is not running');
      desk.end(names[0]);
      if (options.done) desk.show({ icon: task.icon, color: task.color, title: task.title, detail: 'Done', good: true });
      return;
    }
    case 'status': {
      const lines = desk.order.filter(id => id !== 'music').map(id => {
        const task = desk.tasks[id];
        return id === 'timer' ? `timer: ${desk.words(id)}` : `${id}: ${[task.title, task.detail, task.value, task.until && desk.words(id), task.progress != null && `${Math.round(task.progress * 100)}%`].filter(Boolean).join(', ')}`;
      });
      return print(lines.join('\n') || 'Nothing in the island right now');
    }
    case 'version': case '--version': return print('Eiland 3.5');
    case 'help': case '--help': case '-h': case undefined: return print('eiland run, start, update, stop, timer, status, demo');
    case 'demo': return perform(desk, [[0, i => i.play(0)], [900, i => i.open('music')], [2200, i => i.show(BUDS, 2.5)], [2900, i => i.show(GOAL, 3)]]);
    default: return print(`unknown command '${verb}'. Try: eiland help`);
  }
}
$('#prompt').addEventListener('submit', event => {
  event.preventDefault();
  const field = $('#command'), line = field.value.trim() || field.placeholder;
  field.value = '';
  run(line);
});
let typing = 0;
$$('[data-run]').forEach(button => button.addEventListener('click', async () => {
  const field = $('#command'), line = button.dataset.run, mine = ++typing;
  if (!still.matches) for (let k = 2; k < line.length; k += 3) { field.value = line.slice(0, k); field.scrollLeft = 1e5; await new Promise(go => setTimeout(go, 16)); if (mine !== typing) return; }
  field.value = '';
  run(line);
}));
print('Type a command, or choose one below.');
once($('#desk'), () => desk.listeners.length && desk.render());

// MARK: Download

const pocket = !/Mac|Win|Linux x86|CrOS/.test(navigator.platform) || navigator.maxTouchPoints > 1;
if (pocket) {
  // A phone has no use for a Mac app, but it can bring the page to the Mac.
  for (const link of $$('[data-download]')) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = link.className;
    button.textContent = link.classList.contains('small') ? 'Share' : 'Send to your Mac';
    button.addEventListener('click', async () => {
      const page = { title: 'Eiland', text: 'A Dynamic Island for your Mac', url: document.querySelector('[rel=canonical]').href };
      if (navigator.share) return navigator.share(page).catch(() => {});
      await navigator.clipboard?.writeText(page.url);
      const label = button.textContent;
      button.textContent = 'Link copied';
      say('Link copied');
      setTimeout(() => { button.textContent = label; }, 2500);
    });
    link.replaceWith(button);
  }
} else {
  // A page cannot see how far a download is. It can tell what comes next.
  $$('[data-download]').forEach(link => link.addEventListener('click', () => setTimeout(() => {
    const title = $('#install-title');
    // Far away it is better to be there at once than to watch the whole page go by.
    const far = Math.abs(title.getBoundingClientRect().top) > innerHeight * 2;
    title.scrollIntoView({ behavior: still.matches || far ? 'auto' : 'smooth', block: 'start' });
    title.focus({ preventScroll: true });
    setTimeout(() => bar.show({ icon: 'down', color: 'var(--sky)', title: 'Open Eiland.dmg', detail: 'When the download is done' }, 8), 900);
  }, 400)));
}

// MARK: One loud button at a time

const loudest = $('.bar .button'), others = new Set();
if (loudest) {
  const watch = new IntersectionObserver(entries => {
    for (const { target, isIntersecting } of entries) isIntersecting ? others.add(target) : others.delete(target);
    loudest.classList.toggle('tinted', others.size > 0);
  });
  $$('main .button:not(.tinted, .glass)').forEach(button => watch.observe(button));
}

// MARK: On your own Mac

const full = $('#full'), look = $('#look');
let own, script;
if (!pocket && /Mac/.test(navigator.platform) && (full.requestFullscreen || full.webkitRequestFullscreen)) {
  look.hidden = false;
  look.addEventListener('click', async () => {
    full.hidden = false;
    try { await (full.requestFullscreen?.({ navigationUI: 'hide' }) ?? full.webkitRequestFullscreen()); } catch { full.hidden = true; }
  });
}
const isFull = () => (document.fullscreenElement ?? document.webkitFullscreenElement) === full;
/// With a notch, the page in full screen stays below it: the screen is then higher than the page.
const hasNotch = () => { const gap = screen.height - innerHeight; return gap >= 24 && gap <= 60; };
function setKind(notch) {
  own.setMetrics(notch ? BELOW : PILL);
  $('[data-full=kind]').textContent = notch ? 'Show without a notch' : 'Show with a notch';
}
for (const name of ['fullscreenchange', 'webkitfullscreenchange']) document.addEventListener(name, () => {
  if (!isFull()) { script?.stop(); full.hidden = true; own?.clear(); look.focus(); return; }
  own ??= new Island($('#full-island'), { label: 'Eiland, on your own Mac' });
  // Safari and Chrome take a moment to slide in, and say how to leave right where the island will be.
  setTimeout(() => {
    setKind(hasNotch());
    $('#full .up').classList.remove('done'); $('#full .below').classList.remove('on');
    script = perform(own, [
      [still.matches ? 800 : 3200, i => { i.play(0); }],
      [700, i => { i.open('music'); $('#full .up').classList.add('done'); }],
      [1200, () => $('#full .below').classList.add('on')],
    ]);
  }, 700);
});
$$('[data-full]').forEach(button => button.addEventListener('click', () => {
  const what = button.dataset.full;
  if (what === 'leave') return (document.exitFullscreen ?? document.webkitExitFullscreen).call(document);
  if (what === 'kind') return setKind(own.metrics === PILL);
  TRY[what](own);
}));

// MARK: The keys of the app, for whichever island is open

document.addEventListener('keydown', event => {
  if (event.target.closest('input, summary, a, video, .seek, .slide, .days') || event.metaKey || event.ctrlKey || event.altKey) return;
  const here = isFull() ? own : [hero, play, desk, bar].find(island => island.page && island.host.contains(document.activeElement));
  if (!here?.page) return;
  const pages = here.pages(), at = pages.indexOf(here.page), within = here.host.contains(event.target);
  if (event.key === 'ArrowRight' || event.key === 'ArrowLeft') {
    here.open(pages[(at + (event.key === 'ArrowRight' ? 1 : pages.length - 1)) % pages.length]);
    here.touched = true;
    if (within) here.view.querySelector('button')?.focus();
    event.preventDefault();
  } else if (event.key === ' ' && isFull() && !event.target.closest('button')) {
    here.do(here.page === 'timer' ? 'hold' : 'toggle', {});
    event.preventDefault();
  }
});
