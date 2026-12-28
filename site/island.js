// The island of Eiland, built again for the web. Its outline, its sizes in points and its springs are those of the app:
// see Sources/EilandCore/Geometry.swift, Views/IslandShape.swift and Views/PanelLayout.swift. So are its words.
// One point of the app is `--u` in CSS. Songs, events, files and scores are made up.

const NOTCH = { width: 185, height: 32, floating: false, top: 0 };
const PILL = { width: 100, height: 24, floating: true, top: 3 };
/// In full screen macOS keeps the strip beside the real notch black. The page begins below it, and so does this island.
const BELOW = { width: 185, height: 0, floating: false, top: 0, below: true };
const OPEN = { response: 0.42, damping: 0.76 }, CLOSE = { response: 0.34, damping: 0.88 }, HOVER = { response: 0.28, damping: 0.7 };
/// Half of the area in which the island can move, and its height. In points.
const HALF = 280, DEEP = 320;

/// Where the keyboard lands on a new page: on what the page is for, not on the small buttons in its corner.
const MAIN = 'button:not(.tools button, .handle)';
const still = matchMedia('(prefers-reduced-motion: reduce)'), touch = matchMedia('(pointer: coarse)');

// MARK: Pictures

const stroke = (d, width = 2) => `<path d="${d}" fill="none" stroke="currentColor" stroke-width="${width}" stroke-linecap="round" stroke-linejoin="round"/>`;
const solid = d => `<path d="${d}" fill="currentColor" stroke="currentColor" stroke-width="1.6" stroke-linejoin="round"/>`;
/// The head of an arrow, with soft corners.
const head = d => `<path d="${d}" fill="currentColor" stroke="currentColor" stroke-width="1" stroke-linejoin="round"/>`;
/// Ten seconds back or forward: nearly a circle, the head of an arrow on top, and the number in it.
const ten = (from, way, to, top) => stroke(`M${from} 4.28A9 9 0 1 ${way} ${to} 5.35`, 1.75) + head(top) + stroke('M7.2 11.35l2.15-1.05v6.4', 1.35) + '<ellipse cx="14.2" cy="13.5" rx="2.05" ry="3.2" fill="none" stroke="currentColor" stroke-width="1.35"/>';
/// Four points, with sides that go in.
const star = (x, y, r) => `M${x} ${y - r}q${[0.14, 0.86, 1, 1, -0.86, 0.14, -1, 1, -0.14, -0.86, -1, -1, 0.86, -0.14, 1, -1].map(k => +(k * r).toFixed(2)).join(' ')}z`;
const PICTURES = {
  play: solid('M7 4.5v15l12.5-7.5z'),
  pause: '<rect x="4.9" y="2.3" width="5.7" height="19.4" rx="1.4"/><rect x="13.4" y="2.3" width="5.7" height="19.4" rx="1.4"/>',
  next: solid('M1.9 6.5v11l10-5.5zM12.1 6.5v11l10-5.5z'),
  previous: solid('M22.1 6.5v11l-10-5.5zM11.9 6.5v11l-10-5.5z'),
  close: stroke('M5.5 5.5l13 13M18.5 5.5l-13 13', 2.3),
  shuffle: stroke('M2.3 7.6h1.9c1.7 0 2.6.7 3.5 1.9l4.6 5.9c.9 1.2 1.9 1.9 3.5 1.9h2M2.3 17.3h1.9c1.7 0 2.6-.7 3.5-1.9l4.6-5.9c.9-1.2 1.9-1.9 3.5-1.9h2', 2.2) + head('M18 4.7v5.8l4-2.9zM18 14.4v5.8l4-2.9z'),
  repeat: stroke('M3.5 12.4v-1.2c0-2.1 1.2-3.4 3.4-3.4H14M21.3 12.6v1.3c0 2.1-1.2 3.4-3.4 3.4h-7', 2.2) + head('M14.5 4.9v5.8l4-2.9zM10.3 14.4v5.8l-4-2.9z'),
  once: stroke('M3.5 12.4v-1.2c0-2.1 1.2-3.4 3.4-3.4h5M21.4 13.2v.7c0 2.1-1.2 3.4-3.4 3.4h-7', 2.2) + head('M12.4 4.9v5.8l4-2.9zM10.3 14.4v5.8l-4-2.9z') + stroke('M18.9 5.7l2.4-1.4v5.6', 1.9),
  calendar: '<path fill-rule="evenodd" d="M4.5 2.4h15a3 3 0 0 1 3 3v13.2a3 3 0 0 1-3 3h-15a3 3 0 0 1-3-3V5.4a3 3 0 0 1 3-3zm0 5a1 1 0 0 0-1 1v10.3a1 1 0 0 0 1 1h15a1 1 0 0 0 1-1V8.4a1 1 0 0 0-1-1z"/><path d="M9.45 9.35h1.7v1.7h-1.7zM12.75 9.35h1.7v1.7h-1.7zM16.15 9.35h1.7v1.7h-1.7zM6.05 12.65h1.7v1.7h-1.7zM9.45 12.65h1.7v1.7h-1.7zM12.75 12.65h1.7v1.7h-1.7zM16.15 12.65h1.7v1.7h-1.7zM6.05 16h1.7v1.7h-1.7zM9.45 16h1.7v1.7h-1.7zM12.75 16h1.7v1.7h-1.7z"/>',
  rewind: ten(13.2, 1, 7.6, 'M9.9 4.2l3.6-2.5v5z'), ahead: ten(10.8, 0, 16.4, 'M14.1 4.2l-3.6-2.5v5z'),
  film: '<path fill-rule="evenodd" d="M4.6 4h14.8a3 3 0 0 1 3 3v10a3 3 0 0 1-3 3H4.6a3 3 0 0 1-3-3V7a3 3 0 0 1 3-3zm5.1 4.7v6.6c0 .5.5.8.9.5l5.2-3.3c.4-.2.4-.8 0-1l-5.2-3.3c-.4-.3-.9 0-.9.5z"/>',
  waveform: stroke('M2.4 10.4v3.2M6.2 7.4v9.2M10 2.6v18.8M13.8 6v12M17.6 3.8v16.4M21.4 10v4', 1.9),
  compass: stroke('M12 21.6a9.6 9.6 0 1 0 0-19.2 9.6 9.6 0 0 0 0 19.2z', 1.9) + '<path fill-rule="evenodd" d="M17.4 6.6l-3.2 7.6-7.6 3.2 3.2-7.6zM12 10.7a1.3 1.3 0 1 0 0 2.6 1.3 1.3 0 0 0 0-2.6z"/>',
  sparkles: `<path d="${star(13.4, 15.5, 8.1)}${star(6, 8.9, 3.7)}${star(11.2, 2.8, 2.7)}"/>`,
  loud: '<path d="M1 9.7v4.6c0 .5.4.9.9.9h2.5l3.8 3.3c.5.4 1.3.1 1.3-.6V6.1c0-.7-.8-1-1.3-.6L4.4 8.8H1.9c-.5 0-.9.4-.9.9z"/>' + [['12.4 9.8', 3.4, 4.4], ['15.4 7.5', 6.7, 9], ['18.4 5.2', 10.2, 13.6]].map(([from, r, h]) => `<path class="wave" d="M${from}a${r} ${r} 0 0 1 0 ${h}" fill="none" stroke="currentColor" stroke-width="1.8" stroke-linecap="round"/>`).join(''),
  back: stroke('M15 5l-7 7 7 7', 3), forth: stroke('M9 5l7 7-7 7', 3),
  camera: '<rect x="2.3" y="5.2" width="14.7" height="14" rx="2.9"/><path d="M17.9 10.3c0-.4.2-.8.5-1l3.2-2.4c.6-.4 1.4 0 1.4.8v9.4c0 .8-.8 1.2-1.4.8l-3.2-2.4c-.3-.2-.5-.6-.5-1z"/>',
  waves: '<circle cx="12" cy="12" r="2"/>' + stroke('M9.04 16.08a5.04 5.04 0 1 1 5.92 0M7.2 18.6a8.16 8.16 0 1 1 9.6 0M5.48 20.98a11.1 11.1 0 1 1 13.04 0', 1.68),
  shrink: stroke('M3.6 3.6l6.8 6.8M10.4 5v5.4H5M20.4 20.4l-6.8-6.8M13.6 19v-5.4H19', 2.4),
  convert: stroke('M5.43 5.93A8.93 8.93 0 0 1 20.8 10.8M18.4 18.3A8.93 8.93 0 0 1 3.2 13.2', 2.1) + head('M18.4 11h4.9l-2.5 3.3zM5.6 13.2H.7l2.4-3.4z'),
  dots: '<circle cx="4.6" cy="12" r="2"/><circle cx="12" cy="12" r="2"/><circle cx="19.4" cy="12" r="2"/>',
  house: '<path d="M12.9 3.2l8.6 7.3c.6.5.7 1.3.2 1.8-.4.5-1.2.6-1.7.2l-.5-.4V19a2 2 0 0 1-2 2h-3.2v-5.4a1 1 0 0 0-1-1h-2.6a1 1 0 0 0-1 1V21H6.5a2 2 0 0 1-2-2v-6.9l-.5.4c-.5.4-1.3.3-1.7-.2-.5-.5-.4-1.3.2-1.8l8.6-7.3c.5-.4 1.3-.4 1.8 0z"/>',
  grid: [3, 13].flatMap(x => [3, 13].map(y => `<rect x="${x}" y="${y}" width="8" height="8" rx="2.2"/>`)).join(''),
  note: '<ellipse cx="7" cy="18" rx="3.4" ry="2.7"/><ellipse cx="17" cy="16" rx="3.4" ry="2.7"/>' + stroke('M9.6 18V6.2l10-2.2v12', 1.8),
  timer: stroke('M12 6.6V3.2a8.8 8.8 0 1 1-6.6 3M12.6 12.6L8.3 8.3', 2.1),
  again: stroke('M19.6 12a7.6 7.6 0 1 1-2.3-5.4l2.5 2.4M20.2 4v5.2H15', 2.2),
  target: stroke('M12 21a9 9 0 1 0 0-18 9 9 0 0 0 0 18zM12 16.6a4.6 4.6 0 1 0 0-9.2 4.6 4.6 0 0 0 0 9.2z', 2) + '<circle cx="12" cy="12" r="1.7"/>',
  cup: '<path d="M4 7h13v6a6 6 0 0 1-6 6h-1a6 6 0 0 1-6-6z"/>' + stroke('M17 8.5h1.5a2.7 2.7 0 0 1 0 5.4H16.6M3 21.5h15', 1.8),
  phone: '<path d="M6.6 2.8c.7-.3 1.5 0 1.9.7l1.6 3.3c.3.6.1 1.3-.4 1.8L8.3 10c1.2 2.4 3.3 4.5 5.7 5.7l1.4-1.4c.5-.5 1.2-.7 1.8-.4l3.3 1.6c.7.4 1 1.2.7 1.9-.8 2.2-2.6 3.9-4.7 3.7C9.3 20.4 3.6 14.7 2.9 7.5c-.2-2.1 1.5-3.9 3.7-4.7z"/>',
  down: '<path fill-rule="evenodd" d="M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20zM11 6.5a1 1 0 0 1 2 0v7.1l2.6-2.6a1 1 0 0 1 1.4 1.4l-4.3 4.3a1 1 0 0 1-1.4 0L7 12.4A1 1 0 0 1 8.4 11l2.6 2.6z"/>',
  hammer: stroke('M13.2 10.2L4.6 19.4', 4) + '<path d="M9.4 5.2c2.6-2 6-2.1 8.3.2l3.9 3.9c.4.4.4 1 0 1.4l-1.9 1.9c-.4.4-1 .4-1.4 0l-1-1-1.3 1.3-4.6-4.6 1.2-1.2c-.8-.8-1.9-1.2-3-1.2-.4 0-.5-.5-.2-.7z"/>',
  arrow: stroke('M6.5 17.5l11-11M8.5 6.5h9v9', 2.6),
  fetch: stroke('M12 3.5v16.4M5.2 13.2l6.8 6.8 6.8-6.8', 2.5),
  buds: '<path d="M4 7.5a3.7 3.7 0 0 1 7.2-1.2c.2.8.2 1.6.2 2.5V19a1.7 1.7 0 0 1-3.4 0v-6.2c-2.2.3-4-1.9-4-5.3z"/><path d="M20 7.5a3.7 3.7 0 0 0-7.2-1.2c-.2.8-.2 1.6-.2 2.5V19a1.7 1.7 0 0 0 3.4 0v-6.2c2.2.3 4-1.9 4-5.3z"/>',
  bolt: '<path d="M13.6 2L5 13.4h5.6L9.4 22 19 10.2h-6z"/>',
  speaker: '<path d="M3 9.3v5.4c0 .6.4 1 1 1h3l4.5 3.9c.6.5 1.5.1 1.5-.7V5.1c0-.8-.9-1.2-1.5-.7L7 8.3H4c-.6 0-1 .4-1 1z"/>' + stroke('M16 9.3a4 4 0 0 1 0 5.4M18.7 6.7a7.7 7.7 0 0 1 0 10.6', 1.9),
  terminal: '<path fill-rule="evenodd" d="M5 3.5h14a3 3 0 0 1 3 3v11a3 3 0 0 1-3 3H5a3 3 0 0 1-3-3v-11a3 3 0 0 1 3-3zM5.7 8a1 1 0 0 0 0 1.4L8.3 12l-2.6 2.6a1 1 0 1 0 1.4 1.4l3.3-3.3a1 1 0 0 0 0-1.4L7.1 8a1 1 0 0 0-1.4 0zM12 14.5a1 1 0 0 0 0 2h5a1 1 0 0 0 0-2z"/>',
  check: stroke('M12 21.2a9.2 9.2 0 1 0 0-18.4 9.2 9.2 0 0 0 0 18.4zM8.2 12.6l2.6 3 5-7', 2.3),
  ball: stroke('M12 21.5a9.5 9.5 0 1 0 0-19 9.5 9.5 0 0 0 0 19zM12 3v4M20.6 9.3l-3.9 1.2M17.4 19.5l-2.5-3.3M6.6 19.5l2.5-3.3M3.4 9.3l3.9 1.2', 1.7) + '<path d="M12 7.3l4.5 3.2-1.7 5.3H9.2l-1.7-5.3z"/>',
  bulb: '<path d="M12 2.2a7 7 0 0 0-4.2 12.6c.8.6 1.2 1.3 1.2 2.2h6c0-.9.4-1.6 1.2-2.2A7 7 0 0 0 12 2.2zM9.3 18.3h5.4v1.2a2 2 0 0 1-2 2h-1.4a2 2 0 0 1-2-2z"/>',
  bike: stroke('M6 20.3a3.8 3.8 0 1 0 0-7.6 3.8 3.8 0 0 0 0 7.6zM18 20.3a3.8 3.8 0 1 0 0-7.6 3.8 3.8 0 0 0 0 7.6zM6 16.5l3.2-6.2h6.6l2.2 6.2M9.2 10.3l3.5 6.2 3.1-6.2M8 7.7h3M15.8 10.3l-1-4h2.9', 1.8),
};
/// What is in a home, for the tiles of `house.js`.
Object.assign(PICTURES, {
  floorlamp: '<path d="M8.3 2.5h7.4l2.3 7H6z"/>' + stroke('M12 9.5v11M8.5 21h7', 2),
  tablelamp: '<path d="M8 3h8l3 9H5z"/>' + stroke('M12 12v6', 2.4) + '<path d="M8 21a4 3 0 0 1 8 0z"/>',
  pendant: stroke('M12 2v6', 2) + '<path d="M10 7.5h4c3.5 1.5 6 4.5 6.5 8.5h-17C4 12 6.5 9 10 7.5zM9 17.5h6a3 3 0 0 1-6 0z"/>',
  strip: '<path d="M12 2.2a6.5 6.5 0 0 0-6.5 6.5c0 1.3.4 2.5 1 3.5h11c.6-1 1-2.2 1-3.5A6.5 6.5 0 0 0 12 2.2zM8.5 13.8h7v2.3h-7zM8.5 17.6h7v1.4a2.6 2.6 0 0 1-2.6 2.6h-1.8a2.6 2.6 0 0 1-2.6-2.6z"/>',
  spot: '<path d="M3 4h18v3.2H3zM7 8.8h10l-1.5 3h-7z"/>' + stroke('M12 14.5v5M7.5 14.3l-2 4M16.5 14.3l2 4', 1.9),
  fan: '<path d="M11 10.6c-3-2.2-3.4-7.9.6-8.3 3.8-.4 4.3 4 2 6.9l-.9 1.2a2 2 0 0 0-1.7.2zM13.7 11c2.2-3 7.9-3.4 8.3.6.4 3.8-4 4.3-6.9 2l-1.2-.9a2 2 0 0 0-.2-1.7zM13 13.4c3 2.2 3.4 7.9-.6 8.3-3.8.4-4.3-4-2-6.9l.9-1.2a2 2 0 0 0 1.7-.2zM10.3 13c-2.2 3-7.9 3.4-8.3-.6-.4-3.8 4-4.3 6.9-2l1.2.9a2 2 0 0 0 .2 1.7z"/>',
  curtains: stroke('M2.5 3.5h19', 2.2) + '<path d="M3.5 6h5c0 5-1 10.5-5 15zM20.5 6h-5c0 5 1 10.5 5 15z"/>',
  curtainsClosed: stroke('M2.5 3.5h19', 2.2) + '<path d="M3.5 6h7.7v15H3.5zM12.8 6h7.7v15h-7.7z"/>',
  blinds: stroke('M2.5 3.5h19M4.5 7.5h15M4.5 11.3h15', 2.2), blindsClosed: stroke('M2.5 3.5h19M4.5 7.5h15M4.5 11.5h15M4.5 15.5h15M4.5 19.5h15', 2.2),
  hifi: '<path fill-rule="evenodd" d="M7.5 2h9A2.5 2.5 0 0 1 19 4.5v15a2.5 2.5 0 0 1-2.5 2.5h-9A2.5 2.5 0 0 1 5 19.5v-15A2.5 2.5 0 0 1 7.5 2zM12 4.5a1.7 1.7 0 1 0 0 3.4 1.7 1.7 0 0 0 0-3.4zM12 10a4.7 4.7 0 1 0 0 9.4 4.7 4.7 0 0 0 0-9.4zm0 2.5a2.2 2.2 0 1 1 0 4.4 2.2 2.2 0 0 1 0-4.4z"/>',
  tv: '<rect x="2" y="4" width="20" height="13" rx="2.5"/>' + stroke('M8 20.5h8', 2),
  plug: '<path d="M8 2.5a1.2 1.2 0 0 1 1.2 1.2V7h5.6V3.7a1.2 1.2 0 0 1 2.4 0V7H18a1 1 0 0 1 1 1v3a7 7 0 0 1-5.8 6.9v3.6h-2.4v-3.6A7 7 0 0 1 5 11V8a1 1 0 0 1 1-1h.8V3.7A1.2 1.2 0 0 1 8 2.5z"/>',
  drop: '<path d="M12 2.5c3.5 4.2 6.5 7.8 6.5 11.7a6.5 6.5 0 0 1-13 0c0-3.9 3-7.5 6.5-11.7z"/>',
  thermometer: '<path d="M12 2a3 3 0 0 1 3 3v8.3a5 5 0 1 1-6 0V5a3 3 0 0 1 3-3z"/>',
  purifier: '<path fill-rule="evenodd" d="M8 2h8a2.5 2.5 0 0 1 2.5 2.5v15A2.5 2.5 0 0 1 16 22H8a2.5 2.5 0 0 1-2.5-2.5v-15A2.5 2.5 0 0 1 8 2zm.5 3.5v1.7h7V5.5zM12 10a4 4 0 1 0 0 8 4 4 0 0 0 0-8z"/>',
  locked: '<path fill-rule="evenodd" d="M12 2a5 5 0 0 1 5 5v2.5h.5A2.5 2.5 0 0 1 20 12v7.5a2.5 2.5 0 0 1-2.5 2.5h-11A2.5 2.5 0 0 1 4 19.5V12a2.5 2.5 0 0 1 2.5-2.5H7V7a5 5 0 0 1 5-5zm0 2.3A2.7 2.7 0 0 0 9.3 7v2.5h5.4V7A2.7 2.7 0 0 0 12 4.3z"/>',
  unlocked: '<path fill-rule="evenodd" d="M17 1.5a5 5 0 0 1 5 5V10h-2.3V6.5a2.7 2.7 0 0 0-5.4 0v3h.2A2.5 2.5 0 0 1 17 12v7.5a2.5 2.5 0 0 1-2.5 2.5h-10A2.5 2.5 0 0 1 2 19.5V12a2.5 2.5 0 0 1 2.5-2.5H12v-3a5 5 0 0 1 5-5z"/>',
  garage: stroke('M2.5 9.5L12 3.5l9.5 6V20.5', 2) + stroke('M2.5 9.5v11', 2) + '<path d="M6 11h12v2.6H6zM6 14.8h12v2.6H6zM6 18.6h12v2.4H6z"/>',
  garageOpen: stroke('M2.5 9.5L12 3.5l9.5 6V20.5M2.5 9.5v11', 2) + '<path d="M6 11h12v2.6H6z"/>',
  sunrise: '<path d="M6.5 16a5.5 5.5 0 0 1 11 0z"/>' + stroke('M2 19.5h20M12 7.5v-5M9.3 4.8L12 2.3l2.7 2.5M3.5 15.5h.6M19.9 15.5h.6M5.8 9.3l.7.7M18.2 9.3l-.7.7', 1.9),
  popcorn: '<path d="M5 10.5h14l-2 11H7z"/><circle cx="7.5" cy="7.5" r="3"/><circle cx="12" cy="5.5" r="3.4"/><circle cx="16.5" cy="7.5" r="3"/>',
  moon: '<path d="M10 2.5a9.5 9.5 0 1 0 11.5 11.8A8 8 0 0 1 10 2.5z"/>' + `<path d="${star(18, 5.5, 3.6)}"/>`,
  tick: stroke('M5 12.5l4.7 5L19 6.5', 3), power: stroke('M12 3v8.5M7.2 5.8a8 8 0 1 0 9.6 0', 2.2),
  star: stroke('M12 3.2l2.7 5.7 6.2.8-4.6 4.3 1.2 6.2L12 17.2l-5.5 3 1.2-6.2L3.1 9.7l6.2-.8z', 1.9),
  starred: '<path fill="#ffd600" stroke="#ffd600" stroke-width="1.9" stroke-linejoin="round" d="M12 3.2l2.7 5.7 6.2.8-4.6 4.3 1.2 6.2L12 17.2l-5.5 3 1.2-6.2L3.1 9.7l6.2-.8z"/>',
  flame: '<path d="M12.5 1.5c.7 3.5 6 6 6 12a6.5 6.5 0 0 1-13 .5c0-3 1.5-4.5 2.5-6.5.8 1 1 1.8 1.2 2.7C11 8 12.5 5 12.5 1.5z"/>',
  minus: stroke('M5 12h14', 2.8), plus: stroke('M5 12h14M12 5v14', 2.8),
});
const picture = name => `<svg class="i" viewBox="0 0 24 24" fill="currentColor" aria-hidden="true">${PICTURES[name]}</svg>`;

// MARK: Music

/// Covers of our own, in flat colours. The first one is also in the film. The last two are of videos.
const COVERS = [
  `<path fill="#5B3A8E" d="M0 0h200v30H0z"/><path fill="#9A4597" d="M0 30h200v24H0z"/><path fill="#D9557F" d="M0 54h200v24H0z"/><path fill="#F57A5F" d="M0 78h200v24H0z"/><path fill="#FDA651" d="M0 102h200v28H0z"/><circle fill="#FFE3A1" cx="100" cy="104" r="34"/><path fill="#8A3A78" d="M0 130V96C23 96 23 116 46 116S69 122 92 122s29-14 58-14 25-20 50-20v42z"/><path fill="#552A66" d="M0 130v-10c20 0 20-8 40-8s28 17 56 17 32-3 64-3 20-16 40-16v20z"/><path fill="#35215A" d="M0 130h200v70H0z"/><g fill="#FDA651"><rect x="69" y="136" width="62" height="6" rx="3"/><rect x="77" y="149" width="46" height="6" rx="3"/><rect x="84" y="162" width="32" height="6" rx="3"/><rect x="91" y="175" width="18" height="6" rx="3"/></g>`,
  `<path fill="#0E2A47" d="M0 0h200v200H0z"/><circle cx="146" cy="50" r="22" fill="#F4F1DE"/><path fill="#17406B" d="M0 78h30v-22h34v34h26V44h30v52h32V70h48v130H0z"/><path fill="#F2CC8F" d="M12 92h8v10h-8zM40 72h8v10h-8zM40 92h8v10h-8zM98 60h8v10h-8zM98 82h8v10h-8zM162 84h8v10h-8zM180 104h8v10h-8z"/><path fill="#0A1B30" d="M0 150h200v50H0z"/><rect x="34" y="112" width="132" height="50" rx="12" fill="#3FC1C9"/><path fill="#0E2A47" d="M46 122h22v18H46zM76 122h22v18H76zM106 122h22v18h-22zM136 122h20v18h-20z"/><path fill="#F4F1DE" d="M34 148h132v5H34z"/><circle cx="64" cy="164" r="8" fill="#F4F1DE"/><circle cx="136" cy="164" r="8" fill="#F4F1DE"/>`,
  `<path fill="#DCEBF2" d="M0 0h200v200H0z"/><path fill="#B9D6E3" d="M0 120l52-58 40 44 38-60 70 84v70H0z"/><path fill="#fff" d="M52 62l16 18-10 6-8-5-9 7-8-5zM130 46l19 23-12 8-9-7-11 8-7-7z"/><path fill="#7FB2C8" d="M0 150c40-24 70-6 104-8s60-26 96-12v70H0z"/><path fill="#E4572E" d="M88 128h34v36H88z"/><path fill="#8C2F1B" d="M82 130l23-22 23 22z"/><path fill="#FFE8A3" d="M99 142h12v22H99z"/><g fill="#fff"><circle cx="24" cy="30" r="4"/><circle cx="84" cy="24" r="3"/><circle cx="172" cy="34" r="4"/><circle cx="150" cy="104" r="3"/><circle cx="32" cy="104" r="4"/></g>`,
  `<path fill="#1D2A5E" d="M0 0h200v200H0z"/><path fill="#34418A" d="M0 74h200v40H0z"/><path fill="#6A5FA8" d="M0 106h200v50H0z"/><path fill="#FFE3A1" opacity=".42" d="M118 54L0 12v76zM118 54l82-26v52z"/><path fill="#F4F1DE" d="M104 72h28l9 88H95z"/><path fill="#E4572E" d="M102.2 90h31.6l2 20h-35.6zM98 132h40l2 20H96z"/><path fill="#FFF3CF" d="M107 44h22v20h-22z"/><path fill="#8C2F1B" d="M102 45l16-15 16 15z"/><path fill="#101736" d="M98 63h40v10H98zM56 164c14-16 30-10 44-13s42-3 56 13l16 14H40z"/><path fill="#0B1130" d="M0 168c22-10 42 3 66 1s46-11 72-4 42 6 62 0v35H0z"/><path fill="#6A5FA8" d="M18 182h34v4H18zM84 178h46v4H84zM150 188h30v4h-30z"/>`,
  `<path fill="#F6C27A" d="M0 0h200v200H0z"/><circle cx="100" cy="92" r="66" fill="#FBDCA8"/><path fill="#fff" d="M100 34l42 76h-42z"/><path fill="#E8DCCB" d="M100 34l-42 76h42z"/><path fill="#fff" d="M22 104h156l-34 52H56z"/><path fill="#E8DCCB" d="M22 104l78 22 78-22-34 52H56z"/><path fill="#2F86AE" d="M0 150c18-10 32-10 50 0s32 10 50 0 32-10 50 0 32 10 50 0v50H0z"/><path fill="#1F6A90" d="M0 176c18-10 32-10 50 0s32 10 50 0 32-10 50 0 32 10 50 0v24H0z"/>`,
];
const SONGS = [
  { title: 'Last Light on the Bay', artist: 'Paper Harbour', length: 214, tint: '#ff9f5a' },
  { title: 'Night Tram', artist: 'Kite Season', length: 187, tint: '#3fc1c9' },
  { title: 'First Snow on the Fourth Floor', artist: 'Glass Orchard', length: 242, tint: '#9fd3ea' },
];
/// What can play in place of a song: a video, or an app of which only the sound is known. `known` is what the app also
/// shows with Titles From Every App. A song and a video have a picture, everything else has the icon of its app.
export const FILM = { kind: 'video', title: 'The Lighthouse Keeper', artist: 'Northern Shores', length: 5024, at: 1571, tint: '#ffcf7a', cover: 3 };
export const SITE = { kind: 'sound', title: 'Safari', app: 'web', length: Infinity, at: 156, tint: '#5ac8fa', known: { kind: 'video', title: 'Fold a Paper Boat', artist: 'The Workshop', length: 504, tint: '#ffb35c', cover: 4 } };
export const cover = index => `<svg class="cover" viewBox="0 0 200 200" aria-hidden="true">${COVERS[index]}</svg>`;

/// A rhythm of our own for bars that follow the sound: how loud it gets at every step, how fast that fades, and how tall
/// the bar can be. As in `Bands` of the app the beat is in the middle, voices are around it, and what hisses is at the ends.
const STEP = 0.15, BEAT = [
  ['2...9...2...9...2...9...2.4.9.6.', 0.12, 0.5], ['4...7...3...8...5.4.7...4...8.5.', 0.3, 0.8], ['9.......9..6....9.......9.6.....', 0.2, 1],
  ['7...4...7.4.5...7...4...6.4.7...', 0.26, 0.92], ['3.5.8...4.6.7...3.4.8...5.7.6...', 0.24, 0.76], ['3.6.3.6.3.6.3.6.3.6.3.6.3.6.5.6.', 0.08, 0.5],
];
const LOOP = BEAT[0][0].length * STEP;
document.head.append(Object.assign(document.createElement('style'), { textContent: `@media (prefers-reduced-motion: no-preference) {${BEAT.map(([steps, fade, peak], bar) => {
  // Twice around, so that the end runs on into the beginning.
  let loud = 0, frames = '';
  const add = (time, level) => { if (time >= LOOP) frames += `${((time - LOOP) / LOOP * 100).toFixed(2)}%{height:${((0.12 + 0.88 * level) * peak * 100).toFixed(1)}%}`; };
  [...steps, ...steps].forEach((step, k) => {
    const time = k * STEP;
    add(time, loud);
    // A bar rises in no time, but not in none.
    if (step > loud * 9) { loud = step / 9; add(time + 0.035, loud); }
    loud *= Math.exp(-STEP / fade);
  });
  add(2 * LOOP, loud);
  return `@keyframes beat${bar}{${frames}}.bars.play.live i:nth-child(${bar + 1}){animation-name:beat${bar};animation-duration:${LOOP}s!important;animation-timing-function:linear;animation-delay:var(--at)}`;
}).join('')}}` }));

/// The page with the choices that matter, in the order and the words of `Setup.swift`.
const CHOICES = [
  ['follows', 'waveform', 'Bars Follow the Sound', 'macOS asks first. Nothing is recorded or stored.'],
  ['titles', 'film', 'Titles From Every App', 'YouTube and Netflix too, but Apple may block it.'],
  ['levels', 'speaker', 'Volume and Brightness', 'In the island, instead of the pop-up of macOS.'],
  ['updates', 'down', 'Update Automatically', 'New versions from GitHub, without asking.'],
];

// MARK: Calendar

/// What someone could have planned, by day of the week: from, until, what and the colour of the calendar. No time: the whole day.
const [SEA, LEAF, PLUM, SUN] = ['#1d99f5', '#5fd12f', '#c763dd', '#ff9230'];
const WEEK = [
  [],
  [['9:30', '9:45', 'Stand-up', SEA], ['16:00', '17:00', 'Piano lesson', PLUM]],
  [['11:00', '11:45', 'Interview', SEA]],
  [[null, null, 'Noor in Lisbon', LEAF], ['13:00', '14:00', 'Lunch with the team', SEA], ['19:30', '21:00', 'Choir', PLUM]],
  [],
  [['9:30', '9:45', 'Stand-up', SEA], ['18:15', '19:00', 'Train to the coast', SUN]],
  [['10:00', '11:00', 'Farmers’ market', LEAF]],
];
/// It is always a few minutes before ten here, so that the first of today can be joined.
const TODAY = [[null, null, 'Sam’s birthday', PLUM], ['10:00', '10:45', 'Design Review', SEA, 'Zoom'], ['12:30', '13:15', 'Lunch in the park', LEAF], ['16:00', '16:30', 'Dentist', SUN], ['19:00', '20:30', 'Climbing', PLUM]];
const FEASTS = { '12-25': 'Christmas Day', '1-1': 'New Year’s Day' };
/// Sunday or Monday, as the visitor is used to.
const FIRST = (() => { try { const place = new Intl.Locale(navigator.language); return (place.getWeekInfo?.() ?? place.weekInfo).firstDay % 7; } catch { return 1; } })();
const midnight = (date = new Date()) => new Date(date.getFullYear(), date.getMonth(), date.getDate());
const dayAfter = (date, days) => new Date(date.getFullYear(), date.getMonth(), date.getDate() + days);
const same = (a, b) => a.toDateString() === b.toDateString();
const sameMonth = (a, b) => a.getFullYear() === b.getFullYear() && a.getMonth() === b.getMonth();
/// A calendar without any gaps would not look like one of a person, so every now and then a day is empty.
function planned(date) {
  if (same(date, new Date())) return TODAY;
  const feast = FEASTS[`${date.getMonth() + 1}-${date.getDate()}`];
  return feast ? [[null, null, feast, LEAF]] : (date.getDate() * 7 + date.getMonth()) % 5 ? WEEK[date.getDay()] : [];
}
/// What fits, as in `DayPlan`: four events, or three with something for the whole day above them.
function dayPlan(date) {
  const all = planned(date), days = all.filter(event => !event[0]), timed = all.filter(event => event[0]).slice(0, days.length ? 3 : 4);
  const whole = days.slice(0, timed.length === 3 ? 2 : timed.length === 2 ? 3 : 4);
  return { whole, timed, more: all.length - whole.length - timed.length };
}
const spell = (date, options) => date.toLocaleDateString('en-US', options);
const hour = time => { const [h, m] = time.split(':'); return new Date(2000, 0, 1, h, m).toLocaleTimeString('en-US', { hour: 'numeric', minute: '2-digit' }); };

// MARK: Minutes

const MINUTES = [1, 5, 10, 25, 60];
/// The slider, as in `TimeScale`: half of it goes to the first half hour. Whole minutes up to an hour, then steps of five.
const MARKS = [[0, 1], [0.5, 30], [0.8, 60], [1, 180]], MOST = 180;
function minutesAt(place) {
  const x = Math.min(1, Math.max(0, place)), k = Math.max(1, MARKS.findIndex(([to]) => x <= to)), [[a, from], [b, to]] = [MARKS[k - 1], MARKS[k]];
  const exact = from + (x - a) / (b - a) * (to - from);
  return exact <= 60 ? Math.round(exact) : Math.round(exact / 5) * 5;
}
function place(minutes) {
  const k = Math.max(1, MARKS.findIndex(([, to]) => minutes <= to)), [[a, from], [b, to]] = [MARKS[k - 1], MARKS[k]];
  return a + (minutes - from) / (to - from) * (b - a);
}
/// Where the arrow keys stop.
const STOPS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 15, 20, 25, 30, 35, 40, 45, 50, 55, 60, 75, 90, 105, 120, 135, 150, 165, 180];
const many = (count, word) => count ? `${count} ${word}${count === 1 ? '' : 's'}` : '';
/// Whoever has no pointer has nothing to let go of.
const KEYS = 'Press Return to start';
const inWords = minutes => [many(Math.floor(minutes / 60), 'hour'), many(minutes % 60, 'minute')].filter(Boolean).join(' ');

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

/// How the bar for volume and brightness moves, as in `LevelGlide`: as one thing with a speed of its own, and not from step
/// to step. `pull` is how fast a held key takes it along, and `give` how far its end gives way to whoever presses on.
class Glide {
  constructor(at) { this.place = this.goal = at; this.speed = this.pull = this.give = this.giving = this.pushed = 0; this.stiff = 22; }
  get rests() { return this.place === this.goal && !this.speed && !this.pull && !this.give && !this.giving && !this.pushed; }
  go(to) { this.goal = Math.min(1, Math.max(0, to)); this.pull = 0; this.stiff = still.matches ? 60 : 22; }
  /// On to the next whole step, never back: that would look like a mistake.
  letGo() {
    if (!this.pull) return;
    const slows = still.matches ? 60 : 36;
    this.go(Math.ceil((this.place + this.speed / slows) * 16 - 0.001) / 16);
    this.stiff = slows;
  }
  press() { if (!still.matches && this.place > 0.98) this.pushed = 0.08; }
  step(time) {
    const settle = (place, speed, goal, stiff, t) => { const away = place - goal, push = speed + stiff * away, ease = Math.exp(-stiff * t); return [goal + (away + push * t) * ease, (speed - stiff * push * t) * ease]; };
    if (this.pull) {
      const ease = Math.exp(-time * 28), behind = this.speed - this.pull;
      this.place += this.pull * time + behind * (1 - ease) / 28;
      this.speed = this.pull + behind * ease;
    } else [this.place, this.speed] = settle(this.place, this.speed, this.goal, this.stiff, time);
    if (this.place >= 1 && this.speed > 0) {
      // It arrives with some speed left, and the end takes that over.
      if (this.pull) { this.goal = 1; if (!still.matches) this.giving = this.speed; }
      this.place = 1; this.speed = this.pull = 0;
    }
    const pushes = Math.min(time, this.pushed);
    if (pushes) [this.give, this.giving] = settle(this.give, this.giving, 0.055, 17, pushes);
    this.pushed -= pushes;
    [this.give, this.giving] = settle(this.give, this.giving, 0, 17, time - pushes);
    // Closer than anyone can see.
    if (!this.pull && Math.abs(this.place - this.goal) < 0.0004 && Math.abs(this.speed) < 0.01) { this.place = this.goal; this.speed = 0; }
    if (!this.pushed && Math.abs(this.give) < 0.0004 && Math.abs(this.giving) < 0.01) this.give = this.giving = 0;
  }
}

const moving = new Set();
let last = 0, asked = false, count = 0;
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
    /// `film` is what plays in place of a song.
    this.song = 0; this.film = null; this.playing = false; this.position = 81; this.since = now();
    this.shuffle = false; this.repeat = 'off';
    /// Show New Songs: a card when another song starts by itself. Off until someone turns it on.
    this.newSongs = false;
    /// The songs that someone added to the favorites.
    this.favorites = new Set();
    this.timer = null;
    this.tasks = {};
    this.volume = 0.5;
    /// The choices of the page Set Up, as they are in the app at first. `sets` is for an island with room for that page.
    this.follows = false; this.titles = false; this.levels = false; this.updates = true; this.sets = false;
    /// Off until someone turns it on, as in the app. `month` is another one than this month, if someone went there.
    this.calendar = false; this.day = midnight(); this.month = null;
    /// Keep It Small: closed, it only shows its essence, with one circle at most.
    this.small = false;
    /// Liquid Glass, for an island that floats. Beside a notch it stays black.
    this.glass = false;
    /// The file that waits for a choice.
    this.file = null;
    this.page = null; this.alert = null;
    this.hovering = false; this.pressed = false;
    this.circles = new Map();
    this.listeners = [];
    host.classList.add('island');
    host.setAttribute('role', 'group');
    host.setAttribute('aria-label', label);
    host.innerHTML = `<div class="circles"></div><div class="frost"></div><svg class="body" aria-hidden="true"><path/></svg><button class="handle" type="button"></button><div class="mask"><div class="camera"></div><svg class="shine" aria-hidden="true"><linearGradient id="shine${++count}" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#fff" stop-opacity=".42"/><stop offset=".45" stop-color="#fff" stop-opacity=".1"/><stop offset="1" stop-color="#fff" stop-opacity=".24"/></linearGradient><path stroke="url(#shine${count})"/></svg></div><span class="lens"></span><div class="loose"></div>`;
    this.shape = host.querySelector('.body path');
    this.body = host.querySelector('.body');
    this.frost = host.querySelector('.frost');
    this.shine = host.querySelector('.shine path');
    this.mask = host.querySelector('.mask');
    this.handle = host.querySelector('.handle');
    this.ring = host.querySelector('.circles');
    this.loose = host.querySelector('.loose');
    const g = this.geometry();
    this.springs = { left: new Spring(g.left), right: new Spring(g.right), y: new Spring(g.y), h: new Spring(g.h), top: new Spring(g.top), corner: new Spring(g.corner) };
    this.listen();
    this.render();
    new ResizeObserver(([entry]) => this.resize(entry.contentRect.width / 100)).observe(host);
    new IntersectionObserver(([entry]) => {
      this.seen = entry.isIntersecting;
      host.classList.toggle('unseen', !this.seen);
      if (this.seen) this.tick(); else this.wind();
      this.onRender?.();
    }).observe(host);
  }

  /// Whether something in it changes by itself with the time. An alert covers all of it, but a timer rings through that.
  counts() {
    if (this.timer && this.timer.left == null) return true;
    if (this.alert) return false;
    const task = this.tasks[this.page ?? this.order[0]];
    return (this.playing && this.order.includes('music')) || (!!task && (task.until > now() || !!task.counts || (!!this.page && !!task.attached && task.progress == null)));
  }
  /// Its clock only runs while something counts and someone can see it.
  wind() {
    const runs = !!this.seen && !this.away && this.counts();
    if (runs === !!this.beat) return;
    clearInterval(this.beat);
    this.beat = runs ? setInterval(() => this.tick(), 200) : 0;
  }

  resize(u) { if (u && u !== this.u) { this.u = u; this.draw(); this.marquees(); } }

  // What someone or a script can do

  /// - Parameter house: gives it a home to control, as a page beside the others.
  furnish(house) { this.house = house; return house; }
  onUse(call) { this.listeners.push(call); }

  /// What plays now: a song, a video, or only a sound.
  get track() { return (this.titles && this.film?.known) || (this.film ?? SONGS[this.song]); }
  play(song = this.song) {
    this.unload();
    this.song = (song + SONGS.length) % SONGS.length; this.playing = true; this.since = now();
    this.first('music');
  }
  /// A video or a sound takes the place of the song.
  watch(film) { Object.assign(this, { film, position: film.at, playing: true, since: now(), key: null }); this.first('music'); }
  /// Back to the songs.
  unload() { if (this.film) { this.film = null; this.position = 81; this.key = null; } }
  /// - Parameter round: which of the four, for focus and the break after it.
  start(seconds, name = 'Timer', round = 1) { this.timer = { name, round, total: seconds, end: now() + seconds, left: null }; this.first('timer'); }
  task(id, task) {
    this.tasks[id] = { color: '#3cd3fe', icon: 'terminal', started: now(), ...this.tasks[id], ...task };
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
  open(page = this.order[0] ?? 'home') {
    clearTimeout(this.leaving);
    this.settle(); this.dismiss();
    // It always opens at today.
    if (page === 'calendar' && this.page !== page) { this.day = midnight(); this.month = null; }
    if (page === 'house' && this.page !== page) { this.house.opened = this.house.question = null; }
    this.page = page; this.render();
  }
  close() { this.settle(); this.page = null; this.file = null; this.render(); }
  /// Someone holds a file above the island, or chose one. Now it asks what to do with it.
  offer(file) { clearTimeout(this.leaving); this.settle(); this.dismiss(); this.file = file; this.page = 'drop'; this.render(); }
  /// - Parameter how: `send`, `smaller` or `convert`.
  give(how) {
    const { file } = this;
    if (!file || this.given) return;
    // macOS takes over from here, and the island has nothing more to say.
    if (how === 'send') { this.close(); return this.sent?.(file); }
    this.given = { file, how, wait: setTimeout(() => this.settle(true), 500) };
    // It stays as it is for a moment, because something small is done before anyone could read how far it is.
    for (const button of this.view.querySelectorAll('.targets button')) button.classList.add(button.dataset.how === how ? 'over' : 'faded');
  }
  /// What was let go becomes an activity. Also when the island goes on to something else before that moment is over.
  settle(open = false) {
    if (!this.given) return;
    const { file, how, wait } = this.given, made = file.ways[how], smaller = how === 'smaller', icon = smaller ? 'shrink' : 'convert', color = 'var(--purple)';
    clearTimeout(wait);
    this.given = null; this.file = null;
    // One at a time. What it was still busy with is done at once.
    this.finish?.();
    let progress = 0.04;
    this.finish = () => { clearInterval(this.working); this.finish = null; this.made?.(file, made); };
    const step = () => this.task('files', { title: file.title, detail: smaller ? 'Making smaller' : `Converting ${made.label.replace('To', 'to')}`, icon, color, progress });
    this.page = open ? 'files' : null;
    step();
    this.first('files');
    this.working = setInterval(() => {
      if (!this.tasks.files) { this.finish = null; return clearInterval(this.working); }
      progress = Math.min(1, progress + 0.03 + Math.random() * 0.05);
      if (progress < 1) return step();
      this.finish();
      // Whoever is already busy with something else is not disturbed.
      const free = !this.page || this.page === 'files';
      this.end('files');
      // Something else came out of it, so it has another name. Made smaller, it is still the same picture.
      if (free) this.show({ icon, color, title: smaller ? file.title : made.title, detail: smaller ? `${made.size}, was ${file.size}` : `Converted ${made.label.replace('To', 'to')}`, good: true }, 5);
    }, 110);
  }
  show(alert, seconds = 3.5) {
    this.settle();
    clearTimeout(this.over);
    this.page = null;
    this.alert = { key: Math.random(), ...alert };
    this.render();
    this.over = setTimeout(() => this.dismiss(), seconds * 1000);
  }
  dismiss() { clearTimeout(this.over); if (this.alert) { this.alert = null; this.render(); } }
  /// To what the alert is about, as far as there is something to go to.
  answer() {
    const { click } = this.alert;
    if (click) { this.dismiss(); return click(); }
    const to = this.alert.song ? 'music' : this.alert.join ? 'event' : null; return to && this.order.includes(to) ? this.open(to) : this.dismiss();
  }
  /// A new version of Eiland. It comes by itself, or after a click when that is turned off.
  renew(version, asked) {
    const title = `Eiland ${version}`, soon = { icon: 'down', color: 'var(--sky)', title };
    clearTimeout(this.renewing);
    if (!this.updates && !asked) return this.show({ ...soon, detail: 'New version. Click to install it', click: () => this.renew(version, true) }, 8);
    if (asked) this.show({ ...soon, detail: 'Installing…' }, 90);
    this.renewing = setTimeout(() => this.show({ icon: 'sparkles', color: '#ffd600', title, detail: 'Updated. Click to see what\'s new', click: () => this.news?.() }, 8), asked ? 2200 : 500);
  }
  /// The short card of the song that just began.
  card() { this.show({ song: SONGS[this.song], picture: this.song }, 3); }
  /// Whoever turns it on sees at once what it does: the island closes, and the next song begins.
  setNewSongs(on) {
    this.newSongs = on;
    clearTimeout(this.soon);
    if (!on) return;
    this.close();
    if (!this.playing || this.film) this.play();
    this.soon = setTimeout(() => { if (this.playing && !this.page) { this.skip(1); this.card(); } }, 900);
  }
  /// Something starts in five minutes. It counts down, and tells so right away.
  event({ title, join, color }, seconds) {
    this.task('event', { title, detail: join, icon: 'calendar', small: 'camera', color, until: now() + 299, attached: true, call: join });
    this.first('event');
    this.show({ icon: 'calendar', color, title, join, detail: `In 5 minutes · ${join}` }, seconds);
  }
  /// The key for more volume goes down: one step, from where the bar is now. Whoever finds it full begins again lower,
  /// or there would be nothing to see.
  louder() {
    if (!this.alert?.level) this.glide = new Glide(this.volume >= 1 ? 0.25 : this.volume);
    const to = Math.min(1, this.glide.goal + 1 / 16);
    if (to === this.glide.goal) this.glide.press(); else this.glide.go(to);
    this.volume = to;
    this.settle();
    this.page = null;
    this.alert = { key: 'level', level: true };
    this.render();
    this.drawLevel();
    this.linger();
  }
  /// It stays down, and the bar glides on until it is let go.
  hold() { if (this.alert?.level && this.glide.goal < 1) { clearTimeout(this.over); this.glide.pull = 0.62; this.run(); } }
  letGo() { if (!this.alert?.level) return; this.glide.letGo(); this.volume = this.glide.goal; this.linger(); }
  linger() { clearTimeout(this.over); this.over = setTimeout(() => this.dismiss(), 1400); this.run(); }
  run() { moving.add(this); ask(); }
  /// Back to rest, at once or with a spring.
  clear() { clearTimeout(this.over); clearTimeout(this.given?.wait); clearTimeout(this.calling); clearTimeout(this.soon); clearTimeout(this.renewing); this.unload(); Object.assign(this, { order: [], tasks: {}, timer: null, playing: false, page: null, alert: null, given: null }); this.render(); }

  setSmall(small) { this.small = small; this.key = null; this.render(); }

  /// - Parameter glass: what it is made of. Only one that floats can be of glass.
  setMetrics(metrics, glass = false) {
    if (this.metrics === metrics && this.glass === glass) return;
    this.metrics = metrics; this.glass = glass;
    this.host.classList.add('gone');
    setTimeout(() => { this.key = null; this.render(); this.jump(); this.host.classList.remove('gone'); }, 160);
  }

  // Sizes, as in the app

  side() { return this.metrics.floating ? (this.order.length > 1 ? 30 : 38) : 40; }
  /// Room for words beside the notch, or for a picture when there are none.
  slot(id) { const words = this.words(id), side = this.side(); return words ? Math.max(side, Math.min(100, wide(words.replace(/\d/g, '0'), 13, 600) + 12)) : side; }
  /// Wider than usual only for a long name, but never wider than the player.
  alertWidth(usual) {
    const { title, detail = '', battery, plug, value, good, buttons, join, song } = this.alert;
    const right = battery != null ? 48 : plug != null ? 51 : value ? wide(value, 20, 500) + 16 : good ? 48 : buttons ? 108 : join ? 56 : song ? 48 : 0;
    const words = song ? Math.max(wide(song.title, 17, 700), wide(song.artist, 13, 400)) : Math.max(wide(title, 17, 700), wide(detail, 13, 400));
    return Math.min(372, Math.max(usual, 93 + right + words + 2));
  }
  geometry() {
    const m = this.metrics, half = m.width / 2, low = m.floating || m.below;
    const row = (left, right) => ({ left: -half - left, right: half + right, y: m.top, h: m.height, top: m.floating ? 0 : 6, corner: m.floating ? m.height / 2 : 12, floating: m.floating });
    const panel = (w, h) => ({ left: -w / 2, right: w / 2, y: m.floating ? 6 : 0, h, top: m.floating ? 0 : 10, corner: m.floating ? Math.min(44, h / 2) : Math.min(42, 26 + h * 0.1), floating: m.floating, open: true });
    if (this.alert) return this.alert.level ? panel(268, low ? 46 : 68) : panel(this.alertWidth(low ? 310 : 330), low ? 68 : 92);
    if (this.page) {
      // An app that only plays sound has no time to show.
      if (this.page === 'music') return panel(372, (low ? 190 : 184) - (this.track.kind === 'sound' ? 23 : 0));
      if (this.page === 'setup') return panel(408, low ? 222 : 245);
      if (this.page === 'timer') return panel(344, low ? 76 : 98);
      if (this.page === 'home') return panel(360, low ? 116 : 136);
      if (this.page === 'drop') return panel(372, low ? 104 : 132);
      if (this.page === 'calendar') return panel(408, low ? 205 : 225);
      if (this.page === 'house') { const { width, height } = this.house.size(); return panel(width, (low ? 14 : 38) + height); }
      return panel(356, (low ? 76 : 98) + (this.tasks[this.page]?.progress == null ? 0 : 20));
    }
    if (m.below) return { ...row(0, 0), top: 0, corner: 9 };
    // A loose pill that keeps itself small is no wider than what it shows.
    const tiny = m.floating && this.small;
    if (!this.order.length) return tiny ? row(19 - half, 19 - half) : { ...row(0, 0), ...(m.floating ? {} : { top: 0, corner: 9 }) };
    const side = this.side(), slot = this.words(this.order[0]) ? this.slot(this.order[0]) : m.floating ? 38 : side;
    if (!m.floating) return this.small ? row(slot, 0) : row(side, this.slot(this.order[0]));
    const circles = Math.min(this.small ? 1 : 2, this.order.length - 1) * (m.height + 8) / 2;
    return tiny ? row(slot / 2 - half + circles, slot / 2 - half - circles) : row(side + circles, side - circles);
  }

  /// What stands on the right side in words, or nothing when there is a picture.
  words(id) {
    if (id === 'music') return null;
    if (id === 'timer') return this.timer && clock(this.left());
    const task = this.tasks[id];
    if (!task) return null;
    if (task.value) return task.value;
    if (task.until) return task.until > now() ? clock(Math.ceil(task.until - now())) : 'now';
    return task.counts ? clock(now() - task.started) : null;
  }
  left() { const t = this.timer; return t ? t.left ?? Math.max(0, Math.ceil(t.end - now())) : 0; }
  heard() { return this.playing ? Math.min(this.track.length, this.position + now() - this.since) : this.position; }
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
    const key = this.alert ? `alert ${this.alert.key}` : this.page ? `page ${this.page} ${this.file?.title ?? (this.page === 'house' ? this.house.key : '')}` : this.order.length ? `row ${this.order[0]}` : 'idle';
    const g = this.geometry(), quick = !this.springs || still.matches;
    let fresh = false;
    const held = !this.clicked && this.host.contains(document.activeElement);
    this.host.classList.toggle('floating', !!(this.metrics.floating || this.metrics.below));
    this.host.classList.toggle('open', !!g.open);
    this.host.classList.toggle('glass', !!(this.glass && this.metrics.floating));
    this.host.classList.toggle('plays', this.playing);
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
    // Whoever has no pointer opens it with the keyboard, and hears what it shows.
    this.handle.hidden = !!this.page;
    this.handle.setAttribute('aria-label', this.alert?.title ? `${this.alert.title}. ${this.alert.click ? this.alert.detail : 'Close'}` : `Open the island${this.order.length ? `: ${this.name(this.order[0])}` : ''}`);
    this.aim(g);
    this.placeCircles(g);
    this.tick();
    if (fresh) this.marquees();
    if (fresh) this.house?.paint();
    // Something that changes by itself may not take the keyboard with it.
    if (held && this.lost()) (this.page ? this.view.querySelector(MAIN) ?? this.handle : this.handle).focus({ preventScroll: true });
    if (this.springs) quick ? this.jump() : (moving.add(this), ask());
    // For a page that goes along with it.
    this.onRender?.();
  }

  name(id) { return id === 'music' ? this.track.title : id === 'timer' ? this.timer?.name ?? 'Timer' : id === 'home' ? 'Overview' : id === 'calendar' ? 'Calendar' : id === 'house' ? 'Home' : this.tasks[id]?.title ?? id; }
  icon(id) { return id === 'music' ? { video: 'film', sound: 'speaker' }[this.track.kind] ?? 'note' : id === 'timer' ? (this.timer?.name === 'Focus' ? 'target' : 'timer') : id === 'home' ? 'grid' : id === 'calendar' || id === 'house' ? id : this.tasks[id]?.icon ?? 'terminal'; }

  pages() { return [...this.order, 'home', ...(this.calendar ? ['calendar'] : []), ...(this.house ? ['house'] : [])]; }
  tools() {
    if (this.page === 'drop') return '';
    const pages = this.pages(), at = pages.indexOf(this.page), others = pages.filter(id => id !== this.page);
    // More than there is room for. Then the next two, so that whoever keeps clicking comes past all of them. Beside a
    // notch there is room for the finger with one.
    const most = touch.matches && !this.metrics.floating ? 1 : 2;
    const shown = others.length > most && at >= 0 ? [1, 2].slice(0, most).map(k => pages[(at + k) % pages.length]) : others.slice(0, most);
    return `<div class="tools">${shown.map(id => `<button type="button" data-do="page" data-id="${id}" aria-label="${plain(this.name(id))}">${picture(this.icon(id))}</button>`).join('')}<button type="button" data-do="options" aria-haspopup="menu" aria-label="Options">${picture('dots')}</button></div>`;
  }

  /// The icon of the app says more about a call than a symbol.
  mark(task) { return task.app ? `<span class="app ${task.app}">${picture(task.app === 'web' ? 'compass' : 'camera')}</span>` : picture(task.small ?? task.icon); }
  art() { return this.track.app ? this.mark(this.track) : cover(this.track.cover ?? this.song); }

  rowView() {
    const id = this.order[0], task = this.tasks[id];
    if (id === 'music') return `<span class="start${this.small ? ' one' : ''}">${this.art()}</span>${this.small ? '' : `<span class="stop">${this.bars()}</span>`}`;
    const color = id === 'timer' ? 'var(--orange)' : task.color, words = this.words(id) != null;
    const ring = '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10.4"/><circle class="part" data-live="ring" cx="12" cy="12" r="10.4" pathLength="100"/></svg>';
    if (this.small) {
      if (task?.app) return `<span class="start one">${this.mark(task)}</span>`;
      return words ? `<span class="start only" style="color:${color}"><b data-live="words"></b></span>` : `<span class="start one" style="color:${color}"><i class="turn">${ring}${picture(task.icon)}</i></span>`;
    }
    return `<span class="start small" style="color:${color}">${id === 'timer' ? picture(this.icon(id)) : this.mark(task)}</span><span class="stop" style="color:${color}">${words ? '<b data-live="words"></b>' : `<i class="turn">${ring}</i>`}</span>`;
  }

  pageView() {
    const strip = this.metrics.floating || this.metrics.below ? '' : this.tools();
    if (this.page === 'music') {
      const { track, playing } = this, { kind, length } = track, words = playing ? 'Pause' : 'Play', face = picture(playing ? 'pause' : 'play');
      const top = `${strip}<div class="music"><div class="head">${this.art()}<div class="titles"><strong class="roll"><span>${plain(track.title)}</span></strong><span class="soft">${plain(kind !== 'sound' ? track.artist : playing ? 'Playing sound' : 'Paused')}</span></div>${this.bars(true)}</div>`;
      if (kind === 'sound') return `${top}<div class="ways"><button type="button" data-do="toggle">${face}${words}</button><button type="button" data-do="source">Open ${plain(track.title)}</button></div></div>`;
      const key = (what, label, icon = what, more = '') => `<button type="button" data-do="${what}" aria-label="${label}"${more}>${picture(icon)}</button>`, big = key('toggle', words, playing ? 'pause' : 'play', ' class="big"');
      const way = (what, label, on, icon) => key(what, label, icon, ` class="way" aria-pressed="${on}"`);
      const keys = kind ? key('rewind', '10 seconds back') + big + key('ahead', '10 seconds forward')
        : way('shuffle', 'Shuffle', this.shuffle) + key('previous', 'Previous') + big + key('next', 'Next') + way('repeat', { off: 'Repeat', all: 'Repeat, all songs', one: 'Repeat, one song' }[this.repeat], this.repeat !== 'off', this.repeat === 'one' ? 'once' : 'repeat');
      // As wide as the times will ever be, so that the bar keeps its length.
      const time = (live, sign = '') => `<span class="soft" data-live="${live}" style="width:calc(${Math.ceil(wide(sign + clock(length).replace(/\d/g, '0'), 12, 500) + 1)} * var(--u))"></span>`;
      return `${top}<div class="line">${time('heard')}<span class="seek" role="slider" tabindex="0" aria-label="Position" aria-valuemin="0" aria-valuemax="${length}"><span class="track"><i data-live="track"></i></span></span>${time('rest', '-')}</div><div class="keys${kind ? ' tens' : ''}">${keys}</div></div>`;
    }
    if (this.page === 'setup') {
      return `${strip}<div class="setup" role="group" aria-label="Set up Eiland">${CHOICES.map(([id, icon, title, line]) => `<button type="button" role="switch" data-do="choose" data-id="${id}" aria-checked="${this[id]}">${picture(icon)}<span><b>${title}</b><small>${line}</small></span><i></i></button>`).join('')}<div class="later"><span>Right-click the island to change this later.</span><button type="button" class="ready" data-do="close">Done</button></div></div>`;
    }
    if (this.page === 'timer') {
      return `${strip}<div class="count"><button type="button" class="round amber" data-do="hold" aria-label="${this.timer.left == null ? 'Pause' : 'Resume'}">${picture(this.timer.left == null ? 'pause' : 'play')}</button><button type="button" class="round" data-do="cancel" aria-label="Cancel timer">${picture('close')}</button><span class="digits"><small>${plain(this.timer.name)}</small><span data-live="words"></span></span></div>`;
    }
    if (this.page === 'home') {
      const more = this.timer ? '+' : '';
      return `${strip}<div class="home"><div class="minutes${more && ' more'}"><span class="slide" role="slider" tabindex="0" aria-label="${more ? 'Time to add' : 'Length of the timer'}" aria-valuemin="1" aria-valuemax="${MOST}" aria-valuenow="10" aria-valuetext="10 minutes"><i></i><b></b><b></b></span>${MINUTES.map(m => `<button type="button" data-do="minutes" data-minutes="${m}" aria-label="${more ? `${m} more minutes` : `${m} minute timer`}"><b>${more}${m}</b><small>min</small></button>`).join('')}</div>
        <div class="foot"><span>Battery 62%</span><span>${picture('buds')}84% AirPods Pro</span><em class="hint" aria-hidden="true"></em></div></div>`;
    }
    if (this.page === 'calendar') return `${strip}<div class="agenda"><div class="month">${this.monthView()}</div><div class="day">${this.dayView()}</div></div>`;
    if (this.page === 'house') return `${strip}${this.house.view()}`;
    if (this.page === 'drop') {
      const { ways, title } = this.file;
      return `<div class="targets">${[['send', 'waves', 'AirDrop'], ['smaller', 'shrink', 'Make Smaller'], ['convert', 'convert', ways.convert?.label]].filter(([how]) => ways[how]).map(([how, icon, label]) => `<button type="button" data-do="handle" data-how="${how}" aria-label="${plain(title)}: ${label}">${picture(icon)}<span>${label}</span></button>`).join('')}</div>`;
    }
    const task = this.tasks[this.page], bar = task.progress == null ? '' : `<div class="meter" style="--tint:${task.color}"><i data-live="bar"></i></div>`, title = plain(task.title);
    const button = task.call ? this.joinButton(task.title, task.call)
      : task.attached ? `<button type="button" class="round" style="background:${task.color};color:${task.dark ? '#000' : '#fff'}" data-do="source" aria-label="Open ${title}">${picture('arrow')}</button>`
      : `<button type="button" class="round" data-do="end" aria-label="${this.page === 'files' ? 'Cancel' : 'End'} ${title}">${picture('close')}</button>`;
    const badge = task.app ? this.mark(task) : `<span class="badge" style="color:${task.dark ? '#000' : '#fff'}">${picture(task.icon)}</span>`;
    return `${strip}<div class="task" style="--tint:${task.color}">${badge}<div class="titles">${task.detail ? `<span class="soft">${plain(task.detail)}</span>` : ''}<strong class="roll"><span>${title}</span></strong></div><b data-live="words"></b>${button}</div>${bar}`;
  }
  joinButton(title, app) { return `<button type="button" class="round green" data-do="join" data-app="${plain(app)}" aria-label="Join ${plain(title)} with ${plain(app)}">${picture('camera')}</button>`; }

  // The calendar

  /// The month on the left, which is another one after a click on an arrow.
  grid() {
    const at = this.month ?? new Date(), start = new Date(at.getFullYear(), at.getMonth(), 1), first = (start.getDay() + 7 - FIRST) % 7;
    const days = new Date(at.getFullYear(), at.getMonth() + 1, 0).getDate();
    return { start, first, days, weeks: Math.ceil((first + days) / 7) };
  }
  monthView() {
    const { start, first, days, weeks } = this.grid(), here = sameMonth(start, this.day), today = new Date(), cells = [];
    for (let k = 0; k < days; k++) {
      const date = dayAfter(start, k), kind = [same(date, today) && 'today', same(date, this.day) && 'chosen', planned(date).length && 'busy', date.getDay() % 6 || 'free'].filter(one => typeof one === 'string').join(' ');
      cells.push(`<i class="${kind}"${k ? '' : ` style="grid-column:${first + 1}"`}>${k + 1}</i>`);
    }
    const letters = [...'SMTWTFS'].map((_, k, all) => `<em>${all[(k + FIRST) % 7]}</em>`).join('');
    const name = spell(start, start.getFullYear() === today.getFullYear() ? { month: 'long' } : { month: touch.matches ? 'short' : 'long', year: 'numeric' });
    return `<div class="top"><button type="button" class="name" data-do="today"${this.month ? ' aria-label="Back to Today"' : ' disabled'}>${name}</button><button type="button" data-do="earlier" aria-label="Previous Month">${picture('back')}</button><button type="button" data-do="later" aria-label="Next Month">${picture('forth')}</button></div>
      <span class="days" style="--weeks:${weeks}" role="slider" tabindex="0" aria-label="Day in ${name}" aria-valuemin="1" aria-valuemax="${days}" aria-valuenow="${here ? this.day.getDate() : 1}" aria-valuetext="${here ? plain(this.dayWords()) : 'No day chosen'}">${letters}${cells.join('')}</span>`;
  }
  dayView() {
    const { start } = this.grid(), today = same(this.day, new Date()), { whole, timed, more } = dayPlan(this.day);
    // Beside another month the number alone would say the wrong thing.
    const title = today ? 'Today' : sameMonth(start, this.day) ? `${spell(this.day, { weekday: 'long' })} ${this.day.getDate()}` : spell(this.day, { weekday: 'short', month: 'long', day: 'numeric' });
    return `<div class="top"><strong>${title}</strong>${more ? `<small>${more} more</small>` : ''}</div>`
      + whole.map(([, , name, color]) => `<span class="whole" style="--tint:${color}">${plain(name)}</span>`).join('')
      + timed.map(([from, to, name, color, call]) => `<span class="event" style="--tint:${color}"><span><b>${plain(name)}</b><small>${hour(from)} – ${hour(to)}</small></span>${call && today ? this.joinButton(name, call) : ''}</span>`).join('')
      + (whole.length + timed.length ? '' : `<span class="soft">No events${today ? ' today' : ''}</span>`);
  }
  dayWords() {
    const { whole, timed, more } = dayPlan(this.day);
    const list = [...whole.map(event => `${event[2]}, all day`), ...timed.map(([from, to, name]) => `${name}, ${hour(from)} to ${hour(to)}`), more && `${more} more`].filter(Boolean);
    return `${spell(this.day, { weekday: 'long', month: 'long', day: 'numeric' })}. ${list.join('. ') || 'No events'}`;
  }
  /// Another day in the month that shows. The month stays where it is, only the day beside it changes.
  pick(number) {
    const { start, days } = this.grid(), day = dayAfter(start, Math.min(days, Math.max(1, number)) - 1);
    if (same(day, this.day)) return;
    this.day = day;
    const month = this.view.querySelector('.days');
    month.querySelectorAll('i').forEach((cell, k) => cell.classList.toggle('chosen', k + 1 === day.getDate()));
    month.setAttribute('aria-valuenow', day.getDate()); month.setAttribute('aria-valuetext', this.dayWords());
    this.view.querySelector('.day').innerHTML = this.dayView();
  }
  /// Another month, or back to today. The day that was chosen stays beside it.
  turn(by) {
    const { start } = this.grid(), next = new Date(start.getFullYear(), start.getMonth() + by, 1);
    this.month = by && !sameMonth(next, new Date()) ? next : null;
    if (!by) this.day = midnight();
    this.view.querySelector('.month').innerHTML = this.monthView();
    this.view.querySelector('.day').innerHTML = this.dayView();
  }
  /// The day nearest to the pointer, so that a finger does not have to be as small as a date.
  pickAt(event) {
    const cells = [...this.view.querySelectorAll('.days i')], far = cells.map(cell => { const box = cell.getBoundingClientRect(); return Math.hypot(event.clientX - box.x - box.width / 2, event.clientY - box.y - box.height / 2); });
    this.pick(far.indexOf(Math.min(...far)) + 1);
  }

  // The minutes

  /// - Parameter x: from 0 at one minute to 1 at three hours.
  /// - Parameter how: what letting go does now, or how to go on with the keyboard.
  slideTo(x, minutes = minutesAt(x), how = this.timer ? 'Release to add' : 'Release to start') {
    const row = this.view.querySelector('.minutes'), slide = row?.querySelector('.slide');
    if (!slide) return;
    this.aimed = minutes;
    row.parentElement.classList.add('sliding');
    slide.style.setProperty('--x', Math.min(1, Math.max(0, x)));
    const hours = Math.floor(minutes / 60), rest = minutes % 60, more = this.timer ? '+' : '';
    // An hour is what the button calls 60 minutes.
    const time = minutes > 60 ? `${more}${hours}<small>h</small>${rest ? `<span>${rest}</span><small>min</small>` : ''}` : `${more}${minutes}<small>min</small>`;
    // Once in orange, and once more in black as far as the orange reaches.
    for (const words of slide.querySelectorAll('b')) if (words.innerHTML !== time) words.innerHTML = time;
    const hint = this.view.querySelector('.hint');
    if (hint.textContent !== how) hint.textContent = how;
    slide.setAttribute('aria-valuenow', minutes); slide.setAttribute('aria-valuetext', inWords(minutes));
  }
  rest() { this.view.querySelector('.home')?.classList.remove('sliding', 'outside'); }
  /// Shows once by itself that there is more between the numbers.
  glide(from, to) {
    const begin = performance.now(), a = place(from), b = place(to);
    const step = time => {
      if (this.touched || this.page !== 'home') return this.touched || this.rest();
      const t = Math.min(1, Math.max(0, (time - begin) / 1500)), x = a + (b - a) * t * t * (3 - 2 * t);
      this.slideTo(x);
      if (t < 1) requestAnimationFrame(step); else setTimeout(() => { if (!this.touched) this.rest(); }, still.matches ? 2600 : 1100);
    };
    if (!still.matches) requestAnimationFrame(step);
  }

  alertView() {
    const { icon, color = '#fff', title, detail = '', battery, plug, value, good, buttons, join, song, picture: index } = this.alert;
    const words = text => `<strong class="roll"><span>${plain(text)}</span></strong>`, soft = text => text ? `<span class="soft">${plain(text)}</span>` : '';
    if (song) return `<div class="news song">${cover(index)}<div class="titles">${words(song.title)}${soft(song.artist)}</div>${this.bars(true)}</div>`;
    const right = battery != null ? `<i class="turn green"><svg viewBox="0 0 36 36"><circle cx="18" cy="18" r="16.5"/><circle class="part" style="stroke-dasharray:${battery} 100" cx="18" cy="18" r="16.5" pathLength="100"/></svg><b>${battery}</b></i>`
      : plug != null ? `<i class="cell"><i style="width:${plug}%"></i></i>`
      : value ? `<b class="value" style="color:${color}">${plain(value)}</b>`
      : buttons ? `<button type="button" class="round amber small" data-do="go" aria-label="${plain(buttons)}">${picture(buttons === 'Again' ? 'again' : 'play')}</button><button type="button" class="round small" data-do="dismiss" aria-label="Stop">${picture('close')}</button>`
      : join ? this.joinButton(title, join)
      : good ? `<span class="good">${picture('check')}</span>` : '';
    return `<div class="news"><span class="sign" style="color:${color}">${picture(icon)}</span><div class="titles">${soft(detail)}${words(title)}</div>${right}</div>`;
  }

  levelView() {
    return `<div class="level">${picture('loud')}<span class="track"><i></i></span></div>`;
  }
  /// The end of the bar gives way to whoever presses on, and what gets longer gets a little thinner.
  drawLevel() {
    const track = this.view.querySelector('.level .track'), { place, give } = this.glide;
    if (!track) return;
    track.firstChild.style.width = `${place * 100}%`;
    track.style.transform = give ? `scale(${1 + give}, ${1 - give * 4})` : '';
    this.view.querySelectorAll('.wave').forEach((wave, k) => { wave.style.opacity = place * 3 > k ? 1 : 0.35; });
  }

  bars(large = false) { return `<span class="bars${large ? ' large' : ''}" data-live="bars" style="color:${this.track.tint};--at:${-(this.heard() % LOOP).toFixed(2)}s"><i></i><i></i><i></i><i></i><i></i><i></i></span>`; }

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
    if (this.playing && this.film && this.heard() >= this.track.length) { this.playing = false; this.position = 0; this.key = null; return this.render(); }
    if (this.playing && this.heard() >= this.track.length) {
      // At the end of the list the music only goes on when it was asked to.
      if (this.repeat === 'one') { this.position = 0; this.since = now(); }
      else { const ends = this.repeat === 'off' && !this.shuffle && this.song === SONGS.length - 1; this.skip(1); if (ends) { this.playing = false; this.position = 0; } }
      if (this.newSongs && this.playing && this.repeat !== 'one' && !this.page && !this.alert) return this.card();
      if (/music/.test(this.key)) { this.key = null; return this.render(); }
    }
    const id = this.page && this.page in { ...this.tasks, music: 1, timer: 1 } ? this.page : this.order[0];
    for (const part of this.mask.querySelectorAll('.view:not(.out) [data-live]')) {
      const task = this.tasks[id], song = this.track, heard = this.heard();
      const text = value => { if (part.textContent !== value) part.textContent = value; };
      switch (part.dataset.live) {
        case 'words': text(this.words(id) ?? (task?.progress != null ? `${Math.round(task.progress * 100)}%` : task?.attached ? clock(now() - task.started) : '')); part.classList.toggle('hour', id === 'timer' && this.left() >= 3600); part.hidden = !part.textContent; break;
        case 'heard': text(clock(heard)); break;
        case 'rest': text(`-${clock(song.length - Math.round(heard))}`); break;
        case 'track': {
          part.style.width = `${heard / song.length * 100}%`;
          const seek = part.closest('.seek');
          seek.setAttribute('aria-valuenow', Math.round(heard)); seek.setAttribute('aria-valuetext', `${clock(heard)} of ${clock(song.length)}`);
          break;
        }
        case 'bar': part.style.width = `${Math.max(2, (task?.progress ?? 0) * 100)}%`; break;
        case 'ring': part.style.strokeDasharray = `${task?.progress == null ? 28 : task.progress * 100} 100`; part.closest('.turn').classList.toggle('spin', task?.progress == null); break;
        case 'bars': part.classList.toggle('play', this.playing); part.classList.toggle('live', this.follows); break;
      }
    }
    for (const [other, circle] of this.circles) {
      const small = circle.element.querySelector('b');
      if (small && this.timer && other === 'timer') { const left = this.left(); small.textContent = left >= 60 ? Math.ceil(left / 60) : left; circle.element.querySelector('.part').style.strokeDasharray = `${left / this.timer.total * 100} 100`; }
      const part = circle.element.querySelector('.part');
      if (part && this.tasks[other]) part.style.strokeDasharray = `${(this.tasks[other].progress ?? 0.28) * 100} 100`;
    }
    // A clock that gets longer needs more room.
    const wants = this.words(this.order[0])?.length;
    if (wants !== this.wanted) { this.wanted = wants; if (this.key?.startsWith('row')) { this.aim(this.geometry()); still.matches ? this.jump() : (moving.add(this), ask()); } }
    this.wind();
  }

  rang() {
    const { name, total, round } = this.timer;
    this.timer = null; this.order = this.order.filter(id => id !== 'timer');
    if (this.page === 'timer') this.page = null;
    if (name === 'Focus') this.show({ icon: 'cup', color: 'var(--orange)', title: 'Time for a Break', detail: `Round ${round} of 4 done`, buttons: 'Start Break', next: ['Break', round < 4 ? 300 : 900, round] }, 20);
    else if (name === 'Break') this.show({ icon: 'target', color: 'var(--orange)', title: 'Back to Work', detail: 'Your break is over', buttons: 'Start Focus', next: ['Focus', 1500, round < 4 ? round + 1 : 1] }, 20);
    else this.show({ icon: 'timer', color: 'var(--orange)', title: 'Timer Done', detail: clock(total), buttons: 'Again', next: ['Timer', total] }, 20);
  }

  // Circles beside the island

  placeCircles(g) {
    const m = this.metrics, size = m.floating ? m.height : m.height - 4, shown = g.open || m.below ? [] : this.order.slice(1, this.small ? 2 : 3);
    shown.forEach((id, index) => {
      const x = g.right + 8 + index * (size + 8) + size / 2, y = m.top + m.height / 2;
      let circle = this.circles.get(id);
      if (!circle || circle.leaving) {
        circle?.element.remove();
        const element = document.createElement('button'), task = this.tasks[id];
        element.type = 'button'; element.className = 'circle'; element.dataset.do = 'page'; element.dataset.id = id;
        element.setAttribute('aria-label', this.name(id));
        element.innerHTML = id === 'music' ? this.art() : `<i class="turn" style="color:${id === 'timer' ? 'var(--orange)' : task.color}"><svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="10.5"/><circle class="part" cx="12" cy="12" r="10.5" pathLength="100"/></svg>${id === 'timer' ? '<b></b>' : picture(task.small ?? task.icon)}</i>`;
        if (task?.app) element.innerHTML = this.mark(task);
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
    if (this.alert?.level && !this.glide.rests) { this.glide.step(dt); this.drawLevel(); busy = true; }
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
    if (this.glass) {
      this.shine.setAttribute('d', outline(g, this.u, HALF));
      Object.assign(this.frost.style, { left: `${g.left * this.u}px`, top: `${g.y * this.u}px`, width: `${(g.right - g.left) * this.u}px`, height: `${g.h * this.u}px`, borderRadius: `${g.corner * this.u}px` });
    }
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
      this.byKey = byKey;
      this.clicked = true;
      this.listeners.forEach(call => call());
      if (button === this.handle) this.alert ? this.answer() : this.open();
      else this.do(button.dataset.do, button.dataset);
      this.clicked = false;
      // A page that changed took the button with it. The keyboard goes on where it was.
      if (byKey && !menu && this.lost()) (file?.element ?? this.view.querySelector(`[data-do="${button.dataset.do}"]`) ?? this.view.querySelector(MAIN) ?? this.handle).focus();
    });
    host.addEventListener('contextmenu', event => {
      event.preventDefault();
      this.listeners.forEach(call => call());
      this.touched = true;
      options(this, event.clientX, event.clientY);
    });
    // The bar of the song: click or drag to jump, or use the arrows.
    const jump = event => {
      const box = this.dragging.getBoundingClientRect();
      this.seek((event.clientX - box.left) / box.width * this.track.length);
    };
    // The row of minutes: press, go sideways, and it is a slider. Letting go starts the timer, except above or below the island.
    let from = null;
    const row = () => this.view.querySelector('.minutes');
    const aim = event => {
      const box = row().querySelector('.slide').getBoundingClientRect(), { u } = this, g = this.geometry();
      const down = (event.clientY - host.getBoundingClientRect().top) / u, inside = down >= (g.floating ? g.y : this.metrics.below ? 0 : 12) && down <= g.y + g.h;
      this.slideTo((event.clientX - box.x - 26 * u) / (box.width - 52 * u), undefined, inside ? undefined : 'Release to cancel');
      row().parentElement.classList.toggle('outside', !inside);
      return inside;
    };
    /// The click that follows is not one on a number.
    const stop = () => { from = null; if (!this.sliding) return false; this.sliding = false; this.slid = true; setTimeout(() => { this.slid = false; }, 0); return true; };
    host.addEventListener('pointerdown', event => {
      if (!event.target.closest('.minutes') || event.button) return;
      from = event;
      this.listeners.forEach(call => call());
      this.touched = true;
      this.rest();
    });
    host.addEventListener('pointermove', event => {
      if (!from || event.pointerId !== from.pointerId || !row()) return;
      const across = Math.abs(event.clientX - from.clientX), down = Math.abs(event.clientY - from.clientY);
      if (!this.sliding && (across < 6 || across <= down)) return;
      if (!host.hasPointerCapture(event.pointerId)) host.setPointerCapture(event.pointerId);
      this.sliding = true;
      aim(event);
    });
    host.addEventListener('pointerup', event => {
      if (!from || event.pointerId !== from.pointerId) return;
      const inside = this.sliding && row() && aim(event);
      if (stop() && row()) inside ? this.do('minutes', { minutes: this.aimed }) : this.rest();
    });
    host.addEventListener('pointercancel', () => { if (stop()) this.rest(); });
    // Escape while the button of the mouse is still down.
    addEventListener('keydown', event => { if (event.key === 'Escape' && this.sliding) { event.stopPropagation(); from = null; this.sliding = false; this.slid = true; addEventListener('pointerup', () => setTimeout(() => { this.slid = false; }, 0), { once: true }); this.rest(); } }, true);
    host.addEventListener('focusin', event => { if (event.target.matches('.slide:focus-visible')) { this.touched = true; this.slideTo(place(10), 10, KEYS); } });
    host.addEventListener('focusout', event => { if (event.target.matches('.slide') && !this.sliding) event.target.closest('.home').classList.remove('sliding'); });
    // The month: the nearest day counts.
    let turning = false;
    host.addEventListener('pointerdown', event => {
      if (!event.target.closest('.days') || event.button) return;
      turning = true;
      this.listeners.forEach(call => call());
      this.touched = true;
      this.pickAt(event);
    });
    host.addEventListener('pointermove', event => { if (turning && event.target.closest('.days')) this.pickAt(event); });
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
      if (step) { event.preventDefault(); event.stopPropagation(); this.touched = true; return this.seek(this.heard() + step * (this.film ? 2 : 1)); }
      const other = this.arrows(event);
      if (other) { event.preventDefault(); event.stopPropagation(); this.listeners.forEach(call => call()); this.touched = true; return other(); }
      if (event.key !== 'Escape' || (!this.page && !this.alert)) return;
      event.stopPropagation();
      const back = this.file?.element;
      this.dismiss(); this.close(); (back ?? this.handle).focus();
    });
    document.addEventListener('pointerdown', event => { if (this.page && this.touched && !host.contains(event.target) && !event.target.closest('.menu')) this.close(); });
  }
  /// What a key does on the minutes and in the month.
  arrows({ key, target }) {
    const slides = this.house?.arrow({ key, target });
    if (slides) return slides;
    if (target.closest('.slide')) {
      const up = STOPS.find(stop => stop > this.aimed) ?? MOST, down = STOPS.findLast(stop => stop < this.aimed) ?? 1;
      const to = { ArrowRight: up, ArrowUp: up, ArrowLeft: down, ArrowDown: down, Home: 1, End: MOST }[key];
      if (to != null) return () => this.slideTo(place(to), to, KEYS);
      if (key === 'Enter' || key === ' ') return () => { this.do('minutes', { minutes: this.aimed }); this.view.querySelector(MAIN)?.focus(); };
    }
    if (target.closest('.days')) {
      const step = { ArrowRight: 1, ArrowLeft: -1, ArrowDown: 7, ArrowUp: -7 }[key], { start, days } = this.grid(), here = sameMonth(start, this.day), number = here ? this.day.getDate() + step : 1;
      if (step) return () => { if (number >= 1 && number <= days) this.pick(number); };
      if (key === 'Home' || key === 'End') return () => this.pick(key === 'Home' ? 1 : 31);
    }
  }
  hover(inside) {
    this.hovering = inside;
    clearTimeout(this.leaving); clearTimeout(this.pointing);
    // The round buttons show under the pointer. A loose one is a step away from the island.
    if (inside) this.host.classList.add('pointed'); else this.pointing = setTimeout(() => this.host.classList.remove('pointed'), 350);
    // The choices are there to read, so these stay until someone is done with them.
    if (!inside && this.page && this.page !== 'setup' && this.touched && !menu && !this.house?.sliding) this.leaving = setTimeout(() => this.close(), 900);
    this.nudge();
  }
  seek(position) { this.position = Math.min(this.track.length - 1, Math.max(0, position)); this.since = now(); this.tick(); }
  nudge() { this.hoverMoved = true; this.aim(this.geometry()); this.hoverMoved = false; still.matches ? this.jump() : (moving.add(this), ask()); }

  do(what, data) {
    this.touched = true;
    const again = () => { this.key = null; this.render(); };
    switch (what) {
      case 'page': return this.open(data.id);
      case 'toggle': this.position = this.heard(); this.since = now(); this.playing = !this.playing; return again();
      case 'rewind': case 'ahead': return this.seek(this.heard() + (what === 'ahead' ? 10 : -10));
      // The switch itself moves, and the rest of the page keeps still.
      case 'choose': this[data.id] = !this[data.id]; this.view.querySelector(`[data-id=${data.id}]`).setAttribute('aria-checked', this[data.id]); return;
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
      case 'house': return this.house.do(data);
      case 'options': {
        const button = this.host.querySelector('[data-do=options]'), box = button.getBoundingClientRect();
        return options(this, box.x, box.bottom + 4, button, this.byKey);
      }
      // In the app this opens the call in its own app, and what comes next in the calendar makes way. The call then shows by itself.
      case 'join': {
        this.dismiss();
        this.end('event');
        this.close();
        clearTimeout(this.calling);
        this.calling = setTimeout(() => { this.task('call', { title: data.app, detail: 'In a call', app: data.app.toLowerCase(), color: 'var(--green)', counts: true, attached: true, started: now() }); if (!this.page) this.first('call'); }, 900);
        return;
      }
      case 'earlier': return this.turn(-1);
      case 'later': return this.turn(1);
      case 'today': return this.turn(0);
      case 'hold': { const t = this.timer; if (t.left == null) t.left = this.left(); else { t.end = now() + t.left; t.left = null; } return again(); }
      case 'cancel': return this.end('timer');
      case 'end': return this.end(this.page);
      // In the app this brings the other app forward. What it shows goes on.
      case 'source': case 'close': return this.close();
      case 'dismiss': return this.dismiss();
      case 'go': { const [name, seconds, round] = this.alert.next; this.dismiss(); return this.start(seconds, name, round); }
      case 'minutes': {
        const more = Number(data.minutes) * 60;
        if (this.timer) { if (this.timer.left == null) this.timer.end += more; else this.timer.left += more; this.timer.total += more; this.open('timer'); } else { this.start(more); this.open('timer'); }
      }
    }
  }
}

// MARK: Menu

let menu = null;
/// The menu of the app, with what is new in it and works here too. The rest is in the app itself.
function options(island, x, y, button, byKey) {
  menu?.close();
  const { song } = island, liked = island.favorites.has(song), before = document.activeElement, sings = island.order.includes('music') && !island.film;
  const items = [
    sings && [liked ? 'Remove from Favorites' : 'Add to Favorites', null, () => { liked ? island.favorites.delete(song) : island.favorites.add(song); }],
    ['Show New Songs', island.newSongs, () => island.setNewSongs(!island.newSongs)],
    ['Keep It Small', island.small, () => { island.setSmall(!island.small); island.close(); }],
    island.sets && ['Set Up…', null, () => { island.touched = true; island.open('setup'); }],
  ].filter(Boolean);
  const box = document.createElement('div');
  box.className = 'menu';
  box.innerHTML = `<div role="menu" aria-label="Options" tabindex="-1">${items.map(([name, on], k) => `${k === 1 && sings ? '<hr>' : ''}<button type="button" ${on == null ? 'role="menuitem"' : `role="menuitemcheckbox" aria-checked="${on}"`} tabindex="-1">${name}</button>`).join('')}</div><p>And more in the app.</p>`;
  (document.fullscreenElement ?? document.body).append(box);
  box.style.left = `${Math.max(8, Math.min(x, innerWidth - box.offsetWidth - 8))}px`;
  box.style.top = `${Math.max(8, Math.min(y, innerHeight - box.offsetHeight - 8))}px`;
  button?.setAttribute('aria-expanded', 'true');
  const buttons = [...box.querySelectorAll('button')];
  const close = () => {
    if (menu?.box !== box) return;
    menu = null;
    box.remove(); button?.removeAttribute('aria-expanded');
    for (const [name, call] of away) removeEventListener(name, call, true);
    if (before?.isConnected) before.focus({ preventScroll: true });
    if (!island.hovering) island.hover(false);
  };
  // Only of the page itself: what loses the keyboard inside the menu says so here too.
  const gone = event => { if (event.target === window || event.target === document) close(); };
  const away = [['scroll', gone], ['resize', gone], ['blur', gone], ['pointerdown', event => { if (!box.contains(event.target)) close(); }], ['keydown', event => {
    const at = buttons.indexOf(document.activeElement), to = { ArrowDown: at + 1, ArrowUp: at < 0 ? -1 : at - 1, Home: 0, End: -1 }[event.key];
    if (to != null) buttons.at(to % buttons.length).focus();
    else if (event.key === 'Escape' || event.key === 'Tab') close();
    else return;
    event.preventDefault(); event.stopPropagation();
  }]];
  for (const [name, call] of away) addEventListener(name, call, true);
  buttons.forEach((one, k) => one.addEventListener('click', () => { close(); items[k][2](); island.onChange?.(); if (island.lost()) island.handle.focus({ preventScroll: true }); }));
  menu = { box, close };
  // Whoever came with the keyboard goes on with it.
  (byKey ? buttons[0] : box.firstChild).focus({ preventScroll: true });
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
