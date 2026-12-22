// The island of Eiland, built again for the web. Its outline, its sizes in points and its springs are those of the app:
// see Sources/EilandCore/Geometry.swift, Views/IslandShape.swift and Views/PanelLayout.swift.
// One point of the app is `--u` in CSS. Songs, names and scores are made up.

const NOTCH = { width: 185, height: 32, floating: false, top: 0 };
const PILL = { width: 100, height: 24, floating: true, top: 3 };
/// In full screen macOS keeps the strip beside the real notch black. The page begins below it, and so does this island.
const BELOW = { width: 185, height: 0, floating: false, top: 0, below: true };
const OPEN = { response: 0.42, damping: 0.76 }, CLOSE = { response: 0.34, damping: 0.88 }, HOVER = { response: 0.28, damping: 0.7 };
/// Half of the area in which the island can move, and its height. In points.
const HALF = 280, DEEP = 270;

const still = matchMedia('(prefers-reduced-motion: reduce)');

// MARK: Pictures

const stroke = (d, width = 2) => `<path d="${d}" fill="none" stroke="currentColor" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round"/>`;
const solid = d => `<path d="${d}" fill="currentColor" stroke="currentColor" stroke-width="1.6" stroke-linejoin="round"/>`;
const PICTURES = {
  play: solid('M7 4.5v15l12.5-7.5z'),
  pause: '<rect x="5" y="3.5" width="5" height="17" rx="1.4"/><rect x="14" y="3.5" width="5" height="17" rx="1.4"/>',
  next: solid('M2.5 6.5v11l9-5.5zM12.5 6.5v11l9-5.5z'),
  previous: solid('M21.5 6.5v11l-9-5.5zM11.5 6.5v11l-9-5.5z'),
  close: stroke('M5.5 5.5l13 13M18.5 5.5l-13 13', 2.3),
  shuffle: stroke('M3 7.2h3.2c1.9 0 3 .8 4 2.3l3.6 5c1 1.5 2.1 2.3 4 2.3H20.5M3 16.8h3.2c1.9 0 3-.8 4-2.3M13.8 9.5c1-1.5 2.1-2.3 4-2.3h2.7M18 4.4l2.9 2.8L18 10M18 14l2.9 2.8-2.9 2.8', 2),
  repeat: stroke('M4 11.5v-1a4 4 0 0 1 4-4h11.5M16.8 3.5l3 3-3 3M20 12.5v1a4 4 0 0 1-4 4H4.5M7.2 14.5l-3 3 3 3', 2),
  once: stroke('M4 11.5v-1a4 4 0 0 1 4-4h5M20 13v.5a4 4 0 0 1-4 4H4.5M7.2 14.5l-3 3 3 3', 2) + stroke('M17.4 4.6l2.2-1.5v7', 2.1),
  calendar: '<path fill-rule="evenodd" d="M7.5 2.2a1 1 0 0 1 1 1V4h7v-.8a1 1 0 1 1 2 0V4h.5a3.5 3.5 0 0 1 3.5 3.5v10A3.5 3.5 0 0 1 18 21H6a3.5 3.5 0 0 1-3.5-3.5v-10A3.5 3.5 0 0 1 6 4h.5v-.8a1 1 0 0 1 1-1zM4.5 10v7.5c0 .8.7 1.5 1.5 1.5h12c.8 0 1.5-.7 1.5-1.5V10z"/><path d="M7 12h3v2.8H7z"/>',
  camera: '<rect x="2" y="6" width="13.5" height="12" rx="3.4"/><path d="M17 10.7l3.7-2.8c.6-.4 1.3 0 1.3.7v6.8c0 .7-.7 1.1-1.3.7L17 13.3z"/>',
  send: '<path fill-rule="evenodd" d="M20.9 3.1c.5.2.8.7.6 1.3l-5.3 15.5c-.3.8-1.4.9-1.8.2l-3.7-6 5-6.1-6.1 5-6-3.7c-.7-.4-.6-1.5.2-1.8L19.6 2.5c.5-.2 1.1.1 1.3.6z"/>',
  shrink: stroke('M20.5 3.5l-7 7M13.5 5.2v5.3h5.3M3.5 20.5l7-7M10.5 18.8v-5.3H5.2', 2.1),
  convert: stroke('M13.5 3H7.5A2.5 2.5 0 0 0 5 5.5v13A2.5 2.5 0 0 0 7.5 21h9a2.5 2.5 0 0 0 2.5-2.5V8.5zM13.5 3v3.5a2 2 0 0 0 2 2H19M8.8 14.5h6M12.6 11.8l2.7 2.7-2.7 2.7', 1.9),
  photo: '<path fill-rule="evenodd" d="M5.5 4h13A3.5 3.5 0 0 1 22 7.5v9a3.5 3.5 0 0 1-3.5 3.5h-13A3.5 3.5 0 0 1 2 16.5v-9A3.5 3.5 0 0 1 5.5 4zM8 11.3a2.2 2.2 0 1 0 0-4.4 2.2 2.2 0 0 0 0 4.4zM5 17.3h14.2l-4.7-6.2c-.4-.5-1.1-.5-1.5 0l-2.9 3.7-1.3-1.4c-.4-.4-1-.4-1.4 0z"/>',
  film: '<path fill-rule="evenodd" d="M5.5 4h13A3.5 3.5 0 0 1 22 7.5v9a3.5 3.5 0 0 1-3.5 3.5h-13A3.5 3.5 0 0 1 2 16.5v-9A3.5 3.5 0 0 1 5.5 4zM10 8.6v6.8c0 .6.6.9 1.1.6l5-3.4c.5-.3.5-.9 0-1.2l-5-3.4c-.5-.3-1.1 0-1.1.6z"/>',
  wave: stroke('M4 10.5v3M8 7v10M12 4v16M16 8v8M20 10.5v3', 2.3),
  house: stroke('M3.5 11.5L12 4l8.5 7.5M6 10v9.5h12V10M10 19.5v-5h4v5', 1.9),
  note: '<ellipse cx="7" cy="18" rx="3.4" ry="2.7"/><ellipse cx="17" cy="16" rx="3.4" ry="2.7"/>' + stroke('M9.6 18V6.2l10-2.2v12', 1.8),
  timer: stroke('M12 13V8.5M12 21a8 8 0 1 0 0-16 8 8 0 0 0 0 16zM9.5 2h5M18.5 5.5l1.5 1.5', 2),
  target: stroke('M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 16.6a4.6 4.6 0 1 0 0-9.2 4.6 4.6 0 0 0 0 9.2z', 2) + '<circle cx="12" cy="12" r="1.7"/>',
  cup: '<path d="M4 7h13v6a6 6 0 0 1-6 6h-1a6 6 0 0 1-6-6z"/>' + stroke('M17 8.5h1.5a2.7 2.7 0 0 1 0 5.4H16.6M3 21.5h15', 1.8),
  phone: '<path d="M6.6 2.8c.7-.3 1.5 0 1.9.7l1.6 3.3c.3.6.1 1.3-.4 1.8L8.3 10c1.2 2.4 3.3 4.5 5.7 5.7l1.4-1.4c.5-.5 1.2-.7 1.8-.4l3.3 1.6c.7.4 1 1.2.7 1.9-.8 2.2-2.6 3.9-4.7 3.7C9.3 20.4 3.6 14.7 2.9 7.5c-.2-2.1 1.5-3.9 3.7-4.7z"/>',
  down: '<path fill-rule="evenodd" d="M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20zM11 6.5a1 1 0 0 1 2 0v7.1l2.6-2.6a1 1 0 0 1 1.4 1.4l-4.3 4.3a1 1 0 0 1-1.4 0L7 12.4A1 1 0 0 1 8.4 11l2.6 2.6z"/>',
  arrow: stroke('M6.5 17.5l11-11M8.5 6.5h9v9', 2.6),
  buds: '<path d="M4 7.5a3.7 3.7 0 0 1 7.2-1.2c.2.8.2 1.6.2 2.5V19a1.7 1.7 0 0 1-3.4 0v-6.2c-2.2.3-4-1.9-4-5.3z"/><path d="M20 7.5a3.7 3.7 0 0 0-7.2-1.2c-.2.8-.2 1.6-.2 2.5V19a1.7 1.7 0 0 0 3.4 0v-6.2c2.2.3 4-1.9 4-5.3z"/>',
  bolt: '<path d="M13.6 2L5 13.4h5.6L9.4 22 19 10.2h-6z"/>',
  speaker: '<path d="M3 9.3v5.4c0 .6.4 1 1 1h3l4.5 3.9c.6.5 1.5.1 1.5-.7V5.1c0-.8-.9-1.2-1.5-.7L7 8.3H4c-.6 0-1 .4-1 1z"/>' + stroke('M16 9.3a4 4 0 0 1 0 5.4M18.7 6.7a7.7 7.7 0 0 1 0 10.6', 1.9),
  sun: '<circle cx="12" cy="12" r="4.2"/>' + stroke('M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4', 2.1),
  terminal: '<path fill-rule="evenodd" d="M5 3.5h14a3 3 0 0 1 3 3v11a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3v-11a3 3 0 0 1 3-3zM5.7 8a1 1 0 0 0 0 1.4L8.3 12l-2.6 2.6a1 1 0 1 0 1.4 1.4l3.3-3.3a1 1 0 0 0 0-1.4L7.1 8a1 1 0 0 0-1.4 0zM12 14.5a1 1 0 0 0 0 2h5a1 1 0 0 0 0-2z"/>',
  check: '<path fill-rule="evenodd" d="M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20zM17 9.3a1.1 1.1 0 0 0-1.7-1.4l-4.5 5.7-2.2-2.3a1.1 1.1 0 0 0-1.6 1.5l3.1 3.3a1.1 1.1 0 0 0 1.7-.1z"/>',
  ball: stroke('M12 21.5a9.5 9.5 0 1 0 0-19 9.5 9.5 0 0 0 0 19zM12 3v4M20.6 9.3l-3.9 1.2M17.4 19.5l-2.5-3.3M6.6 19.5l2.5-3.3M3.4 9.3l3.9 1.2', 1.7) + '<path d="M12 7.3l4.5 3.2-1.7 5.3H9.2l-1.7-5.3z"/>',
  bulb: '<path d="M12 2.2a7 7 0 0 0-4.2 12.6c.8.6 1.2 1.3 1.2 2.2h6c0-.9.4-1.6 1.2-2.2A7 7 0 0 0 12 2.2zM9.3 18.3h5.4v1.2a2 2 0 0 1-2 2h-1.4a2 2 0 0 1-2-2z"/>',
  bike: stroke('M6 20.3a3.8 3.8 0 1 0 0-7.6 3.8 3.8 0 0 0 0 7.6zM18 20.3a3.8 3.8 0 1 0 0-7.6 3.8 3.8 0 0 0 0 7.6zM6 16.5l3.2-6.2h6.6l2.2 6.2M9.2 10.3l3.5 6.2 3.1-6.2M8 7.7h3M15.8 10.3l-1-4h2.9', 1.8),
};
const picture = name => `<svg class="i" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">${PICTURES[name]}</svg>`;

/// Covers of our own, in flat colours. The first one is also in the film.
const COVERS = [
  `<path fill="#5B3A8E" d="M0 0h200v30H0z"/><path fill="#9A4597" d="M0 30h200v24H0z"/><path fill="#D9557F" d="M0 54h200v24H0z"/><path fill="#F57A5F" d="M0 78h200v24H0z"/><path fill="#FDA651" d="M0 102h200v28H0z"/><circle fill="#FFE3A1" cx="100" cy="104" r="34"/><path fill="#8A3A78" d="M0 130V96C23 96 23 116 46 116S69 122 92 122s29-14 58-14 25-20 50-20v42z"/><path fill="#552A66" d="M0 130v-10c20 0 20-8 40-8s28 17 56 17 32-3 64-3 20-16 40-16v20z"/><path fill="#35215A" d="M0 130h200v70H0z"/><g fill="#FDA651"><rect x="69" y="136" width="62" height="6" rx="3"/><rect x="77" y="149" width="46" height="6" rx="3"/><rect x="84" y="162" width="32" height="6" rx="3"/><rect x="91" y="175" width="18" height="6" rx="3"/></g>`,
  `<path fill="#0E2A47" d="M0 0h200v200H0z"/><circle cx="146" cy="50" r="22" fill="#F4F1DE"/><path fill="#17406B" d="M0 78h30v-22h34v34h26V44h30v52h32V70h48v130H0z"/><path fill="#F2CC8F" d="M12 92h8v10h-8zM40 72h8v10h-8zM40 92h8v10h-8zM98 60h8v10h-8zM98 82h8v10h-8zM162 84h8v10h-8zM180 104h8v10h-8z"/><path fill="#0A1B30" d="M0 150h200v50H0z"/><rect x="34" y="112" width="132" height="50" rx="12" fill="#3FC1C9"/><path fill="#0E2A47" d="M46 122h22v18H46zM76 122h22v18H76zM106 122h22v18h-22zM136 122h20v18h-20z"/><path fill="#F4F1DE" d="M34 148h132v5H34z"/><circle cx="64" cy="164" r="8" fill="#F4F1DE"/><circle cx="136" cy="164" r="8" fill="#F4F1DE"/>`,
  `<path fill="#DCEBF2" d="M0 0h200v200H0z"/><path fill="#B9D6E3" d="M0 120l52-58 40 44 38-60 70 84v70H0z"/><path fill="#fff" d="M52 62l16 18-10 6-8-5-9 7-8-5zM130 46l19 23-12 8-9-7-11 8-7-7z"/><path fill="#7FB2C8" d="M0 150c40-24 70-6 104-8s60-26 96-12v70H0z"/><path fill="#E4572E" d="M88 128h34v36H88z"/><path fill="#8C2F1B" d="M82 130l23-22 23 22z"/><path fill="#FFE8A3" d="M99 142h12v22H99z"/><g fill="#fff"><circle cx="24" cy="30" r="4"/><circle cx="84" cy="24" r="3"/><circle cx="172" cy="34" r="4"/><circle cx="150" cy="104" r="3"/><circle cx="32" cy="104" r="4"/></g>`,
];
const SONGS = [
  { title: 'Last Light on the Bay', artist: 'Paper Harbour', length: 214, tint: '#ff9f5a' },
  { title: 'Night Tram', artist: 'Kite Season', length: 187, tint: '#3fc1c9' },
  { title: 'First Snow on the Fourth Floor', artist: 'Glass Orchard', length: 242, tint: '#9fd3ea' },
];
export const cover = index => `<svg class="cover" viewBox="0 0 200 200" aria-hidden="true">${COVERS[index]}</svg>`;

/// What someone could have planned, by day of the week. The first of today is a video call.
const WEEK = [
  [],
  [['9:30', '9:45 AM', 'Stand-up', '#0a84ff'], ['4:00', '5:00 PM', 'Piano lesson', '#bf5af2']],
  [['11:00', '11:45 AM', 'Interview', '#0a84ff']],
  [['1:00', '2:00 PM', 'Lunch with the team', '#30d158'], ['7:30', '9:00 PM', 'Choir', '#bf5af2']],
  [],
  [['9:30', '9:45 AM', 'Stand-up', '#0a84ff'], ['6:15', '7:00 PM', 'Train to the coast', '#ff9f0a']],
  [['10:00', '11:00 AM', 'Farmers’ market', '#30d158']],
];
const TODAY = [['10:00', '10:45 AM', 'Design Review', '#0a84ff'], ['12:30', '1:15 PM', 'Lunch in the park', '#30d158'], ['4:00', '4:30 PM', 'Dentist', '#ff9f0a']];
/// Sunday or Monday, as the visitor is used to.
const FIRST = (() => { try { const place = new Intl.Locale(navigator.language); return (place.getWeekInfo?.() ?? place.weekInfo).firstDay % 7; } catch { return 1; } })();
const midnight = (date = new Date()) => new Date(date.getFullYear(), date.getMonth(), date.getDate());
const dayAfter = (date, days) => new Date(date.getFullYear(), date.getMonth(), date.getDate() + days);
const same = (a, b) => a.toDateString() === b.toDateString();
/// A calendar without any gaps would not look like one of a person, so every now and then a day is empty.
const planned = date => same(date, new Date()) ? TODAY : (date.getDate() * 7 + date.getMonth()) % 5 ? WEEK[date.getDay()] : [];
const spell = (date, options) => date.toLocaleDateString('en-US', options);

// MARK: Minutes

/// The minutes in the overview. Between two of them lie all the others, so a slide begins where the finger is.
const MINUTES = [1, 5, 10, 25, 60];
const place = minutes => { const k = Math.min(3, MINUTES.findLastIndex(m => m <= minutes)); return (k + (minutes - MINUTES[k]) / (MINUTES[k + 1] - MINUTES[k])) / 4; };
function minutesAt(x) {
  const k = Math.min(3, Math.max(0, Math.floor(x * 4))), exact = MINUTES[k] + (Math.min(1, Math.max(0, x)) * 4 - k) * (MINUTES[k + 1] - MINUTES[k]);
  return exact > 25 ? Math.round(exact / 5) * 5 : Math.round(exact);
}

// MARK: Text

const two = n => String(n).padStart(2, '0');
function clock(seconds) {
  const s = Math.max(0, Math.round(seconds)), h = Math.floor(s / 3600);
  return h ? `${h}:${two(Math.floor(s / 60) % 60)}:${two(s % 60)}` : `${Math.floor(s / 60)}:${two(s % 60)}`;
}
const pen = document.createElement('canvas').getContext('2d');
function wide(text, size, weight) {
  pen.font = `${weight} ${size}px -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif`;
  return pen.measureText(text).width;
}
const now = () => performance.now() / 1000;
const plain = text => text.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]);

// MARK: Shape and motion

/// The outline of the app: one line all the way around. With a notch it hangs from the edge of the screen, with small
/// outward curves up there. Without one it is loose and evenly round.
function outline(g, u, dx = 0) {
  const x0 = (g.left + dx) * u, x1 = (g.right + dx) * u, y0 = g.y * u, y1 = (g.y + g.h) * u, w = x1 - x0, h = y1 - y0;
  const t = g.floating ? 0 : Math.max(0, Math.min(g.top * u, h / 2)), side = g.floating ? h / 2 : h - t;
  const c = Math.max(0, Math.min(g.corner * u, side, w / 2)), e = Math.min(c * 1.25, side, w / 2), k = (2.3431 * c - e) / 3, th = t * 0.4;
  const n = (...points) => points.map(p => Math.round(p * 100) / 100).join(' ');
  const start = g.floating
    ? `M${n(x0 + e, y0)}L${n(x1 - e, y0)}C${n(x1 - k, y0, x1, y0 + k, x1, y0 + e)}`
    // One pixel over the edge, so that no line of light is left there.
    : `M${n(x0 - t, y0 - 1)}L${n(x1 + t, y0 - 1)}L${n(x1 + t, y0)}C${n(x1 + th, y0, x1, y0 + th, x1, y0 + t)}`;
  const end = g.floating
    ? `L${n(x0, y0 + e)}C${n(x0, y0 + k, x0 + k, y0, x0 + e, y0)}Z`
    : `L${n(x0, y0 + t)}C${n(x0, y0 + th, x0 - th, y0, x0 - t, y0)}Z`;
  return `${start}L${n(x1, y1 - e)}C${n(x1, y1 - k, x1 - k, y1, x1 - e, y1)}L${n(x0 + e, y1)}C${n(x0 + k, y1, x0, y1 - k, x0, y1 - e)}${end}`;
}

/// The spring of SwiftUI: a mass of one that keeps its speed when it gets another goal.
class Spring {
  constructor(value) { this.value = this.goal = value; this.speed = 0; }
  step(dt, { response, damping }) {
    const stiffness = (2 * Math.PI / response) ** 2, friction = 4 * Math.PI * damping / response;
    for (let left = dt; left > 0; left -= 1 / 480) {
      const d = Math.min(left, 1 / 480);
      this.speed += (stiffness * (this.goal - this.value) - friction * this.speed) * d;
      this.value += this.speed * d;
    }
    if (Math.abs(this.goal - this.value) < 0.02 && Math.abs(this.speed) < 0.4) { this.value = this.goal; this.speed = 0; return false; }
    return true;
  }
  jump() { this.value = this.goal; this.speed = 0; }
}

const moving = new Set();
let last = 0, asked = false;
function frame(time) {
  asked = false;
  const dt = Math.min(0.034, last ? (time - last) / 1000 : 1 / 60);
  last = time;
  for (const island of moving) if (!island.move(dt)) moving.delete(island);
  if (moving.size) ask(); else last = 0;
}
function ask() { if (!asked) { asked = true; requestAnimationFrame(frame); } }

// MARK: Island

export class Island {
  /// - Parameter host: an empty element at the top of a screen, in the middle.
  constructor(host, { metrics = NOTCH, label = 'A working copy of the island' } = {}) {
    this.host = host;
    this.metrics = metrics;
    this.order = [];
    this.song = 0; this.playing = false; this.position = 81; this.since = now();
    this.shuffle = false; this.repeat = 'off';
    this.timer = null;
    this.tasks = {};
    this.level = { volume: 0.5, brightness: 0.7 };
    this.awake = false;
    /// Off until someone turns it on, as in the app.
    this.calendar = false; this.day = midnight();
    /// Keep It Small: closed, it only shows its essence, on the left of the notch.
    this.small = false;
    /// The file that waits for a choice.
    this.file = null;
    this.page = null; this.alert = null;
    this.hovering = false; this.pressed = false;
    this.circles = new Map();
    this.listeners = [];
    host.classList.add('island');
    host.setAttribute('role', 'group');
    host.setAttribute('aria-label', label);
    host.innerHTML = `<div class="circles"></div><svg class="body" aria-hidden="true"><path/></svg><button class="handle" type="button"></button><div class="mask"><div class="camera"></div></div><span class="lens"></span><div class="loose"></div>`;
    this.shape = host.querySelector('.body path');
    this.body = host.querySelector('.body');
    this.mask = host.querySelector('.mask');
    this.handle = host.querySelector('.handle');
    this.ring = host.querySelector('.circles');
    this.loose = host.querySelector('.loose');
    const g = this.geometry();
    this.springs = { left: new Spring(g.left), right: new Spring(g.right), y: new Spring(g.y), h: new Spring(g.h), top: new Spring(g.top), corner: new Spring(g.corner) };
    this.listen();
    this.render();
    new ResizeObserver(([entry]) => this.resize(entry.contentRect.width / 100)).observe(host);
    // The clocks only run while someone can see them.
    new IntersectionObserver(([entry]) => {
      this.seen = entry.isIntersecting;
      host.classList.toggle('unseen', !this.seen);
      clearInterval(this.beat);
      if (this.seen) { this.tick(); this.beat = setInterval(() => this.tick(), 200); }
    }).observe(host);
  }

  resize(u) { if (u && u !== this.u) { this.u = u; this.draw(); this.marquees(); } }

  // What someone or a script can do

  onUse(call) { this.listeners.push(call); }

  play(song = this.song) {
    this.song = (song + SONGS.length) % SONGS.length; this.playing = true; this.since = now();
    this.first('music');
  }
  start(seconds, name = 'Timer') { this.timer = { name, total: seconds, end: now() + seconds, left: null }; this.first('timer'); }
  task(id, task) {
    this.tasks[id] = { color: '#64d2ff', icon: 'terminal', started: now(), ...this.tasks[id], ...task };
    if (!this.order.includes(id)) this.order.unshift(id);
    this.render();
  }
  end(id) {
    this.order = this.order.filter(other => other !== id);
    if (id === 'timer') this.timer = null; else if (id === 'music') this.playing = false; else delete this.tasks[id];
    if (this.page === id) this.page = null;
    this.render();
  }
  first(id) { this.order = [id, ...this.order.filter(other => other !== id)]; this.render(); }
  open(page = this.order[0] ?? 'home') { clearTimeout(this.leaving); this.dismiss(); this.page = page; this.render(); }
  close() { this.page = null; this.file = null; this.render(); }
  /// Someone holds a file above the island, or chose one. Now it asks what to do with it.
  offer(file) { this.dismiss(); this.file = file; this.page = 'drop'; this.render(); }
  /// - Parameter how: `send`, `smaller` or `convert`.
  give(how) {
    const file = this.file, made = file.ways[how];
    this.file = null;
    if (how === 'send') return this.show({ icon: 'send', color: '#0a84ff', title: 'AirDrop', detail: 'macOS asks who it is for' }, 4.5);
    // One at a time. What it was still busy with is done at once.
    this.finish?.();
    let progress = 0.04;
    this.finish = () => { clearInterval(this.working); this.finish = null; this.made?.(file, made); };
    const step = () => this.task('file', { title: file.title, detail: how === 'smaller' ? 'Making it smaller' : `Converting ${made.label.replace('To', 'to')}`, icon: file.icon, color: '#0a84ff', progress });
    this.page = 'file';
    step();
    this.first('file');
    this.working = setInterval(() => {
      if (!this.tasks.file) { this.finish = null; return clearInterval(this.working); }
      progress = Math.min(1, progress + 0.03 + Math.random() * 0.05);
      if (progress < 1) return step();
      this.finish();
      // Whoever is already busy with something else is not disturbed.
      const free = !this.page || this.page === 'file';
      this.end('file');
      if (free) this.show({ icon: file.icon, color: '#0a84ff', title: made.title, detail: `${made.size}, was ${file.size}`, good: true }, 6);
    }, 110);
  }
  show(alert, seconds = 3.5) {
    clearTimeout(this.over);
    this.page = null;
    this.alert = { key: Math.random(), ...alert };
    this.render();
    this.over = setTimeout(() => this.dismiss(), seconds * 1000);
  }
  dismiss() { clearTimeout(this.over); if (this.alert) { this.alert = null; this.render(); } }
  setLevel(kind, value) {
    this.level[kind] = Math.min(1, Math.max(0, value));
    this.page = null;
    this.alert = { key: 'level', level: kind };
    this.render();
    clearTimeout(this.over);
    this.over = setTimeout(() => this.dismiss(), 1400);
  }
  /// Back to rest, at once or with a spring.
  clear() { clearTimeout(this.over); Object.assign(this, { order: [], tasks: {}, timer: null, playing: false, page: null, alert: null, awake: false }); this.render(); }

  setSmall(small) { this.small = small; this.key = null; this.render(); }

  setMetrics(metrics) {
    if (this.metrics === metrics) return;
    this.metrics = metrics;
    this.host.classList.add('gone');
    setTimeout(() => { this.render(); this.jump(); this.host.classList.remove('gone'); }, 160);
  }

  // Sizes, as in the app

  side() { return this.metrics.floating ? (this.order.length > 1 ? 30 : 38) : 40; }
  geometry() {
    const m = this.metrics, half = m.width / 2, low = m.floating || m.below;
    const row = (left, right) => ({ left: -half - left, right: half + right, y: m.top, h: m.height, top: m.floating ? 0 : 6, corner: m.floating ? m.height / 2 : 12, floating: m.floating });
    const panel = (w, h) => ({ left: -w / 2, right: w / 2, y: m.floating ? 6 : 0, h, top: m.floating ? 0 : 10, corner: m.floating ? Math.min(44, h / 2) : Math.min(42, 26 + h * 0.1), floating: m.floating, open: true });
    if (this.alert) return this.alert.level ? panel(268, low ? 46 : 68) : panel(low ? 310 : 330, low ? 68 : 92);
    if (this.page) {
      if (this.page === 'music') return panel(372, low ? 190 : 184);
      if (this.page === 'timer') return panel(344, low ? 76 : 98);
      if (this.page === 'home' || this.page === 'drop') return panel(360, low ? 116 : 136);
      if (this.page === 'calendar') return panel(372, (low ? 64 : 88) + 18 * Math.max(5, this.weeks()));
      return panel(356, (low ? 76 : 98) + (this.tasks[this.page]?.progress == null ? 0 : 20));
    }
    if (m.below) return { ...row(0, 0), top: 0, corner: 9 };
    if (!this.order.length) return { ...row(0, 0), ...(m.floating ? {} : { top: 0, corner: 9 }) };
    const side = this.side(), words = this.words(this.order[0]), slot = words ? Math.max(side, Math.min(100, wide(words.replace(/\d/g, '0'), 13, 600) + 12)) : side;
    if (!m.floating) return this.small ? row(slot, 0) : row(side, slot);
    const circles = Math.min(2, this.order.length - 1) * (m.height + 8) / 2;
    return row(side + circles, side - circles);
  }

  /// What stands on the right side in words, or nothing when there is a picture.
  words(id) {
    if (id === 'music') return null;
    if (id === 'timer') return this.timer && clock(this.left());
    const task = this.tasks[id];
    if (!task) return null;
    if (task.value) return task.value;
    if (task.until) return clock(task.until - now());
    return task.counts ? clock(now() - task.started) : null;
  }
  left() { const t = this.timer; return t ? t.left ?? Math.max(0, Math.ceil(t.end - now())) : 0; }
  heard() { return this.playing ? Math.min(SONGS[this.song].length, this.position + now() - this.since) : this.position; }
  /// The next song, also when nobody asks for it.
  skip(step) {
    const others = SONGS.length - 1;
    this.position = 0; this.since = now(); this.playing = true;
    this.song = (this.song + (this.shuffle && step > 0 ? 1 + Math.floor(Math.random() * others) : step + SONGS.length)) % SONGS.length;
  }

  // Pages

  lost() { const held = document.activeElement; return !this.host.contains(held) || !!held.closest('.out') || held.hidden; }

  render() {
    if (this.page !== 'drop') this.file = null;
    const key = this.alert ? `alert ${this.alert.key}` : this.page ? `page ${this.page} ${this.file?.title ?? ''}` : this.order.length ? `row ${this.order[0]}` : 'idle';
    const g = this.geometry(), quick = !this.springs || still.matches;
    let fresh = false;
    const held = !this.clicked && this.host.contains(document.activeElement);
    this.host.classList.toggle('floating', !!(this.metrics.floating || this.metrics.below));
    this.host.classList.toggle('open', !!g.open);
    if (key !== this.key || this.metrics !== this.drawn) {
      this.key = key; this.drawn = this.metrics;
      const old = this.mask.querySelector('.view:not(.out)');
      if (old) { old.classList.add('out'); old.inert = true; setTimeout(() => old.remove(), 130); }
      const view = document.createElement('div');
      view.className = `view ${key.split(' ')[0]}`;
      view.innerHTML = this.alert ? (this.alert.level ? this.levelView() : this.alertView()) : this.page ? this.pageView() : this.order.length ? this.rowView() : '';
      this.mask.prepend(view);
      this.view = view;
      fresh = true;
      const more = this.page && this.tools();
      this.loose.innerHTML = more && (this.metrics.floating || this.metrics.below) ? more : '';
    }
    this.view.style.setProperty('--w', g.right - g.left);
    this.view.style.setProperty('--h', g.h);
    this.view.style.setProperty('--y', g.y);
    if (fresh) this.marquees();
    // Whoever has no pointer opens it with the keyboard, and hears what it shows.
    this.handle.hidden = !!this.page;
    this.handle.setAttribute('aria-label', this.alert?.title ? `${this.alert.title}. Close` : `Open the island${this.order.length ? `: ${this.name(this.order[0])}` : ''}`);
    this.aim(g);
    this.placeCircles(g);
    this.tick();
    // Something that changes by itself may not take the keyboard with it.
    if (held && this.lost()) (this.page ? this.view.querySelector('button') ?? this.handle : this.handle).focus({ preventScroll: true });
    if (this.springs) quick ? this.jump() : (moving.add(this), ask());
  }

  name(id) { return id === 'music' ? SONGS[this.song].title : id === 'timer' ? this.timer?.name ?? 'Timer' : id === 'home' ? 'Overview' : id === 'calendar' ? 'Calendar' : this.tasks[id]?.title ?? id; }
  icon(id) { return id === 'music' ? 'note' : id === 'timer' ? (this.timer?.name === 'Focus' ? 'target' : 'timer') : id === 'home' ? 'house' : id === 'calendar' ? 'calendar' : this.tasks[id]?.icon ?? 'terminal'; }

  pages() { return [...this.order, ...(this.calendar ? ['calendar'] : []), 'home']; }
  tools() {
    if (this.page === 'drop') return '';
    const others = this.pages().filter(id => id !== this.page).slice(0, 2);
    return `<div class="tools">${others.map(id => `<button type="button" data-do="page" data-id="${id}" aria-label="${plain(this.name(id))}">${picture(this.icon(id))}</button>`).join('')}</div>`;
  }

  rowView() {
    const id = this.order[0], task = this.tasks[id];
    if (this.small && !this.metrics.floating) {
      if (id === 'music') return `<span class="start">${cover(this.song)}</span>`;
      const color = id === 'timer' ? 'var(--orange)' : task.color;
      return `<span class="start small only" style="color:${color}">${this.words(id) != null ? '<b data-live="words"></b>' : picture(task.icon)}</span>`;
    }
    if (id === 'music') return `<span class="start">${cover(this.song)}</span><span class="stop">${this.bars()}</span>`;
    const color = id === 'timer' ? 'var(--orange)' : task.color;
    const end = this.words(id) != null ? '<b data-live="words"></b>' : '<i class="turn"><svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="9.5"/><circle class="part" data-live="ring" cx="12" cy="12" r="9.5" pathLength="100"/></svg></i>';
    return `<span class="start small" style="color:${color}">${picture(this.icon(id))}</span><span class="stop" style="color:${color}">${end}</span>`;
  }

  pageView() {
    const strip = this.metrics.floating || this.metrics.below ? '' : this.tools();
    if (this.page === 'music') {
      const song = SONGS[this.song];
      return `${strip}<div class="music"><div class="head">${cover(this.song)}<div class="titles"><strong class="roll"><span>${plain(song.title)}</span></strong><span class="soft">${plain(song.artist)}</span></div>${this.bars(true)}</div>
        <div class="line"><span class="soft" data-live="heard"></span><span class="seek" role="slider" tabindex="0" aria-label="Song position" aria-valuemin="0" aria-valuemax="${song.length}"><span class="track"><i data-live="track"></i></span></span><span class="soft" data-live="rest"></span></div>
        <div class="keys"><button type="button" class="way" data-do="shuffle" aria-label="Shuffle" aria-pressed="${this.shuffle}">${picture('shuffle')}</button><button type="button" data-do="previous" aria-label="Previous">${picture('previous')}</button><button type="button" class="big" data-do="toggle" aria-label="${this.playing ? 'Pause' : 'Play'}">${picture(this.playing ? 'pause' : 'play')}</button><button type="button" data-do="next" aria-label="Next">${picture('next')}</button><button type="button" class="way" data-do="repeat" aria-label="${{ off: 'Repeat', all: 'Repeat, all songs', one: 'Repeat, this song' }[this.repeat]}" aria-pressed="${this.repeat !== 'off'}">${picture(this.repeat === 'one' ? 'once' : 'repeat')}</button></div></div>`;
    }
    if (this.page === 'timer') {
      return `${strip}<div class="count"><button type="button" class="round amber" data-do="hold" aria-label="${this.timer.left == null ? 'Pause' : 'Resume'}">${picture(this.timer.left == null ? 'pause' : 'play')}</button><button type="button" class="round" data-do="cancel" aria-label="Cancel timer">${picture('close')}</button><span class="digits"><small>${plain(this.timer.name)}</small><span data-live="words"></span></span></div>`;
    }
    if (this.page === 'home') {
      const more = this.timer ? '+' : '';
      return `${strip}<div class="home"><div class="minutes"><span class="slide" role="slider" tabindex="0" aria-label="Slide to a time" aria-valuemin="1" aria-valuemax="60"><i></i><span class="knob"><b></b><small>min</small></span></span>${MINUTES.map(m => `<button type="button" data-do="minutes" data-minutes="${m}" aria-label="${this.timer ? `${m} more minutes` : `${m} minute timer`}"><b>${more}${m}</b><small>min</small></button>`).join('')}</div>
        <div class="foot"><span>${this.awake ? `<span class="on">${picture('cup')}Awake for an hour</span>` : 'Battery 62%'}</span><span>${picture('buds')}84% AirPods Pro</span></div></div>`;
    }
    if (this.page === 'calendar') return `${strip}<div class="agenda">${this.monthView()}<div class="day">${this.dayView()}</div></div>`;
    if (this.page === 'drop') {
      const { ways, title } = this.file;
      return `<div class="targets">${[['send', 'send', 'AirDrop'], ['smaller', 'shrink', 'Make Smaller'], ['convert', 'convert', ways.convert?.label]].filter(([how]) => ways[how]).map(([how, icon, label]) => `<button type="button" data-do="handle" data-how="${how}" aria-label="${plain(title)}: ${label}">${picture(icon)}<span>${label}</span></button>`).join('')}</div>`;
    }
    const task = this.tasks[this.page], bar = task.progress == null ? '' : '<div class="meter"><i data-live="bar"></i></div>';
    const button = task.attached
      ? `<button type="button" class="round" style="background:${task.color};color:${task.dark ? '#000' : '#fff'}" data-do="source" aria-label="Open ${plain(task.title)}">${picture('arrow')}</button>`
      : `<button type="button" class="round" data-do="end" aria-label="End ${plain(task.title)}">${picture('close')}</button>`;
    return `${strip}<div class="task" style="--tint:${task.color}"><span class="badge" style="color:${task.dark ? '#000' : '#fff'}">${picture(task.icon)}</span><div class="titles">${task.detail ? `<span class="soft">${plain(task.detail)}</span>` : ''}<strong class="roll"><span>${plain(task.title)}</span></strong></div><b data-live="words"></b>${button}</div>${bar}`;
  }

  // The calendar

  weeks() { const { first, days } = this.month(); return Math.ceil((first + days) / 7); }
  month() {
    const { day } = this, start = new Date(day.getFullYear(), day.getMonth(), 1);
    return { start, first: (start.getDay() + 7 - FIRST) % 7, days: new Date(day.getFullYear(), day.getMonth() + 1, 0).getDate() };
  }
  monthView() {
    const { start, first, days } = this.month(), cells = [];
    for (let k = 0; k < days; k++) {
      const date = dayAfter(start, k), kind = [same(date, new Date()) && 'today', same(date, this.day) && 'chosen', planned(date).length && 'busy'].filter(Boolean).join(' ');
      cells.push(`<i class="${kind}"${k ? '' : ` style="grid-column:${first + 1}"`}>${k + 1}</i>`);
    }
    const letters = [...'SMTWTFS'].map((_, k, all) => `<em>${all[(k + FIRST) % 7]}</em>`).join('');
    return `<span class="month" role="slider" tabindex="0" aria-label="Day" aria-valuemin="1" aria-valuemax="${days}" aria-valuenow="${this.day.getDate()}" aria-valuetext="${plain(this.dayWords())}"><strong>${spell(start, { month: 'long' })}</strong><span class="days">${letters}${cells.join('')}</span></span>`;
  }
  dayView() {
    const today = same(this.day, new Date()), list = planned(this.day);
    return `<strong>${today ? 'Today' : spell(this.day, { weekday: 'long', day: 'numeric' }).replace(/^(\d+) (\w+)$/, '$2 $1')}</strong>` + (list.length ? list.map(([from, to, title, color], k) =>
      `<span class="event" style="--tint:${color}"><span><b>${plain(title)}</b><small>${from} – ${to}</small></span>${today && !k ? `<button type="button" class="round green" data-do="join" data-title="${plain(title)}" aria-label="Join ${plain(title)}">${picture('camera')}</button>` : ''}</span>`).join('') : '<span class="soft">Nothing planned</span>');
  }
  dayWords() {
    const list = planned(this.day);
    return `${spell(this.day, { weekday: 'long', month: 'long', day: 'numeric' })}. ${list.length ? list.map(([from, to, title]) => `${title}, ${from} to ${to}`).join('. ') : 'Nothing planned'}`;
  }
  /// Another day in the same month. The month stays where it is, only the day beside it changes.
  pick(number) {
    const { start, days } = this.month(), day = dayAfter(start, Math.min(days, Math.max(1, number)) - 1);
    if (same(day, this.day)) return;
    this.day = day;
    const month = this.view.querySelector('.month'), side = this.view.querySelector('.day');
    month.querySelectorAll('i').forEach((cell, k) => cell.classList.toggle('chosen', k + 1 === day.getDate()));
    month.setAttribute('aria-valuenow', day.getDate()); month.setAttribute('aria-valuetext', this.dayWords());
    side.innerHTML = this.dayView();
  }
  /// The day nearest to the pointer, so that a finger does not have to be as small as a date.
  pickAt(event) {
    const cells = [...this.view.querySelectorAll('.month i')], far = cells.map(cell => { const box = cell.getBoundingClientRect(); return Math.hypot(event.clientX - box.x - box.width / 2, event.clientY - box.y - box.height / 2); });
    this.pick(far.indexOf(Math.min(...far)) + 1);
  }

  // The minutes

  /// - Parameter x: from 0 at the first number to 1 at the last.
  slideTo(x, minutes = minutesAt(x)) {
    const row = this.view.querySelector('.minutes'), slide = row?.querySelector('.slide');
    if (!slide) return;
    this.aimed = minutes;
    row.classList.add('sliding');
    slide.style.setProperty('--x', Math.min(1, Math.max(0, x)));
    slide.querySelector('b').textContent = `${this.timer ? '+' : ''}${minutes}`;
    slide.setAttribute('aria-valuenow', minutes); slide.setAttribute('aria-valuetext', minutes === 1 ? '1 minute' : `${minutes} minutes`);
  }
  rest() { this.view.querySelector('.minutes')?.classList.remove('sliding'); }
  /// Shows once by itself that there is more between the numbers.
  glide(from, to) {
    const begin = performance.now(), a = place(from), b = place(to);
    const step = time => {
      if (this.touched || this.page !== 'home') return this.touched || this.rest();
      const t = Math.min(1, Math.max(0, (time - begin) / 1500)), x = a + (b - a) * t * t * (3 - 2 * t);
      this.slideTo(x);
      if (t < 1) requestAnimationFrame(step); else setTimeout(() => { if (!this.touched) this.rest(); }, 1100);
    };
    if (!still.matches) requestAnimationFrame(step);
  }

  alertView() {
    const { icon, color = '#fff', title, detail = '', battery, plug, value, good, buttons, join } = this.alert;
    const right = battery != null ? `<i class="turn green"><svg viewBox="0 0 36 36"><circle cx="18" cy="18" r="16.5"/><circle class="part" style="stroke-dasharray:${battery} 100" cx="18" cy="18" r="16.5" pathLength="100"/></svg><b>${battery}</b></i>`
      : plug != null ? `<i class="cell"><i style="width:${plug}%"></i></i>`
      : value ? `<b class="value" style="color:${color}">${plain(value)}</b>`
      : buttons ? `<button type="button" class="round amber small" data-do="go" aria-label="${plain(buttons)}">${picture('play')}</button><button type="button" class="round small" data-do="dismiss" aria-label="Stop">${picture('close')}</button>`
      : join ? `<button type="button" class="round green" data-do="join" data-title="${plain(title)}" data-app="${plain(join)}" aria-label="Join ${plain(title)}">${picture('camera')}</button>`
      : good ? `<span class="good">${picture('check')}</span>` : '';
    return `<div class="news"><span class="sign" style="color:${color}">${picture(icon)}</span><div class="titles">${detail ? `<span class="soft">${plain(detail)}</span>` : ''}<strong class="roll"><span>${plain(title)}</span></strong></div>${right}</div>`;
  }

  levelView() {
    return `<div class="level">${picture(this.alert.level === 'volume' ? 'speaker' : 'sun')}<span class="track"><i data-live="level"></i></span></div>`;
  }

  bars(large = false) { return `<span class="bars${large ? ' large' : ''}" data-live="bars" style="color:${SONGS[this.song].tint}"><i></i><i></i><i></i><i></i><i></i><i></i></span>`; }

  /// A title that does not fit moves by, and rests at both ends.
  marquees() {
    if (!this.u) return;
    for (const roll of this.view.querySelectorAll('.roll')) {
      roll.classList.remove('long');
      const text = roll.firstElementChild, over = text.offsetWidth - roll.clientWidth;
      roll.classList.toggle('long', over > 1);
      if (over > 1) { text.style.setProperty('--over', `${-over - 12 * this.u}px`); text.style.animationDuration = `${4 + over / 22}s`; }
    }
  }

  /// Only what changes with the time.
  tick() {
    if (this.timer && this.timer.left == null && this.timer.end <= now()) return this.rang();
    if (this.playing && this.heard() >= SONGS[this.song].length) {
      // At the end of the list the music only goes on when it was asked to.
      if (this.repeat === 'one') { this.position = 0; this.since = now(); }
      else { const ends = this.repeat === 'off' && !this.shuffle && this.song === SONGS.length - 1; this.skip(1); if (ends) { this.playing = false; this.position = 0; } }
      if (/music/.test(this.key)) { this.key = null; return this.render(); }
    }
    const id = this.page && this.page in { ...this.tasks, music: 1, timer: 1 } ? this.page : this.order[0];
    for (const part of this.mask.querySelectorAll('.view:not(.out) [data-live]')) {
      const task = this.tasks[id], song = SONGS[this.song], heard = this.heard();
      const text = value => { if (part.textContent !== value) part.textContent = value; };
      switch (part.dataset.live) {
        case 'words': text(this.words(id) ?? (task?.progress != null ? `${Math.round(task.progress * 100)}%` : task?.attached ? clock(now() - task.started) : '')); part.classList.toggle('hour', id === 'timer' && this.left() >= 3600); break;
        case 'heard': text(clock(heard)); break;
        case 'rest': text(`-${clock(song.length - Math.round(heard))}`); break;
        case 'track': {
          part.style.width = `${heard / song.length * 100}%`;
          const seek = part.closest('.seek');
          seek.setAttribute('aria-valuenow', Math.round(heard)); seek.setAttribute('aria-valuetext', `${clock(heard)} of ${clock(song.length)}`);
          break;
        }
        case 'level': part.style.width = `${this.level[this.alert?.level] * 100}%`; break;
        case 'bar': part.style.width = `${Math.max(2, (task?.progress ?? 0) * 100)}%`; break;
        case 'ring': part.style.strokeDasharray = `${task?.progress == null ? 28 : task.progress * 100} 100`; part.closest('.turn').classList.toggle('spin', task?.progress == null); break;
        case 'bars': part.classList.toggle('play', this.playing); break;
      }
    }
    for (const [other, circle] of this.circles) {
      const small = circle.element.querySelector('b');
      if (small && other === 'timer') { const left = this.left(); small.textContent = left >= 60 ? Math.ceil(left / 60) : left; circle.element.querySelector('.part').style.strokeDasharray = `${left / this.timer.total * 100} 100`; }
      const part = circle.element.querySelector('.part');
      if (part && this.tasks[other]) part.style.strokeDasharray = `${(this.tasks[other].progress ?? 0.28) * 100} 100`;
    }
    // A clock that gets longer needs more room.
    const wants = this.words(this.order[0])?.length;
    if (wants !== this.wanted) { this.wanted = wants; if (this.key?.startsWith('row')) { this.aim(this.geometry()); still.matches ? this.jump() : (moving.add(this), ask()); } }
  }

  rang() {
    const { name, total } = this.timer;
    this.timer = null; this.order = this.order.filter(id => id !== 'timer');
    if (this.page === 'timer') this.page = null;
    if (name === 'Focus') this.show({ icon: 'cup', color: 'var(--orange)', title: 'Time for a Break', detail: 'Your focus round is over', buttons: 'Start Break', next: ['Break', 300] }, 12);
    else if (name === 'Break') this.show({ icon: 'target', color: 'var(--orange)', title: 'Back to Work', detail: 'Your break is over', buttons: 'Start Focus', next: ['Focus', 1500] }, 12);
    else this.show({ icon: 'timer', color: 'var(--orange)', title: 'Timer Done', detail: clock(total), good: true }, 6);
  }

  // Circles beside the island

  placeCircles(g) {
    const m = this.metrics, size = m.floating ? m.height : m.height - 4, shown = g.open || m.below ? [] : this.order.slice(1, 3);
    shown.forEach((id, index) => {
      const x = g.right + 8 + index * (size + 8) + size / 2, y = m.top + m.height / 2;
      let circle = this.circles.get(id);
      if (!circle || circle.leaving) {
        circle?.element.remove();
        const element = document.createElement('button'), task = this.tasks[id];
        element.type = 'button'; element.className = 'circle'; element.dataset.do = 'page'; element.dataset.id = id;
        element.setAttribute('aria-label', this.name(id));
        element.innerHTML = id === 'music' ? cover(this.song) : `<i class="turn" style="color:${id === 'timer' ? 'var(--orange)' : task.color}"><svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10.5"/><circle class="part" cx="12" cy="12" r="10.5" pathLength="100"/></svg>${id === 'timer' ? '<b></b>' : picture(task.icon)}</i>`;
        circle = { element, x: new Spring(x - size - 14), scale: new Spring(0.7) };
        this.ring.append(element);
        this.circles.set(id, circle);
      }
      circle.element.style.setProperty('--d', size);
      circle.y = y; circle.x.goal = x; circle.scale.goal = 1;
    });
    for (const [id, circle] of this.circles) {
      if (shown.includes(id) || circle.leaving) continue;
      circle.leaving = true; circle.element.classList.add('leaving'); circle.element.inert = true;
      circle.x.goal = Math.min(circle.x.value, g.right) - size - 14; circle.scale.goal = 0.7;
      setTimeout(() => { circle.element.remove(); if (this.circles.get(id) === circle) this.circles.delete(id); }, 260);
    }
  }

  // Motion

  aim(g) {
    if (!this.springs) return;
    let { left, right, h, y, top, corner } = g;
    if (this.hovering && !this.page) {
      const [side, down] = this.pressed ? [2, 1] : [5, 4];
      left -= side; right += side; h += down; corner += down / 2;
      if (g.floating) y -= down / 2; else top = Math.max(6, top);
    }
    Object.entries({ left, right, h, y, top, corner }).forEach(([name, goal]) => { this.springs[name].goal = goal; });
    this.pace = g.open ? OPEN : this.pace === HOVER || this.hoverMoved ? HOVER : CLOSE;
  }
  move(dt) {
    let busy = false;
    for (const spring of Object.values(this.springs)) busy = spring.step(dt, this.pace) || busy;
    for (const circle of this.circles.values()) { busy = circle.x.step(dt, CLOSE) || busy; busy = circle.scale.step(dt, CLOSE) || busy; }
    this.draw();
    return busy;
  }
  jump() {
    if (!this.springs) return;
    for (const spring of Object.values(this.springs)) spring.jump();
    for (const circle of this.circles.values()) { circle.x.jump(); circle.scale.jump(); }
    this.draw();
  }
  draw() {
    if (!this.u || !this.springs) return;
    const s = this.springs, g = { left: s.left.value, right: s.right.value, y: s.y.value, h: Math.max(1, s.h.value), top: s.top.value, corner: s.corner.value, floating: this.metrics.floating };
    this.shape.setAttribute('d', outline(g, this.u, HALF));
    this.body.style.display = g.h < 1.5 ? 'none' : '';
    this.mask.style.clipPath = `path("${outline(g, this.u, HALF)}")`;
    this.host.style.setProperty('--middle', (g.left + g.right) / 2);
    this.host.style.setProperty('--low', g.y + g.h);
    Object.assign(this.handle.style, { left: `${g.left * this.u}px`, width: `${(g.right - g.left) * this.u}px`, height: `${(g.y + g.h) * this.u}px` });
    for (const circle of this.circles.values()) circle.element.style.transform = `translate(${circle.x.value * this.u}px, ${circle.y * this.u}px) translate(-50%, -50%) scale(${circle.scale.value})`;
  }

  // Pointer and keyboard

  listen() {
    const { host } = this;
    host.addEventListener('pointerenter', event => { if (event.pointerType === 'mouse') this.hover(true); });
    host.addEventListener('pointerleave', event => { if (event.pointerType === 'mouse') this.hover(false); });
    this.handle.addEventListener('pointerdown', () => { this.pressed = true; this.nudge(); });
    addEventListener('pointerup', () => { if (this.pressed) { this.pressed = false; this.nudge(); } });
    host.addEventListener('click', event => {
      const button = event.target.closest('button');
      if (!button || this.slid) return;
      const byKey = event.detail === 0, file = this.file;
      this.clicked = true;
      this.listeners.forEach(call => call());
      if (button === this.handle) this.alert ? this.dismiss() : this.open();
      else this.do(button.dataset.do, button.dataset);
      this.clicked = false;
      // A page that changed took the button with it. The keyboard goes on where it was.
      if (byKey && this.lost()) (file?.element ?? this.view.querySelector(`[data-do="${button.dataset.do}"]`) ?? this.view.querySelector('button') ?? this.handle).focus();
    });
    // The bar of the song: click or drag to jump, or use the arrows.
    const jump = event => {
      const box = this.dragging.getBoundingClientRect();
      this.seek((event.clientX - box.left) / box.width * SONGS[this.song].length);
    };
    // The row of minutes: press and slide, or hold a number for a moment.
    let from = null, hold;
    const row = () => this.view.querySelector('.minutes');
    const aim = x => {
      const buttons = row()?.querySelectorAll('button');
      if (!buttons) return;
      const middle = one => { const box = one.getBoundingClientRect(); return box.x + box.width / 2; }, a = middle(buttons[0]), b = middle(buttons[4]);
      this.slideTo((x - a) / (b - a));
    };
    const leave = () => { clearTimeout(hold); from = null; };
    host.addEventListener('pointerdown', event => {
      if (!event.target.closest('.minutes') || event.button) return;
      from = event.clientX;
      this.listeners.forEach(call => call());
      this.touched = true;
      row().classList.remove('sliding');
      hold = setTimeout(() => { if (from != null) { aim(from); this.sliding = true; } }, 320);
    });
    host.addEventListener('pointermove', event => {
      if (from == null || (!this.sliding && Math.abs(event.clientX - from) < 5)) return;
      if (!host.hasPointerCapture(event.pointerId)) host.setPointerCapture(event.pointerId);
      clearTimeout(hold);
      this.sliding = true;
      aim(event.clientX);
    });
    host.addEventListener('pointerup', () => {
      leave();
      if (!this.sliding) return;
      this.sliding = false;
      // The click that follows is not one on a number.
      this.slid = true;
      setTimeout(() => { this.slid = false; }, 0);
      this.do('minutes', { minutes: this.aimed });
    });
    host.addEventListener('pointercancel', () => { leave(); if (this.sliding) { this.sliding = false; this.rest(); } });
    host.addEventListener('focusin', event => { if (event.target.matches('.slide:focus-visible')) { this.touched = true; this.slideTo(place(5), 5); } });
    host.addEventListener('focusout', event => { if (event.target.matches('.slide') && !this.sliding) event.target.closest('.minutes').classList.remove('sliding'); });
    // The month: the nearest day counts.
    let turning = false;
    host.addEventListener('pointerdown', event => {
      if (!event.target.closest('.month')) return;
      turning = true;
      this.listeners.forEach(call => call());
      this.touched = true;
      this.pickAt(event);
    });
    host.addEventListener('pointermove', event => { if (turning && event.target.closest('.month')) this.pickAt(event); });
    addEventListener('pointerup', () => { turning = false; });
    host.addEventListener('pointercancel', () => { turning = false; });
    host.addEventListener('pointerdown', event => {
      this.dragging = event.target.closest('.seek');
      if (!this.dragging) return;
      this.dragging.setPointerCapture(event.pointerId);
      this.listeners.forEach(call => call());
      this.touched = true;
      jump(event);
    });
    host.addEventListener('pointermove', event => { if (this.dragging) jump(event); });
    for (const name of ['pointerup', 'pointercancel']) host.addEventListener(name, () => { this.dragging = null; });
    host.addEventListener('keydown', event => {
      const step = event.target.closest('.seek') && { ArrowRight: 5, ArrowUp: 5, ArrowLeft: -5, ArrowDown: -5 }[event.key];
      if (step) { event.preventDefault(); event.stopPropagation(); this.touched = true; return this.seek(this.heard() + step); }
      const other = this.arrows(event);
      if (other) { event.preventDefault(); event.stopPropagation(); this.listeners.forEach(call => call()); this.touched = true; return other(); }
      if (event.key !== 'Escape' || (!this.page && !this.alert)) return;
      event.stopPropagation();
      const back = this.file?.element;
      this.dismiss(); this.close(); (back ?? this.handle).focus();
    });
    document.addEventListener('pointerdown', event => { if (this.page && this.touched && !host.contains(event.target)) this.close(); });
  }
  /// What a key does on the minutes and in the month.
  arrows({ key, target }) {
    if (target.closest('.slide')) {
      const more = this.aimed >= 25 ? 5 : 1, less = this.aimed > 25 ? 5 : 1;
      const to = { ArrowRight: this.aimed + more, ArrowUp: this.aimed + more, ArrowLeft: this.aimed - less, ArrowDown: this.aimed - less, Home: 1, End: 60 }[key];
      if (to != null) return () => { const minutes = Math.min(60, Math.max(1, to)); this.slideTo(place(minutes), minutes); };
      if (key === 'Enter' || key === ' ') return () => { this.do('minutes', { minutes: this.aimed }); this.view.querySelector('button')?.focus(); };
    }
    if (target.closest('.month')) {
      const step = { ArrowRight: 1, ArrowLeft: -1, ArrowDown: 7, ArrowUp: -7 }[key], number = this.day.getDate() + step;
      if (step) return () => { if (number >= 1 && number <= this.month().days) this.pick(number); };
      if (key === 'Home' || key === 'End') return () => this.pick(key === 'Home' ? 1 : 31);
    }
  }
  hover(inside) {
    this.hovering = inside;
    clearTimeout(this.leaving);
    if (!inside && this.page && this.touched) this.leaving = setTimeout(() => this.close(), 900);
    this.nudge();
  }
  seek(position) { this.position = Math.min(SONGS[this.song].length - 1, Math.max(0, position)); this.since = now(); this.tick(); }
  nudge() { this.hoverMoved = true; this.aim(this.geometry()); this.hoverMoved = false; still.matches ? this.jump() : (moving.add(this), ask()); }

  do(what, data) {
    this.touched = true;
    const again = () => { this.key = null; this.render(); };
    switch (what) {
      case 'page': return this.open(data.id);
      case 'toggle': this.position = this.heard(); this.since = now(); this.playing = !this.playing; return again();
      case 'next': case 'previous': this.skip(what === 'next' ? 1 : -1); return again();
      // Only the button itself changes, so the rest of the page keeps still.
      case 'shuffle': case 'repeat': {
        if (what === 'shuffle') this.shuffle = !this.shuffle; else this.repeat = { off: 'all', all: 'one', one: 'off' }[this.repeat];
        const button = this.view.querySelector(`[data-do=${what}]`), fresh = document.createElement('div');
        fresh.innerHTML = this.pageView();
        const next = fresh.querySelector(`[data-do=${what}]`);
        button.innerHTML = next.innerHTML;
        for (const name of ['aria-label', 'aria-pressed']) button.setAttribute(name, next.getAttribute(name));
        return;
      }
      case 'handle': return this.give(data.how);
      // In the app this opens the call in its own app. The call then shows by itself.
      case 'join': {
        this.dismiss();
        this.close();
        this.task('call', { title: data.title, detail: data.app ?? 'Zoom', icon: 'camera', color: '#30d158', counts: true, attached: true, started: now() });
        this.first('call');
        return this.open('call');
      }
      case 'hold': { const t = this.timer; if (t.left == null) t.left = this.left(); else { t.end = now() + t.left; t.left = null; } return again(); }
      case 'cancel': return this.end('timer');
      case 'end': return this.end(this.page);
      // In the app this brings the other app forward. What it shows goes on.
      case 'source': return this.close();
      case 'dismiss': return this.dismiss();
      case 'go': { const [name, seconds] = this.alert.next; this.dismiss(); return this.start(seconds, name); }
      case 'minutes': {
        const more = Number(data.minutes) * 60;
        if (this.timer) { if (this.timer.left == null) this.timer.end += more; else this.timer.left += more; this.timer.total += more; this.open('timer'); } else { this.start(more); this.open('timer'); }
      }
    }
  }
}

/// Plays a small script once, and stops for good as soon as someone takes over.
export function perform(island, steps) {
  let stopped = false, wake = () => {};
  const stop = () => { stopped = true; wake(); };
  island.onUse(() => { island.touched = true; stop(); });
  const done = (async () => {
    for (const [wait, step] of steps) {
      await new Promise(go => { wake = go; setTimeout(go, still.matches ? Math.min(wait, 200) : wait); });
      if (stopped) return;
      step(island);
    }
  })();
  return { stop, done };
}

export { picture, NOTCH, PILL, BELOW };
