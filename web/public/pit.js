/** The small talk Sift strains out: it falls from the S, piles up on the footer and can be
 * thrown around. Clicking the ball shoots out more, and filling the section makes Sift drain it. */
{
  const section = document.querySelector('.get');
  const canvas = section.querySelector('.pit');
  const drop = section.querySelector('.drop');
  const card = section.querySelector('.wrap > div');
  const caption = document.querySelector('.left-out');
  const ctx = canvas.getContext('2d');
  const still = matchMedia('(prefers-reduced-motion: reduce)');

  const TALK = [
    'you’re on mute', 'um', 'bye, bye', 'can you see my screen?', 'hi, sorry', 'no, you go', 'hmm', 'wait, this Friday?',
    'one sec', 'okay', 'is that my echo?', 'thanks all', 'no worries', 'sorry, go ahead', 'you froze', 'perfect',
  ];
  const MORE_TALK = [
    'let’s circle back', 'quick question', 'my dog, sorry', 'can everyone hear me?', 'so, yeah', 'next slide',
    'I’ll be quick', 'where were we?', 'you’re breaking up', ...TALK,
  ];
  const PAINT = [['#14213a', '#fff'], ['#fff', '#14213a'], ['#c93321', '#fff'], ['#ffd35c', '#14213a']];
  const GRAVITY = 0.42;
  const STEP = 1000 / 60;
  const FASTEST = 26;
  const FULL = 0.58;

  let width = 0;
  let height = 0;
  let font = 18;
  let bodies = [];
  let waiting = [];
  let burst = [];
  let shot = 0;
  let clicks = 0;
  let draining = 0;
  let ball = null;
  let held = null;
  let started = false;
  let visible = false;
  let frame = 0;
  let last = 0;
  let owed = 0;
  let ticks = 0;
  let calm = 0;

  const make = (r, length, [fill, ink], text = '', type = font) => ({
    type, r, length, fill, ink, text, ends: [], mass: (r * (r + length)) / (length ? 2 : 1),
  });

  const place = (body, x, y, angle, vx, vy) => {
    const dx = (Math.cos(angle) * body.length) / 2;
    const dy = (Math.sin(angle) * body.length) / 2;
    const at = (sign) => ({ x: x + dx * sign, y: y + dy * sign, px: x + dx * sign - vx, py: y + dy * sign - vy });
    body.ends = body.length ? [at(-1), at(1)] : [at(0)];
    bodies.push(body);
  };

  const fillQueue = () => {
    ctx.font = `700 ${font}px "Bricolage Grotesque", system-ui, sans-serif`;
    const pills = TALK.slice(0, width < 700 ? 9 : TALK.length).map((text, i) => make(font * 1.05, ctx.measureText(text).width, PAINT[i % 3], text));
    const dots = Array.from({ length: width < 700 ? 9 : 20 }, (_, i) => make(font * (0.45 + ((i * 7) % 5) * 0.16), 0, PAINT[(i + 1) % 4]));
    waiting = [];
    while (pills.length || dots.length) waiting.push(...pills.splice(0, 1), ...dots.splice(0, 1));
  };

  const shoot = () => {
    if (draining || burst.length > 30) return;
    const type = font * Math.min(2.4, 1 + clicks * 0.08);
    ctx.font = `700 ${type}px "Bricolage Grotesque", system-ui, sans-serif`;
    for (let i = 0; i < Math.min(14, 7 + clicks); i += 1) {
      const paint = PAINT[Math.floor(shot / 2) % (shot % 2 ? 4 : 3)];
      if (shot % 2) burst.push(make(type * (0.45 + Math.random() * 0.6), 0, paint));
      else {
        const text = MORE_TALK[(shot / 2) % MORE_TALK.length];
        burst.push(make(type * 1.05, ctx.measureText(text).width, paint, text, type));
      }
      shot += 1;
    }
    clicks += 1;
  };

  const spill = (hole) => {
    if (draining || !started) return;
    const box = hole.getBoundingClientRect();
    const home = section.getBoundingClientRect();
    const paint = PAINT[[0, 1, 3][Math.floor(shot * 0.4) % 3]];
    const text = MORE_TALK[shot % MORE_TALK.length];
    ctx.font = `700 ${font}px "Bricolage Grotesque", system-ui, sans-serif`;
    const piece = shot % 3 ? make(box.width * 0.42, 0, paint) : make(font * 1.05, ctx.measureText(text).width, paint, text);
    shot += 1;
    clicks = Math.max(clicks, 1);
    place(piece, box.left - home.left + box.width / 2, box.top - home.top + box.height / 2, Math.random() - 0.5, (Math.random() - 0.5) * 12, -3);
    wake();
  };

  /** The footer line falls with the pile, then an envelope lands and the words hop out of it. */
  const mail = async () => {
    if (!still.matches) {
      await caption.animate(
        [{ transform: 'none', opacity: 1 }, { transform: 'translateY(.8em) rotate(3deg)', opacity: 0 }],
        { duration: 350, easing: 'cubic-bezier(.5, 0, .9, .5)' },
      ).finished;
    }
    caption.innerHTML = `
      <svg class="envelope" viewBox="0 0 64 48" aria-hidden="true">
        <rect y="4" width="64" height="44" rx="9" fill="#fff"/>
        <path class="flap" d="M3 7Q5 4 9 4H55Q59 4 61 7L36 22Q32 24.5 28 22Z" fill="#c93321"/>
        <g class="eyes" fill="#14213a"><circle cx="22" cy="31" r="2.8"/><circle cx="42" cy="31" r="2.8"/></g>
        <path d="M28.5 35.5Q32 39 35.5 35.5" fill="none" stroke="#14213a" stroke-width="2.4" stroke-linecap="round"/>
        <g fill="#ffd35c"><circle cx="15" cy="36.5" r="3"/><circle cx="49" cy="36.5" r="3"/></g>
      </svg>
      ${'Could have been an email.'.split(' ').map((word, i) => `<span style="--i: ${i}">${word}</span>`).join(' ')}`;
  };

  const drain = () => {
    draining = ticks;
    burst = [];
    held = null;
    mail();
  };

  /** The floor opens under everything but the ball, then the one thing worth keeping drops out of the S. */
  const empty = () => {
    const since = ticks - draining;
    if (since === 90) bodies.forEach((body) => { body.sinking = body !== ball; });
    bodies = bodies.filter((body) => !body.sinking || body.ends.some((end) => end.y < height + body.r));
    if (since < 120 || bodies.length > 1) return;
    draining = 0;
    clicks = 0;
    const type = font * 1.6;
    ctx.font = `700 ${type}px "Bricolage Grotesque", system-ui, sans-serif`;
    const from = mouth();
    place(make(type * 1.05, ctx.measureText('let’s launch on Friday').width, PAINT[1], 'let’s launch on Friday', type), from.x, from.y, 0.2, -3, -4);
  };

  const mouth = () => {
    const box = drop.getBoundingClientRect();
    const home = section.getBoundingClientRect();
    return { x: box.left - home.left + box.width / 2, y: box.top - home.top + box.height / 2, r: box.width / 2 };
  };

  const nudge = (body, t, x, y) => {
    if (body.ends.length === 1) {
      body.ends[0].x += x / body.mass;
      body.ends[0].y += y / body.mass;
      return;
    }
    body.ends.forEach((end, i) => {
      const share = (i ? t : 1 - t) / body.mass;
      end.x += x * share;
      end.y += y * share;
    });
  };
  const give = (body, t) => (body.ends.length === 1 ? 1 : (1 - t) ** 2 + t ** 2) / body.mass;

  const touch = (one, i, two) => {
    const p = one.ends[i];
    const a = two.ends[0];
    const b = two.ends[1] ?? a;
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const span = dx * dx + dy * dy;
    const t = span ? Math.min(1, Math.max(0, ((p.x - a.x) * dx + (p.y - a.y) * dy) / span)) : 0;
    const nx = p.x - a.x - dx * t;
    const ny = p.y - a.y - dy * t;
    const gap = Math.hypot(nx, ny) || 0.01;
    const deep = one.r + two.r - gap;
    if (deep <= 0) return;
    const push = (deep * 0.8) / (give(one, i) + give(two, t)) / gap;
    nudge(one, i, nx * push, ny * push);
    nudge(two, t, -nx * push, -ny * push);
    one.touched = two.touched = true;
  };

  const side = (a, b, p) => (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x);

  /** Two pills lying across each other: push the end that is least far through back the way it came. */
  const uncross = (one, two) => {
    if (!one.length || !two.length) return false;
    const [a, b] = one.ends;
    const [c, d] = two.ends;
    if (side(a, b, c) * side(a, b, d) >= 0 || side(c, d, a) * side(c, d, b) >= 0) return false;
    const [body, i, other, depth] = [[one, 0, two], [one, 1, two], [two, 0, one], [two, 1, one]]
      .map(([from, end, line]) => [from, end, line, side(...line.ends, from.ends[end]) / line.length])
      .sort((x, y) => Math.abs(x[3]) - Math.abs(y[3]))[0];
    const [from, to] = other.ends;
    const push = (-Math.sign(depth) * Math.min(4, Math.abs(depth) + 1)) / (give(body, i) + give(other, 0.5)) / other.length;
    const x = -(to.y - from.y) * push;
    const y = (to.x - from.x) * push;
    nudge(body, i, x, y);
    nudge(other, 0.5, -x, -y);
    return true;
  };

  const neighbors = () => {
    const boxes = bodies.filter((body) => !body.sinking).map((body) => {
      const a = body.ends[0];
      const b = body.ends[1] ?? a;
      const reach = body.r + 12;
      return {
        body,
        left: Math.min(a.x, b.x) - reach, right: Math.max(a.x, b.x) + reach,
        top: Math.min(a.y, b.y) - reach, bottom: Math.max(a.y, b.y) + reach,
      };
    }).sort((one, two) => one.left - two.left);
    const pairs = [];
    boxes.forEach((one, i) => {
      for (let j = i + 1; j < boxes.length && boxes[j].left < one.right; j += 1) {
        const two = boxes[j];
        if (two.top < one.bottom && two.bottom > one.top) pairs.push([one.body, two.body]);
      }
    });
    return pairs;
  };

  const step = () => {
    ticks += 1;
    if (waiting.length && ticks > 24 && ticks % 7 === 0) {
      const from = mouth();
      const throwing = Math.sin(ticks * 1.7);
      place(waiting.shift(), from.x, from.y, throwing * 0.5, throwing * width * 0.011, -7 - Math.abs(Math.cos(ticks)) * 5);
    }

    if (burst.length && ticks % 4 === 0) {
      const piece = burst.shift();
      const { x, y } = ball.ends[0];
      const angle = -Math.PI / 2 + (Math.random() - 0.5) * 1.9;
      const away = ball.r + piece.r + piece.length / 2;
      const speed = 15 + Math.random() * 9;
      const [dx, dy] = [Math.cos(angle), Math.sin(angle)];
      place(piece, x + dx * away, y + dy * away, angle, dx * speed, dy * speed);
      ball.puff = 1;
    }
    ball.puff *= 0.86;
    if (ball && width >= 700) {
      // The card covers the ball's clicks, so roll it back out if the pile carries it underneath.
      const box = card.getBoundingClientRect();
      const home = section.getBoundingClientRect();
      const [end] = ball.ends;
      if (end.x < box.right - home.left + ball.r && end.y < box.bottom - home.top + ball.r) end.x += 2;
    }
    if (draining) empty();
    else if (clicks && bodies.reduce((sum, { r, length }) => sum + r * (Math.PI * r + 2 * length), 0) > FULL * width * height) drain();

    bodies.forEach((body) => {
      const drag = body.touched ? 0.955 : 0.998;
      body.touched = false;
      body.ends.forEach((end) => {
        let vx = (end.x - end.px) * drag;
        let vy = (end.y - end.py) * drag + GRAVITY;
        const speed = Math.hypot(vx, vy);
        if (speed > FASTEST) { vx *= FASTEST / speed; vy *= FASTEST / speed; }
        end.px = end.x;
        end.py = end.y;
        end.x += vx;
        end.y += vy;
        if (!body.sinking && end.y > height - body.r && vy > 3) {
          end.y = height - body.r;
          end.py = end.y + vy * 0.42;
        }
      });
    });

    if (held) {
      const { body, t } = held;
      const a = body.ends[0];
      const b = body.ends[1] ?? a;
      const pull = 0.3 / give(body, t);
      nudge(body, t, (held.x - a.x - (b.x - a.x) * t) * pull, (held.y - a.y - (b.y - a.y) * t) * pull);
    }

    const pairs = neighbors();
    for (let round = 0; round < 10; round += 1) {
      pairs.forEach(([one, two]) => {
        if (uncross(one, two)) return;
        one.ends.forEach((_, end) => touch(one, end, two));
        if (one.length || two.length) two.ends.forEach((_, end) => touch(two, end, one));
      });
      for (let i = 0; i < bodies.length; i += 1) {
        const one = bodies[i];
        if (one.length) {
          const [a, b] = one.ends;
          const dx = b.x - a.x;
          const dy = b.y - a.y;
          const long = Math.hypot(dx, dy) || 0.01;
          const fix = (long - one.length) / long / 2;
          a.x += dx * fix; a.y += dy * fix;
          b.x -= dx * fix; b.y -= dy * fix;
        }
        one.ends.forEach((end) => {
          end.x = Math.min(width - one.r, Math.max(one.r, end.x));
          if (!one.sinking && end.y > height - one.r) { end.y = height - one.r; one.touched = true; }
        });
      }
    }

    const moving = bodies.some((body) => body.ends.some((end) => Math.hypot(end.x - end.px, end.y - end.py) > 0.12));
    calm = moving || held || draining || waiting.length || burst.length ? 0 : calm + 1;
  };

  const draw = () => {
    ctx.clearRect(0, 0, width, height);
    ctx.textAlign = 'center';
    ctx.textBaseline = 'middle';
    bodies.forEach(({ ends, r, length, fill, ink, text, type, puff = 0 }) => {
      const a = ends[0];
      const b = ends[1] ?? a;
      ctx.save();
      ctx.translate((a.x + b.x) / 2, (a.y + b.y) / 2);
      let angle = Math.atan2(b.y - a.y, b.x - a.x);
      if (Math.abs(angle) > Math.PI / 2) angle += Math.PI;
      ctx.rotate(angle);
      ctx.scale(1 + puff * 0.12, 1 + puff * 0.12);
      ctx.beginPath();
      ctx.roundRect(-length / 2 - r, -r, length + r * 2, r * 2, r);
      ctx.fillStyle = fill;
      ctx.fill();
      ctx.fillStyle = ink;
      if (text) {
        ctx.font = `700 ${type}px "Bricolage Grotesque", system-ui, sans-serif`;
        ctx.fillText(text, 0, type * 0.04);
      }
      ctx.restore();
    });
  };

  const run = (now) => {
    owed = Math.min(owed + now - last, STEP * 3);
    last = now;
    while (owed >= STEP) { step(); owed -= STEP; }
    draw();
    frame = visible && calm < 40 ? requestAnimationFrame(run) : 0;
  };
  const wake = () => {
    calm = 0;
    if (frame || !started || !visible) return;
    last = performance.now();
    frame = requestAnimationFrame(run);
  };

  const start = () => {
    started = true;
    fillQueue();
    const from = mouth();
    ball = make(from.r, 0, PAINT[0]);
    ball.puff = 0;
    place(ball, from.x, from.y, 0, -1, 0);
    drop.style.visibility = 'hidden';
    if (still.matches) {
      for (let i = 0; i < 1500 && calm < 40; i += 1) step();
      draw();
    } else wake();
  };

  const size = () => {
    const sharp = Math.min(devicePixelRatio, 2);
    const before = height;
    width = section.clientWidth;
    height = section.clientHeight;
    font = width < 700 ? 16 : 21;
    canvas.width = width * sharp;
    canvas.height = height * sharp;
    ctx.setTransform(sharp, 0, 0, sharp, 0, 0);
    bodies.forEach((body) => body.ends.forEach((end) => {
      end.y += height - before;
      end.py += height - before;
    }));
    draw();
    wake();
  };

  const find = (event) => {
    if (event.target.closest('a, .wrap > div')) return null;
    const home = section.getBoundingClientRect();
    const x = event.clientX - home.left;
    const y = event.clientY - home.top;
    for (const body of [...bodies].reverse()) {
      const a = body.ends[0];
      const b = body.ends[1] ?? a;
      const t = body.length ? Math.min(1, Math.max(0, ((x - a.x) * (b.x - a.x) + (y - a.y) * (b.y - a.y)) / body.length ** 2)) : 0;
      if (Math.hypot(x - a.x - (b.x - a.x) * t, y - a.y - (b.y - a.y) * t) < body.r + 4) return { body, t, x, y };
    }
    return null;
  };

  const giant = section.querySelector('.giant');
  const holes = [...giant.querySelectorAll('.holes circle')];
  let grip = null;
  let pull = { x: 0, y: 0, vx: 0, vy: 0 };
  let swinging = 0;

  /** The S follows the hand on a spring, and springs home when let go. */
  const swing = () => {
    pull.vx = (pull.vx + ((grip?.dx ?? 0) - pull.x) * 0.16) * 0.78;
    pull.vy = (pull.vy + ((grip?.dy ?? 0) - pull.y) * 0.16) * 0.78;
    pull.x += pull.vx;
    pull.y += pull.vy;
    const resting = !grip && Math.hypot(pull.x, pull.y, pull.vx, pull.vy) < 0.3;
    if (resting) pull = { x: 0, y: 0, vx: 0, vy: 0 };
    giant.style.transform = resting ? '' : `translate(${pull.x}px, ${pull.y}px) rotate(${pull.vx * 0.35}deg)`;
    swinging = resting ? 0 : requestAnimationFrame(swing);
  };

  const onGiant = (event) => !event.target.closest('a, .wrap > div')
    && document.elementsFromPoint(event.clientX, event.clientY).some((one) => one.closest('.giant g'));

  const shake = (event) => {
    const reach = Math.min(110, width * 0.16);
    const limit = (distance) => reach * Math.tanh(distance / reach);
    const step = event.clientX - grip.lastX;
    grip.dx = limit(event.clientX - grip.x);
    grip.dy = limit(event.clientY - grip.y);
    grip.lastX = event.clientX;
    if (!step) return;
    if (Math.sign(step) === grip.way) { grip.run += Math.abs(step); return; }
    const hard = grip.run > 30;
    grip.way = Math.sign(step);
    grip.run = Math.abs(step);
    if (!hard) return;
    for (let i = 0; i < 3; i += 1) spill(holes[Math.floor(Math.random() * holes.length)]);
  };

  section.addEventListener('pointerdown', (event) => {
    if (event.button || still.matches || draining) return;
    held = find(event);
    if (!held && onGiant(event)) {
      grip = { x: event.clientX, y: event.clientY, lastX: event.clientX, dx: 0, dy: 0, way: 0, run: 0 };
      event.preventDefault();
      section.setPointerCapture(event.pointerId);
      section.style.cursor = 'grabbing';
      if (!swinging) swing();
    }
    if (!held) return;
    held.tap = { x: event.clientX, y: event.clientY, time: event.timeStamp };
    event.preventDefault();
    section.setPointerCapture(event.pointerId);
    section.style.cursor = 'grabbing';
    wake();
  });
  section.addEventListener('pointermove', (event) => {
    if (grip) shake(event);
    else if (held) {
      const home = section.getBoundingClientRect();
      held.x = event.clientX - home.left;
      held.y = event.clientY - home.top;
    } else if (event.pointerType === 'mouse' && !still.matches) {
      const over = find(event)?.body;
      section.style.cursor = over === ball && over ? 'pointer' : over || onGiant(event) ? 'grab' : '';
    }
  });
  ['pointerup', 'pointercancel'].forEach((name) => section.addEventListener(name, (event) => {
    if (name === 'pointerup' && held?.body === ball) {
      const { x, y, time } = held.tap;
      if (Math.hypot(event.clientX - x, event.clientY - y) < 8 && event.timeStamp - time < 400) shoot();
    }
    held = null;
    grip = null;
    section.style.cursor = '';
  }));
  // Without this, a touch that lands on a pill scrolls the page and cancels the drag.
  section.addEventListener('touchstart', (event) => { if (held) event.preventDefault(); }, { passive: false });

  document.fonts.ready.then(() => {
    size();
    new ResizeObserver(size).observe(section);
    new IntersectionObserver(([entry]) => {
      visible = entry.isIntersecting;
      wake();
    }).observe(section);
    const arrive = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) return;
      arrive.disconnect();
      start();
    });
    arrive.observe(document.querySelector('footer'));
  });
}
