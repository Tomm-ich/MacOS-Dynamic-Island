// What happens in the islands of this website. Names, scores and files are made up.
import { cover } from './island.js';

/// A call that began two minutes ago. macOS tells which app it is, and not who you talk to.
export const call = () => ({ title: 'FaceTime', detail: 'In a call', app: 'facetime', color: 'var(--green)', counts: true, attached: true, started: performance.now() / 1000 - 135 });
export const CHARGED = { icon: 'bolt', color: 'var(--green)', title: 'Charging', detail: 'Battery 80%', plug: 80 };
export const BUDS = { icon: 'buds', title: 'AirPods Pro', detail: 'Connected', battery: 84 };
export const GOAL = { icon: 'ball', color: 'var(--red)', title: 'Ajax – PSV', detail: 'Goal, 12th minute', value: '1-0' };
export const MEETING = { title: 'Design Review', join: 'Zoom', color: '#1d99f5' };

const thumb = (index, box) => cover(index).replace('0 0 200 200', box);
/// What can be done with a file depends on its kind, as in Sources/EilandCore/Files.swift. A sound cannot be made smaller,
/// and a document can only be sent.
export const FILES = [
  {
    title: 'Holiday.heic', size: '3 MB', art: `<span class="paper">${thumb(0, '0 40 200 140')}</span>`,
    ways: { send: {}, smaller: { title: 'Holiday (smaller).heic', size: '1.4 MB' }, convert: { label: 'To JPEG', title: 'Holiday.jpg', size: '4.2 MB' } },
  },
  {
    title: 'First snow.mov', size: '212 MB', art: `<span class="paper film">${thumb(2, '0 40 200 112')}</span>`,
    ways: { send: {}, smaller: { title: 'First snow (smaller).mov', size: '58 MB' }, convert: { label: 'To MP4', title: 'First snow.mp4', size: '212 MB' } },
  },
  {
    title: 'Interview.wav', size: '48 MB', art: '<span class="paper sound"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 10.5v3M7.5 7v10M12 4v16M16.5 8v8M21 10.5v3" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg></span>',
    ways: { send: {}, convert: { label: 'To M4A', title: 'Interview.m4a', size: '8 MB' } },
  },
  {
    title: 'Tickets.pdf', size: '340 KB', art: '<span class="paper page"><svg viewBox="0 0 30 36" aria-hidden="true"><path d="M5 9.5h12M5 15h20M5 20.5h20M5 26h13" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round"/></svg></span>',
    ways: { send: {} },
  },
];

/// A download that takes a few seconds.
const FILE = 'Road trip.zip';
export function download(island, from = 0.08) {
  clearInterval(island.loading);
  let progress = from;
  const size = part => part < 0.5 ? `${Math.round(part * 2000)} MB` : `${+(part * 2).toFixed(2)} GB`;
  const step = () => island.task('download', { title: FILE, detail: `${size(progress)} of 2 GB`, icon: 'fetch', color: 'var(--sky)', progress, attached: true });
  step();
  island.loading = setInterval(() => {
    if (!island.tasks.download) return clearInterval(island.loading);
    progress = Math.min(1, progress + 0.022 + Math.random() * 0.03);
    if (progress < 1) return step();
    clearInterval(island.loading);
    island.end('download');
    island.show({ icon: 'down', color: 'var(--sky)', title: FILE, detail: 'Downloaded', good: true }, 5);
  }, 160);
}

/// Calls once, when enough of an element is in view.
export const once = (element, call, amount = 0.6) => {
  const watch = new IntersectionObserver(([entry]) => { if (entry.isIntersecting) { watch.disconnect(); call(); } }, { threshold: amount });
  watch.observe(element);
};
/// A button that works like a key for more volume: one step at once, and after a moment it glides until it is let go.
export function held(button, { press, hold, release }) {
  let wait = 0, by = null;
  const down = how => { if (by) return; by = how; press(); wait = setTimeout(hold, 380); };
  const up = () => { if (!by) return; by = null; clearTimeout(wait); release(); };
  button.classList.add('keyed');
  button.addEventListener('pointerdown', event => { if (!event.button) { button.setPointerCapture(event.pointerId); down('pointer'); } });
  for (const name of ['pointerup', 'pointercancel', 'blur']) button.addEventListener(name, up);
  button.addEventListener('contextmenu', event => { if (by) event.preventDefault(); });
  button.addEventListener('keydown', event => { if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); down('key'); } });
  button.addEventListener('keyup', up);
  // A screen reader presses it without a pointer or a key.
  button.addEventListener('click', event => { if (!event.detail && !by) { down('click'); up(); } });
}
/// The same for the bar in an island. It says how loud it is once it is let go.
export const louder = (button, island, before = () => {}) => held(button, {
  press: () => { before(); island.listeners.forEach(call => call()); island.touched = true; island.louder(); },
  hold: () => island.hold(),
  release: () => { island.letGo(); say(`Volume ${Math.round(island.volume * 100)}%`); },
});
/// For whoever listens to the page.
export const say = text => {
  const place = document.querySelector('#hear');
  place.textContent = '';
  setTimeout(() => { place.textContent = text; }, 50);
};
