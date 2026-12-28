// The home in the island, built again for the web: see Views/HousePage.swift, Views/HouseControls.swift and
// House/DemoHouse.swift of the app. The same tiles, words and colours, and the same made-up house.
import { picture } from './island.js';

const LAMP = '#ffb81a', AIR = '#33b8e6', BLIND = '#40a6f2', DOOR = '#1abfb8', PLUG = '#33c759', SOUND = '#7373f2';
const HEAT = { off: ['Off', '#8c8c8c'], heat: ['Heat', '#ff851a'], cool: ['Cool', '#33adff'], auto: ['Auto', '#40c780'] };
/// Light as it looks in a room, from warm to cold, and eight colours by their hue.
const WHITES = [['#ffbf73', 2200], ['#ffdba6', 2900], ['#fff2de', 3600], ['#f5f9fd', 4300], ['#dbe9ff', 5000]];
const COLORS = [[2, 'Red'], [24, 'Orange'], [48, 'Yellow'], [125, 'Green'], [185, 'Turquoise'], [228, 'Blue'], [272, 'Purple'], [325, 'Pink']];
const hue = (degrees, full = 86) => {
  const part = shift => { const k = (shift + degrees / 60) % 6; return Math.round(255 * (1 - full / 100 * Math.max(0, Math.min(k, 4 - k, 1)))); };
  return `rgb(${part(5)} ${part(3)} ${part(1)})`;
};
const ROOMS = { all: 'Home', living: 'Living Room', kitchen: 'Kitchen', bedroom: 'Bedroom', hall: 'Hall', garden: 'Garden' };
const SCENES = [['morning', 'Good Morning', 'sunrise'], ['movie', 'Movie Night', 'popcorn'], ['night', 'Good Night', 'moon']];
const SONGS = ['Sunrise', 'Rain on the Roof', 'Last Train Home'];
const TILE = 52, GAP = 8, TITLE = 25, BETWEEN = 13;

function made() {
  const light = (id, name, room, level, on, icon, more = {}) => ({ id, name, room, kind: 'light', role: 'Brightness', level, on, icon, tint: LAMP, light: WHITES[1][0], whites: true, ...more });
  return [
    light('floor', 'Floor Lamp', 'living', 45, true, 'floorlamp', { colors: true }),
    light('strip', 'LED Strip', 'living', 60, true, 'strip', { colors: true, tint: hue(280, 75), light: hue(280, 75) }),
    light('pendant', 'Pendant', 'living', 80, true, 'pendant'),
    { id: 'fan', name: 'Fan', room: 'living', kind: 'fan', role: 'Speed', level: 50, step: 25, on: true, icon: 'fan', tint: AIR, swings: true },
    { id: 'heating', name: 'Heating', room: 'living', kind: 'heating', mode: 'heat', target: 21, now: 19.5 },
    { id: 'curtains', name: 'Curtains', room: 'living', kind: 'blind', role: 'Position', level: 100, icon: 'curtains', tint: BLIND },
    { id: 'speaker', name: 'Speaker', room: 'living', kind: 'speaker', role: 'Volume', level: 35, on: true, song: 0, icon: 'hifi', tint: SOUND },
    { id: 'tv', name: 'TV', room: 'living', kind: 'switch', on: false, icon: 'tv', tint: SOUND },
    light('spots', 'Spots', 'kitchen', 100, true, 'spot'),
    light('table', 'Table', 'kitchen', 70, false, 'pendant'),
    { id: 'coffee', name: 'Coffee', room: 'kitchen', kind: 'switch', on: true, icon: 'plug', tint: PLUG },
    { id: 'leak', name: 'Leak Sensor', room: 'kitchen', kind: 'sensor', reads: 'Dry', icon: 'drop' },
    light('bedside', 'Bedside Lamp', 'bedroom', 30, false, 'tablelamp', { colors: true }),
    { id: 'blind', name: 'Blind', room: 'bedroom', kind: 'blind', role: 'Position', level: 40, icon: 'blinds', tint: BLIND },
    { id: 'air', name: 'Air Purifier', room: 'bedroom', kind: 'fan', role: 'Speed', level: 33, on: true, icon: 'purifier', tint: AIR },
    { id: 'warmth', name: 'Temperature', room: 'bedroom', kind: 'sensor', reads: '18.2°', icon: 'thermometer' },
    { id: 'door', name: 'Front Door', room: 'hall', kind: 'lock', on: false, tint: DOOR },
    light('hall', 'Hall Light', 'hall', 55, false, 'bulb'),
    { id: 'garage', name: 'Garage', room: 'garden', kind: 'garage', level: 0, tint: DOOR },
    light('garden', 'Garden Lights', 'garden', 65, false, 'bulb', { colors: true }),
  ];
}

export class House {
  /// - Parameter island: the one that shows it.
  constructor(island) {
    Object.assign(this, { island, devices: made(), tab: 'all', opened: null, question: null, sliding: null, scene: null, starred: new Set(), moving: {} });
    this.listen(island.host);
  }
  /// For whoever wants to know that something changed, such as the room around it.
  onChange() {}

  find(id) { return this.devices.find(device => device.id === id); }

  // How it is

  active(d) {
    switch (d.kind) {
      case 'heating': return d.mode !== 'off';
      case 'blind': case 'garage': return d.level > 0;
      case 'sensor': return false;
      default: return d.on;
    }
  }
  status(d) {
    const way = d.way ? { 1: 'Opening…', '-1': 'Closing…' }[d.way] : null;
    switch (d.kind) {
      case 'sensor': return d.reads;
      case 'lock': return d.on ? 'Unlocked' : 'Locked';
      case 'garage': return way ?? (d.level ? 'Open' : 'Closed');
      case 'blind': return way ?? (d.level > 98 ? 'Open' : d.level ? `${d.level}% Open` : 'Closed');
      case 'heating': return d.mode === 'off' ? 'Off' : d.mode !== 'cool' && d.now < d.target ? `Heating to ${d.target}°` : d.mode !== 'heat' && d.now > d.target ? `Cooling to ${d.target}°` : `Set to ${d.target}°`;
      case 'speaker': return d.on ? SONGS[d.song] : 'Paused';
      case 'switch': return d.on ? 'On' : 'Off';
      default: return d.on ? `${d.level}%` : 'Off';
    }
  }
  tint(d) {
    if (d.kind !== 'heating') return d.tint;
    return d.mode !== 'cool' && d.mode !== 'off' && d.now < d.target ? HEAT.heat[1] : d.mode !== 'heat' && d.mode !== 'off' && d.now > d.target ? HEAT.cool[1] : HEAT[d.mode][1];
  }
  sign(d) {
    if (d.kind === 'heating') return `<b>${Math.round(d.now)}°</b>`;
    if (d.kind === 'lock') return picture(d.on ? 'unlocked' : 'locked');
    if (d.kind === 'garage') return picture(d.level ? 'garageOpen' : 'garage');
    return picture((d.icon === 'curtains' || d.icon === 'blinds') && !d.level ? `${d.icon}Closed` : d.icon);
  }
  slides(d) { return !!d.role; }
  /// From 0 at one end of the slider to 1 at the other.
  share(d) { return d.kind === 'heating' ? (d.target - 5) / 25 : this.active(d) || d.kind === 'speaker' ? d.level / 100 : 0; }

  // What someone does with it

  press(d) {
    switch (d.kind) {
      case 'sensor': return;
      case 'heating': d.mode = d.mode === 'off' ? 'heat' : 'off'; break;
      case 'blind': return this.move(d, d.level ? 0 : 100);
      // Not by accident: these ask first, but only on their way open.
      case 'lock': if (!d.on) return this.ask(d, `Unlock ${d.name}?`, 'Unlock'); d.on = false; break;
      case 'garage': return d.level ? this.move(d, 0) : this.ask(d, `Open ${d.name}?`, 'Open');
      default: d.on = !d.on; if (d.on && !d.level && d.role) d.level = d.step ?? 100;
    }
    this.changed();
  }
  ask(device, text, yes) { this.question = { device, text, yes }; this.header(); }
  answer(yes) {
    const { device } = this.question;
    this.question = null;
    if (yes) { if (device.kind === 'lock') device.on = true; else this.move(device, 100); }
    this.header(); this.changed();
  }
  slide(d, share) {
    const part = Math.min(1, Math.max(0, share));
    if (d.kind === 'heating') { d.target = 5 + Math.round(part * 50) / 2; if (d.mode === 'off') d.mode = 'heat'; return this.changed(); }
    const step = d.step ?? 1, level = Math.round(part * 100 / step) * step;
    this.rest(d);
    if (d.kind === 'speaker' || d.kind === 'blind') d.level = level;
    // At the bottom it is off, and remembers how bright it was.
    else if (level) Object.assign(d, { level, on: true }); else d.on = false;
    this.changed();
  }
  rest(d) { clearInterval(this.moving[d.id]); d.way = 0; }
  /// Curtains and doors take their time.
  move(d, to) {
    this.rest(d);
    if (d.level === to) return this.changed();
    d.way = to > d.level ? 1 : -1;
    this.changed();
    this.moving[d.id] = setInterval(() => {
      d.level = Math.min(100, Math.max(0, d.level + 10 * d.way));
      if (d.level === to) this.rest(d);
      this.changed();
    }, 150);
  }
  run(id) {
    for (const d of this.devices) {
      if (id === 'morning' && d.kind === 'light') { d.on = d.room !== 'garden'; if (d.on) d.level = Math.max(d.level, 70); }
      if (id === 'morning' && d.kind === 'blind') this.move(d, 100);
      if (id === 'movie' && d.kind === 'light' && d.room === 'living') Object.assign(d, { on: true, level: 15 });
      if (id === 'movie' && d.id === 'tv') d.on = true;
      if (id === 'movie' && d.kind === 'blind' && d.room === 'living') this.move(d, 0);
      if (id === 'night' && ['light', 'fan', 'speaker', 'switch'].includes(d.kind) && d.id !== 'coffee') d.on = false;
      if (id === 'night' && d.kind === 'lock') d.on = false;
    }
    clearTimeout(this.lit);
    this.scene = id;
    this.lit = setTimeout(() => { this.scene = null; this.paint(); }, 1300);
    this.changed();
  }
  changed() { this.paint(); this.onChange(); }
  /// The next color, for a lamp that has them.
  color(d) {
    const next = (COLORS.findIndex(([degrees]) => hue(degrees) === d.light) + 2) % COLORS.length, light = hue(COLORS[next][0]);
    Object.assign(d, { light, tint: light, on: true });
    this.changed();
  }
  /// This page in the island: the tiles of a room, or everything one accessory can do.
  show(room, id = null) {
    const { island } = this, there = island.page === 'house' && this.tab === room && !this.question;
    if (island.page !== 'house') island.open('house');
    Object.assign(this, { tab: room, opened: id, question: null });
    if (!there) island.key = null;
    island.render();
  }

  // The page

  /// On a small screen there are two columns instead of three, so that the words stay readable.
  get narrow() { const { host, u } = this.island; return !!u && host.parentElement.clientWidth / u < 500; }
  sections() {
    const few = this.narrow, of = room => this.devices.filter(d => d.room === room);
    if (this.tab === 'all') return [{ scenes: few ? SCENES.slice(1) : SCENES }, { title: ROOMS.living, devices: of('living').slice(0, few ? 4 : 6) }];
    return [{ devices: of(this.tab).slice(0, few ? 6 : 9) }];
  }
  size() {
    const few = this.narrow, columns = few ? 2 : 3;
    const tall = this.sections().reduce((sum, { title, scenes, devices }) => { const rows = Math.ceil((scenes ?? devices).length / columns); return sum + BETWEEN + (title ? TITLE : 0) + rows * TILE + (rows - 1) * GAP; }, -BETWEEN);
    return { width: few ? 356 : 480, height: (this.opened ? 178 : 30 + GAP + tall) + 16 };
  }
  get key() { return this.opened ?? 'tiles'; }

  view() {
    const d = this.opened && this.find(this.opened);
    return `<div class="house${this.narrow ? ' few' : ''}">${d ? this.controls(d) : `<div class="over">${this.top()}</div><div class="tiles">${this.tiles()}</div>`}</div>`;
  }
  button(act, words, { id = '', value = '', more = '' } = {}) { return `<button type="button" data-do="house" data-act="${act}" data-id="${id}" data-value="${value}"${more}>${words}</button>`; }
  chip(act, words, on, options = {}) { return this.button(act, words, { ...options, more: ` class="chip" aria-pressed="${on}"` }); }
  top() {
    if (this.question) return `<strong role="alert">${this.question.text}</strong>${this.button('answer', 'Cancel', { more: ' class="chip wide"' })}${this.button('answer', this.question.yes, { value: 'yes', more: ' class="chip wide" aria-pressed="true"' })}`;
    return `<div class="rooms" role="group" aria-label="Rooms">${Object.entries(ROOMS).map(([id, name]) => this.chip('tab', name, id === this.tab, { id })).join('')}</div>`;
  }
  /// Everything is there twice: white on dark, and black on white as far as the white reaches.
  tile(kind, id, name, icon) {
    const words = `<i class="disc">${icon}</i><span><b>${name}</b>${kind === 'scene' ? '' : '<small></small>'}</span>`;
    return `<div class="tile" data-${kind}="${id}"><span class="face" aria-hidden="true">${words}</span><span class="face white" aria-hidden="true">${words}</span>`;
  }
  tiles() {
    return this.sections().map(({ title, scenes, devices }) => `${title ? `<h4>${title}</h4>` : ''}<div class="rows">${scenes
      ? scenes.map(([id, name, icon]) => `${this.tile('scene', id, name, picture(icon))}${this.button('scene', '', { id, more: ` class="over-all" aria-label="${name}"` })}</div>`).join('')
      : devices.map(d => `${this.tile('device', d.id, d.name, this.sign(d))}${this.button('press', '', { id: d.id, more: ' class="left"' })}${d.role || d.kind === 'heating' ? this.button('open', '', { id: d.id, more: ` class="rest" aria-label="Controls of ${d.name}"` }) : this.button('press', '', { id: d.id, more: ' class="rest" tabindex="-1" aria-hidden="true"' })}</div>`).join('')}</div>`).join('');
  }
  controls(d) {
    const word = d.kind === 'heating' ? 'Temperature' : d.role, hangs = d.kind === 'blind', marks = d.step ? 100 / d.step : 0;
    const icon = d.kind === 'heating' ? picture('flame') : this.sign(d);
    const round = (act, name, label, more = '') => this.button(act, picture(name), { id: d.id, more: ` class="round" aria-label="${label}"${more}` });
    const row = list => `<div class="row">${list.join('')}</div>`;
    let extras = '';
    if (d.whites) extras += row(WHITES.map(([color, kelvin]) => this.button('light', '', { id: d.id, value: color, more: ` class="swatch" style="--c:${color}" aria-label="White, ${kelvin} kelvin"` })));
    if (d.colors) extras += row(COLORS.map(([degrees, name]) => this.button('light', '', { id: d.id, value: hue(degrees), more: ` class="swatch" style="--c:${hue(degrees)}" aria-label="${name}"` })));
    if (d.swings != null) extras += row([this.chip('swing', 'Oscillate', d.swings, { id: d.id })]);
    if (hangs) extras += row([['Open', 100], ['Stop', ''], ['Close', 0]].map(([name, value]) => this.button('way', name, { id: d.id, value, more: ' class="chip tall"' })));
    if (d.kind === 'heating') extras += row(Object.entries(HEAT).map(([mode, [name]]) => this.chip('mode', name, d.mode === mode, { id: d.id, value: mode })));
    if (d.kind === 'speaker') extras += row([round('song', 'previous', 'Previous', ' data-step="-1"'), round('press', 'pause', 'Pause'), round('song', 'next', 'Next', ' data-step="1"')]);
    const value = d.kind === 'heating' ? `<div class="value">${round('warmer', 'minus', 'Colder', ' data-step="-0.5"')}<b></b>${round('warmer', 'plus', 'Warmer', ' data-step="0.5"')}</div><small class="line"></small>`
      : `<div class="value${d.kind === 'speaker' ? ' song' : ''}"><b></b>${d.kind === 'light' || d.kind === 'fan' ? `<small>${word}</small>` : ''}</div>`;
    return `<div class="handle-bar${hangs ? ' hangs' : ''}" role="slider" tabindex="0" aria-label="${word}" aria-valuemin="${d.kind === 'heating' ? 5 : 0}" aria-valuemax="${d.kind === 'heating' ? 30 : 100}" data-device="${d.id}"><i class="fill"></i>${Array.from({ length: Math.max(0, marks - 1) }, (_, k) => `<i class="mark" style="bottom:${(k + 1) / marks * 100}%"></i>`).join('')}<span>${icon}</span><span class="ink">${icon}</span></div>
      <div class="beside"><div class="name"><span><strong>${d.name}</strong><small>${ROOMS[d.room]}</small></span>${d.on != null && d.kind !== 'speaker' ? round('press', 'power', 'On or off') : ''}${round('star', 'star', 'Favorite')}${round('back', 'close', 'Back')}</div>${value}<div class="extras">${extras}</div></div>`;
  }

  /// Another question or other rooms, without touching the tiles.
  header() {
    const over = this.island.view.querySelector('.over');
    if (!over) return;
    const held = over.contains(document.activeElement) || !!this.question;
    over.innerHTML = this.top();
    if (held && this.byKey) over.querySelector('[data-value=yes], [aria-pressed=true]')?.focus();
  }
  /// Only what changed, so that nothing jumps while someone drags.
  paint(root = this.island.view) {
    const { island } = this, set = (element, name, value) => { if (element.getAttribute(name) !== String(value)) element.setAttribute(name, value); };
    if (island.page !== 'house' || !root?.querySelector('.house')) return;
    for (const tile of root.querySelectorAll('.tile')) {
      const d = this.find(tile.dataset.device), slides = d && this.sliding === d.id;
      const lit = d ? slides || this.active(d) : this.scene === tile.dataset.scene;
      tile.classList.toggle('lit', lit);
      tile.style.setProperty('--reach', slides ? this.share(d) : 1);
      tile.style.setProperty('--tint', d ? this.tint(d) : '#ff9230');
      if (!d) { const [, , icon] = SCENES.find(([id]) => id === tile.dataset.scene), sign = picture(lit ? 'tick' : icon); for (const disc of tile.querySelectorAll('.disc')) if (disc.innerHTML !== sign && disc.dataset.is !== String(lit)) { disc.innerHTML = sign; disc.dataset.is = lit; } continue; }
      const status = this.status(d), face = `${d.kind}${d.level > 0}${d.on}`;
      for (const words of tile.querySelectorAll('small')) if (words.textContent !== status) words.textContent = status;
      for (const disc of tile.querySelectorAll('.disc')) if (disc.dataset.is !== face) { disc.innerHTML = this.sign(d); disc.dataset.is = face; }
      tile.classList.toggle('turns', d.icon === 'fan' && d.on);
      const press = tile.querySelector('.left');
      set(press, 'aria-label', `${d.name}, ${status}`);
      if (d.kind === 'sensor') press.disabled = true; else set(press, 'aria-pressed', this.active(d));
    }
    const bar = root.querySelector('.handle-bar'), d = bar && this.find(bar.dataset.device);
    if (!d) return;
    const heats = d.kind === 'heating', status = this.status(d);
    bar.style.setProperty('--share', this.share(d));
    bar.style.setProperty('--tint', d.kind === 'light' ? d.light : heats ? this.tint(d) : '#f2f2f2');
    set(bar, 'aria-valuenow', heats ? d.target : Math.round(this.share(d) * 100)); set(bar, 'aria-valuetext', heats ? `${d.target}°` : status);
    root.querySelector('.value b').textContent = heats ? `${d.target}°` : status;
    if (heats) root.querySelector('.line').textContent = `Now ${d.now}°${/ing/.test(status) ? `, ${status.split(' ')[0].toLowerCase()}` : ''}`;
    for (const button of root.querySelectorAll('.beside button')) {
      const { act, value } = button.dataset;
      if (act === 'light') set(button, 'aria-pressed', d.on && d.light === value);
      if (act === 'mode') set(button, 'aria-pressed', d.mode === value);
      if (act === 'swing') set(button, 'aria-pressed', d.swings);
      if (act === 'star') { set(button, 'aria-pressed', this.starred.has(d.id)); button.innerHTML = picture(this.starred.has(d.id) ? 'starred' : 'star'); }
      if (act === 'press') { set(button, 'aria-pressed', d.on); if (d.kind === 'speaker') { button.innerHTML = picture(d.on ? 'pause' : 'play'); set(button, 'aria-label', d.on ? 'Pause' : 'Play'); } }
    }
  }

  do({ act, id, value, step }) {
    const { island } = this, d = this.find(id);
    this.byKey = island.byKey;
    switch (act) {
      case 'press': return this.press(d);
      case 'scene': return this.run(id);
      case 'answer': return this.answer(value === 'yes');
      case 'tab': {
        this.tab = id;
        this.header();
        const tiles = island.view.querySelector('.tiles');
        tiles.innerHTML = this.tiles();
        this.paint();
        for (const row of tiles.children) row.classList.add('comes');
        island.view.querySelector('.rooms [aria-pressed=true]')?.scrollIntoView({ inline: 'nearest', block: 'nearest' });
        return island.render();
      }
      case 'open': case 'back': {
        const from = this.opened;
        this.opened = act === 'open' ? id : null;
        this.question = null;
        island.render();
        if (this.byKey) island.view.querySelector(act === 'open' ? '.handle-bar' : `[data-act=open][data-id=${from}]`)?.focus();
        return;
      }
      case 'light': Object.assign(d, { light: value, on: true, tint: WHITES.some(([color]) => color === value) ? (value === WHITES[4][0] ? '#6badff' : WHITES[2][0] === value || WHITES[3][0] === value ? '#ffc94d' : LAMP) : value }); return this.changed();
      case 'mode': d.mode = value; return this.changed();
      case 'warmer': d.target = Math.min(30, Math.max(5, d.target + Number(step))); if (d.mode === 'off') d.mode = 'heat'; return this.changed();
      case 'swing': d.swings = !d.swings; return this.changed();
      case 'song': d.song = (d.song + Number(step) + SONGS.length) % SONGS.length; d.on = true; return this.changed();
      case 'way': if (value === '') this.rest(d); else return this.move(d, Number(value)); return this.changed();
      case 'star': if (!this.starred.delete(id)) this.starred.add(id); return this.paint();
    }
  }

  // Dragging

  listen(host) {
    const { island } = this;
    let from = null;
    const over = event => { const box = from.bar.getBoundingClientRect(); this.slide(from.d, 1 - (event.clientY - box.y) / box.height); };
    host.addEventListener('pointerdown', event => {
      const bar = event.target.closest('.handle-bar'), tile = event.target.closest('.tile[data-device]'), d = this.find((bar ?? tile)?.dataset.device);
      if (!d || event.button) return;
      island.listeners.forEach(call => call());
      island.touched = true;
      if (!bar && !this.slides(d)) return;
      from = { d, bar, tile, id: event.pointerId, x: event.clientX, y: event.clientY, share: this.share(d) };
      if (bar) { host.setPointerCapture(event.pointerId); this.sliding = d.id; bar.classList.add('held'); over(event); }
    });
    host.addEventListener('pointermove', event => {
      if (event.pointerId !== from?.id) return;
      if (from.bar) return over(event);
      const across = event.clientX - from.x;
      if (!this.sliding) {
        if (Math.abs(across) < 6 || Math.abs(across) <= Math.abs(event.clientY - from.y)) return;
        host.setPointerCapture(event.pointerId);
        this.sliding = from.d.id;
      }
      this.slide(from.d, from.share + across / from.tile.clientWidth);
    });
    const stop = event => {
      if (event.pointerId !== from?.id) return;
      from.bar?.classList.remove('held');
      from = null;
      if (!this.sliding) return;
      this.sliding = null;
      // The click that follows is not one on a button.
      island.slid = true;
      setTimeout(() => { island.slid = false; }, 0);
      this.paint();
    };
    host.addEventListener('pointerup', stop);
    host.addEventListener('pointercancel', stop);
  }
  /// The arrow keys on a slider, and on the picture of a tile that slides.
  arrow({ key, target }) {
    const d = this.find(target.closest('.handle-bar, .tile[data-device]')?.dataset.device), way = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[key];
    if (!d || !way || !(target.closest('.handle-bar') || this.slides(d))) return null;
    return () => this.slide(d, this.share(d) + way * (d.kind === 'heating' ? 0.02 : (d.step ?? 10) / 100));
  }
}

// MARK: The room around it

/// What the lamps, the curtains and the fan of the living room do, drawn below and beside the island. All of it is
/// drawn once, and after that only a few variables change.
const ROOM = `<svg class="scene" viewBox="0 0 1200 640" preserveAspectRatio="xMidYMax slice" aria-hidden="true">
  <defs>
    ${['pendant', 'floor', 'strip'].map(id => `<radialGradient id="glow-${id}"><stop stop-color="var(--${id})"/><stop offset=".16" stop-color="var(--${id})" stop-opacity=".62"/><stop offset=".5" stop-color="var(--${id})" stop-opacity=".2"/><stop offset="1" stop-color="var(--${id})" stop-opacity="0"/></radialGradient>`).join('')}
    <linearGradient id="wall" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#2b2d45"/><stop offset="1" stop-color="#353853"/></linearGradient>
    <linearGradient id="dusk" x1="0" y1="0" x2="0" y2="1"><stop stop-color="#33457f"/><stop offset=".6" stop-color="#8a6fa8"/><stop offset="1" stop-color="#e79a86"/></linearGradient>
    <clipPath id="pane"><rect x="1000" y="96" width="150" height="250" rx="8"/></clipPath>
  </defs>
  <path fill="url(#wall)" d="M0 0h1200v572H0z"/><path fill="#24263a" d="M0 572h1200v68H0z"/><path fill="#1f2134" d="M0 566h1200v6H0z"/>
  <g class="window"><g clip-path="url(#pane)"><path fill="url(#dusk)" d="M1000 96h150v250h-150z"/><circle cx="1112" cy="142" r="15" fill="#fff3cf"/><path fill="#4a4278" d="M1000 300l46-38 34 26 40-44 40 40v62h-160z"/></g>
    <path fill="none" stroke="#4b4e70" stroke-width="7" d="M1003.500 99.500h143v243h-143zM1075 100v243"/>
    <g fill="#6b6f9c"><path class="curtain" d="M984 84h91v276h-91z"/><path class="curtain other" d="M1075 84h91v276h-91z"/></g>
    <path stroke="#8d90b8" stroke-width="5" stroke-linecap="round" d="M976 84h198"/></g>
  <g class="glow strip"><ellipse cx="600" cy="566" rx="460" ry="150" fill="url(#glow-strip)"/></g>
  <g class="hang"><g class="glow pendant"><circle cx="128" cy="196" r="270" fill="url(#glow-pendant)"/></g><path stroke="#15172a" stroke-width="4" d="M128 0v138"/><path fill="#15172a" d="M116 134h24l34 50H82z"/><ellipse class="bulb pendant" cx="128" cy="185" rx="44" ry="7"/></g>
  <g class="stand"><g class="glow floor"><circle cx="224" cy="392" r="300" fill="url(#glow-floor)"/></g><path stroke="#15172a" stroke-width="6" d="M224 384v190"/><path stroke="#15172a" stroke-width="9" stroke-linecap="round" d="M196 575h56"/><path class="shade" d="M198 330h52l20 62h-92z"/></g>
  <g class="bench"><path class="bulb strip" d="M330 561h540v5H330z"/>
    <path fill="#4d5180" d="M430 490a22 22 0 0 1 22-22h296a22 22 0 0 1 22 22v60H430z"/><path fill="#5d6296" d="M444 512h154v36H444zM602 512h154v36H602z"/><path fill="#444873" d="M402 520a16 16 0 0 1 32 0v44h332v-44a16 16 0 0 1 32 0v50H402z"/><path fill="#15172a" d="M424 570h12v14h-12zM764 570h12v14h-12z"/><path fill="#f0a35e" d="M462 500l34-9 9 34-34 9z"/></g>
  <g class="blower"><path stroke="#15172a" stroke-width="6" d="M1010 470v104"/><path stroke="#15172a" stroke-width="9" stroke-linecap="round" d="M982 575h56"/><circle cx="1010" cy="446" r="37" fill="#23253b" stroke="#7a7eab" stroke-width="4"/><g class="blades" fill="#9ea2cc"><path d="M1010 446c-6-14-3-28 8-29 9 0 9 15-8 29zM1010 446c15 2 26 11 21 21-4 8-17 1-21-21zM1010 446c-9 12-23 17-29 8-5-8 9-15 29-8z"/></g><circle cx="1010" cy="446" r="6" fill="#15172a"/></g>
</svg>`;

/// On a dark wall white light looks grey, so there it is a little warmer than on a tile.
const WARMTH = { '#ffbf73': '#ff8f2e', '#ffdba6': '#ffab4a', '#fff2de': '#ffd08c', '#f5f9fd': '#f3ecdf', '#dbe9ff': '#b5d2ff' };
/// Puts the room behind the island in this field, and keeps it like the house.
export function around(field, house) {
  field.classList.add('living');
  field.insertAdjacentHTML('afterbegin', ROOM);
  const scene = field.querySelector('.scene'), set = (name, value) => scene.style.setProperty(name, value);
  const paint = () => {
    for (const id of ['pendant', 'floor', 'strip']) {
      const d = house.find(id);
      set(`--${id}`, WARMTH[d.light] ?? d.light);
      set(`--${id}-on`, d.on ? (0.22 + 0.78 * d.level / 100).toFixed(3) : 0);
    }
    set('--shut', (1 - house.find('curtains').level / 100).toFixed(2));
    const fan = house.find('fan');
    scene.classList.toggle('blows', fan.on);
    set('--speed', `${(1.5 - fan.level / 100 * 1.1).toFixed(2)}s`);
  };
  const before = house.onChange;
  house.onChange = () => { before.call(house); paint(); };
  paint();
}
