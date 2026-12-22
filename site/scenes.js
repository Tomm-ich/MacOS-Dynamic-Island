// What happens in the islands of this website. Names, scores and files are made up.
import { cover } from './island.js';

export const CALL = { title: 'Noor', detail: 'FaceTime', icon: 'phone', color: '#30d158', counts: true, attached: true };
export const CHARGED = { icon: 'bolt', color: 'var(--green)', title: 'Charging', detail: 'Battery 80%', plug: 80 };
export const BUDS = { icon: 'buds', title: 'AirPods Pro', detail: 'Connected', battery: 84 };
export const GOAL = { icon: 'ball', color: '#ff453a', title: 'Ajax – PSV', detail: 'Goal, 12th minute', value: '1-0' };
export const MEETING = { icon: 'calendar', color: '#0a84ff', title: 'Design Review', detail: 'In 5 minutes', join: 'Zoom' };

const thumb = (index, box) => cover(index).replace('0 0 200 200', box);
export const FILES = [
  {
    title: 'Sunset.heic', size: '8.4 MB', icon: 'photo', art: `<span class="paper">${thumb(0, '0 40 200 140')}</span>`,
    ways: { send: {}, smaller: { title: 'Sunset small.heic', size: '2.1 MB' }, convert: { label: 'To JPEG', title: 'Sunset.jpg', size: '3.6 MB' } },
  },
  {
    title: 'First snow.mov', size: '212 MB', icon: 'film', art: `<span class="paper film">${thumb(2, '0 40 200 112')}</span>`,
    ways: { send: {}, smaller: { title: 'First snow small.mov', size: '58 MB' }, convert: { label: 'To MP4', title: 'First snow.mp4', size: '131 MB' } },
  },
  {
    title: 'Interview.wav', size: '48 MB', icon: 'wave', art: '<span class="paper sound"><svg viewBox="0 0 24 24" aria-hidden="true"><path d="M3 10.5v3M7.5 7v10M12 4v16M16.5 8v8M21 10.5v3" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round"/></svg></span>',
    ways: { send: {}, smaller: { title: 'Interview small.wav', size: '12 MB' }, convert: { label: 'To M4A', title: 'Interview.m4a', size: '4.6 MB' } },
  },
];

/// A download that takes a few seconds.
const FILE = 'Road trip.zip';
export function download(island, from = 0.08) {
  clearInterval(island.loading);
  let progress = from;
  const step = () => island.task('download', { title: FILE, detail: 'Downloading', icon: 'down', color: '#0a84ff', progress, attached: true });
  step();
  island.loading = setInterval(() => {
    if (!island.tasks.download) return clearInterval(island.loading);
    progress = Math.min(1, progress + 0.022 + Math.random() * 0.03);
    if (progress < 1) return step();
    clearInterval(island.loading);
    island.end('download');
    island.show({ icon: 'down', color: '#0a84ff', title: FILE, detail: 'Downloaded', good: true });
  }, 160);
}

/// Calls once, when enough of an element is in view.
export const once = (element, call, amount = 0.6) => {
  const watch = new IntersectionObserver(([entry]) => { if (entry.isIntersecting) { watch.disconnect(); call(); } }, { threshold: amount });
  watch.observe(element);
};
/// For whoever listens to the page.
export const say = text => {
  const place = document.querySelector('#hear');
  place.textContent = '';
  setTimeout(() => { place.textContent = text; }, 50);
};
