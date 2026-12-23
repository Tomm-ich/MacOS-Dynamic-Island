// A window with a few files. Drag one to the island, with a pointer or a finger. A click or the keyboard works too.
import { FILES, say } from './scenes.js';

const still = matchMedia('(prefers-reduced-motion: reduce)');
const wait = time => new Promise(go => setTimeout(go, time));
/// A name that does not fit breaks before its extension.
const drawn = ({ art, title, size }) => `<span class="art">${art}</span><b>${title.replace(/(?=\.\w+$)/, '<wbr>')}</b><small>${size}</small>`;

/// - Parameter field: the stage with the island at the top and a `.finder` below it.
export function files(field, island) {
  const old = field.querySelector('.old'), fresh = field.querySelector('.new');
  const ghosts = new Set();
  let held = null, demo = 0;

  for (const file of FILES) {
    const button = document.createElement('button');
    button.type = 'button';
    button.className = 'file';
    button.innerHTML = drawn(file);
    button.setAttribute('aria-label', `${file.title}, ${file.size}. Give it to the island`);
    old.append(button);
    const own = { ...file, element: button };

    button.addEventListener('pointerdown', event => {
      if (event.button || held) return;
      stop();
      held = { file: own, x: event.clientX, y: event.clientY, ghost: null };
      button.setPointerCapture(event.pointerId);
    });
    button.addEventListener('pointermove', event => {
      if (held?.file !== own) return;
      if (!held.ghost) {
        if (Math.hypot(event.clientX - held.x, event.clientY - held.y) < 6) return;
        held.ghost = lift(own);
        island.hovering = true; island.nudge();
      }
      move(held, event.clientX, event.clientY);
    });
    button.addEventListener('pointerup', () => {
      if (held?.file !== own) return;
      const { ghost, over } = held;
      if (!ghost) { held = null; return; }
      button.dropped = true;
      setTimeout(() => { button.dropped = false; }, 0);
      release(held, over);
      held = null;
    });
    button.addEventListener('pointercancel', () => { if (held?.ghost) release(held, null); held = null; });
    // Whoever does not drag gets the same questions.
    button.addEventListener('click', async event => {
      if (button.dropped) return;
      stop();
      island.touched = true;
      const byKey = event.detail === 0;
      if (!byKey && !still.matches) {
        const ghost = lift(own), { x, y } = top();
        setTimeout(() => island.offer(own), 160);
        await fly(ghost, x, y, 0.2, 340);
        drop(ghost);
        own.element.classList.remove('away');
      } else island.offer(own);
      if (byKey) island.view.querySelector('.targets button').focus();
    });
  }

  // This is where macOS takes over, with a window of its own.
  const told = Object.assign(document.createElement('p'), { className: 'told' });
  told.setAttribute('aria-hidden', 'true');
  field.append(told);
  let telling;
  island.sent = file => {
    told.textContent = 'On your Mac, macOS now asks who it is for.';
    told.classList.add('on');
    clearTimeout(telling);
    telling = setTimeout(() => told.classList.remove('on'), 3200);
    say(`On your Mac, macOS now asks who ${file.title} is for.`);
  };
  island.made = (file, made) => {
    const item = document.createElement('span');
    item.className = 'file';
    item.innerHTML = drawn({ ...file, ...made });
    for (const other of [...fresh.querySelectorAll('.file')]) if (other.querySelector('b').textContent === made.title) other.remove();
    fresh.querySelector('p')?.remove();
    fresh.append(item);
    while (fresh.children.length > 2) fresh.firstChild.remove();
    say(`Done. ${made.title} is ${made.size}. ${file.title} was ${file.size}, and is still there.`);
  };

  const centre = element => { const box = element.getBoundingClientRect(); return { x: box.x + box.width / 2, y: box.y + box.height / 2 }; };

  /// Where a file goes, in the middle of the open island.
  const top = () => { const base = field.getBoundingClientRect(); return { x: base.x + base.width / 2, y: base.y + 18 + 78 * island.u }; };

  /// A copy of the picture comes along. The file itself stays where it is.
  function lift(file) {
    const art = file.element.querySelector('.art'), ghost = art.cloneNode(true), box = art.getBoundingClientRect(), { x, y } = centre(art);
    ghost.classList.add('ghost');
    ghost.style.setProperty('--art', `${box.width}px`);
    document.body.append(ghost);
    ghosts.add(ghost);
    set(ghost, x, y, 1);
    file.element.classList.add('away');
    return ghost;
  }
  function drop(ghost) { ghost.remove(); ghosts.delete(ghost); }
  function set(ghost, x, y, scale = 1.08) { ghost.style.transform = `translate(${x}px, ${y}px) translate(-50%, -50%) scale(${scale})`; }
  async function fly(ghost, x, y, scale, time) {
    if (still.matches) return;
    const from = ghost.style.transform;
    set(ghost, x, y, scale);
    await ghost.animate([{ transform: from }, { transform: ghost.style.transform }], { duration: time, easing: 'cubic-bezier(.3, .7, .2, 1)' }).finished.catch(() => {});
  }

  /// The island opens when a file comes near, and the target below the pointer lights up.
  function move(what, x, y) {
    set(what.ghost, x, y);
    const base = field.getBoundingClientRect(), u = island.u, open = island.page === 'drop', middle = base.x + base.width / 2;
    const inside = Math.abs(x - middle) < (open ? 200 : 170) * u && y > base.y - 40 && y < base.y + 18 + (open ? 165 : 95) * u;
    if (inside && !(open && island.file.title === what.file.title)) { island.touched = true; island.offer(what.file); }
    if (!inside && open) island.close();
    what.over = null;
    let best = Infinity;
    for (const button of island.page === 'drop' ? island.view.querySelectorAll('.targets button') : []) {
      const far = Math.abs(centre(button).x - x);
      if (far < best) { best = far; what.over = button; }
    }
    for (const button of island.view.querySelectorAll('.targets button')) button.classList.toggle('over', button === what.over);
  }
  async function release({ file, ghost }, over) {
    island.hovering = false;
    if (over?.isConnected && island.page === 'drop') {
      const { x, y } = centre(over);
      fly(ghost, x, y, 0.1, 180).then(() => drop(ghost));
      await wait(still.matches ? 0 : 130);
      if (island.file) island.give(over.dataset.how);
    } else {
      island.close();
      island.nudge();
      const { x, y } = centre(file.element.querySelector('.art'));
      await fly(ghost, x, y, 1, 320);
      drop(ghost);
    }
    file.element.classList.remove('away');
  }

  /// Shows once by itself how it goes. Whoever touches something takes over.
  function stop() {
    demo++;
    ghosts.forEach(drop);
    for (const one of field.querySelectorAll('.away')) one.classList.remove('away');
  }
  async function show() {
    const mine = ++demo, file = { ...FILES[0], element: old.firstElementChild };
    if (still.matches) return island.offer(file);
    const what = { file, ghost: lift(file) }, from = centre(file.element.querySelector('.art')), began = performance.now();
    await new Promise(done => {
      const step = time => {
        if (mine !== demo) return done();
        const t = Math.min(1, Math.max(0, (time - began - 250) / 1300)), e = t * t * (3 - 2 * t), to = top();
        move(what, from.x + (to.x - from.x) * e, from.y + (to.y - from.y) * (e * 0.6 + t * t * 0.4));
        if (t < 1) requestAnimationFrame(step); else done();
      };
      requestAnimationFrame(step);
    });
    if (mine !== demo) return;
    await wait(420);
    if (mine === demo) release(what, what.over);
  }
  island.onUse(stop);
  return { show, stop };
}
