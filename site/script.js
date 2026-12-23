{
  const SVG = 'http://www.w3.org/2000/svg';
  const ENAMEL = [207, 228, 236];
  const NAVY = [20, 33, 58];
  const SCREENS = 1.2;

  const $ = (selector) => document.querySelector(selector);
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const run = $('.run');
  const hero = $('.hero');
  const mark = $('.mark');
  const holes = $('.holes');
  const hint = $('.hint');
  const voices = [...document.querySelectorAll('.voices li:not(.filler)')];
  const filler = $('.voices .filler');
  const notes = [...document.querySelectorAll('.notes li')];

  const mix = (a, b, t) => a + (b - a) * t;
  const clamp = (t) => Math.min(1, Math.max(0, t));
  const ease = (t) => t * t * (3 - 2 * t);
  const part = (t, from, to) => ease(clamp((t - from) / (to - from)));
  const blend = (a, b, t) => a.map((c, i) => Math.round(mix(c, b[i], t)));

  const track = document.createElementNS(SVG, 'path');
  track.setAttribute('d', 'M16.4 2.9H6.8a2.5 2.5 0 0 0 0 5H11.2a2.5 2.5 0 0 1 0 5H7C5.6 12.9 5.2 14.6 1.6 16.7');
  const length = track.getTotalLength();

  const along = (x, y) => {
    let best = 0;
    let distance = Infinity;
    for (let s = 0; s <= length; s += 0.05) {
      const p = track.getPointAtLength(s);
      const d = (p.x - x) ** 2 + (p.y - y) ** 2;
      if (d < distance) [best, distance] = [s, d];
    }
    return best;
  };

  // Slot 0 is the logo's drop, 1 the hole nearest the tail, and the last is the hole at the mouth of the S.
  const slots = [...holes.children].map((circle) => {
    const [x, y, r] = ['cx', 'cy', 'r'].map((name) => Number(circle.getAttribute(name)));
    const s = along(x, y);
    const p = track.getPointAtLength(s);
    return { x, y, r, s, dx: x - p.x, dy: y - p.y };
  }).reverse();

  const layer = document.createElementNS(SVG, 'g');
  const dots = [...slots, ...voices].map((_, i) => {
    const voice = voices[i - slots.length];
    return {
      circle: layer.appendChild(document.createElementNS(SVG, 'circle')),
      start: i,
      voice,
      color: voice && getComputedStyle(voice.firstElementChild).backgroundColor.match(/\d+/g).slice(0, 3).map(Number),
    };
  });

  const centerOf = (element) => {
    const box = element.getBoundingClientRect();
    const matrix = mark.getScreenCTM();
    const p = new DOMPoint(box.x + box.width / 2, box.y + box.height / 2).matrixTransform(matrix.inverse());
    return { x: p.x, y: p.y, r: element.offsetWidth / 2 / matrix.a };
  };

  const between = (a, b, t) => {
    const p = track.getPointAtLength(mix(a.s, b.s, t));
    return { x: p.x + mix(a.dx, b.dx, t), y: p.y + mix(a.dy, b.dy, t), r: mix(a.r, b.r, t) };
  };

  const mouth = { s: 0, r: slots.at(-1).r, dx: 0, dy: 0 };

  const locate = (dot, time) => {
    const step = Math.min(Math.floor(time), voices.length - 1);
    const u = time - step;
    const slot = dot.start - step;

    if (slot < 0) return { ...centerOf(notes[dot.start].firstElementChild), color: NAVY };
    if (slot > slots.length) return null;

    if (slot === slots.length) {
      if (u === 0) return null;
      const out = part(u, 0.2, 0.62);
      if (out < 1) {
        const from = centerOf(dot.voice.firstElementChild);
        const to = between(mouth, mouth, 0);
        return { x: mix(from.x, to.x, out), y: mix(from.y, to.y, out), r: mix(from.r, to.r, out), color: dot.color };
      }
      const into = part(u, 0.62, 1);
      return { ...between(mouth, slots.at(-1), into), color: blend(dot.color, ENAMEL, clamp(into * 2)) };
    }

    const delay = 0.45 * (slot / slots.length);
    const t = part(u, delay, delay + 0.55);
    if (slot === 0) {
      const to = centerOf(notes[dot.start].firstElementChild);
      const from = slots[0];
      // Swings below the finished notes when they sit beside the S, so it never crosses their text.
      const dip = to.y > from.y + 1 ? 0 : 1.7;
      return {
        x: mix(from.x, to.x, part(t, 0, 0.75)),
        y: mix(from.y, to.y, part(t, 0.45, 1)) + dip * Math.sin(t * Math.PI),
        r: mix(from.r, to.r, t),
        color: NAVY,
      };
    }
    return { ...between(slots[slot], slots[slot - 1], t), color: slot === 1 ? blend(ENAMEL, NAVY, part(t, 0.35, 0.7)) : ENAMEL };
  };

  const draw = (progress) => {
    const time = clamp((progress - 0.04) / 0.88) * voices.length;

    voices.forEach((voice, i) => {
      const gone = part(time - i, 0.04, 0.24);
      voice.lastElementChild.style.opacity = 1 - part(time - i, 0, 0.12);
      const dot = voice.firstElementChild;
      const x = dot.offsetLeft - voice.offsetLeft;
      const y = dot.offsetTop - voice.offsetTop;
      const size = dot.offsetWidth;
      const edges = [y, voice.offsetWidth - x - size, voice.offsetHeight - y - size, x].map((edge) => `${edge * gone}px`);
      voice.style.clipPath = gone ? `inset(${edges.join(' ')} round ${mix(24, size / 2, gone)}px)` : '';
      voice.style.visibility = gone === 1 ? 'hidden' : '';
    });
    const fallen = part(time, 0.9, 1.7);
    filler.style.transform = `translateY(${fallen * 9}rem) rotate(${fallen * 14}deg)`;
    filler.style.opacity = 1 - fallen;

    notes.forEach((note, i) => { note.style.opacity = part(time - i, 0.4, 0.6); });
    hint.style.opacity = 1 - part(time, 0, 0.3);

    dots.forEach((dot) => {
      const at = locate(dot, time);
      dot.circle.setAttribute('visibility', at ? 'visible' : 'hidden');
      if (!at) return;
      dot.circle.setAttribute('cx', at.x);
      dot.circle.setAttribute('cy', at.y);
      dot.circle.setAttribute('r', at.r);
      dot.circle.setAttribute('fill', `rgb(${at.color})`);
    });
  };

  let frame = 0;
  let shown = 0;

  const target = () => {
    const top = parseFloat(hero.style.top);
    return clamp((top - run.getBoundingClientRect().top) / (run.offsetHeight - hero.offsetHeight));
  };

  const follow = () => {
    const goal = target();
    shown = Math.abs(goal - shown) < 0.0005 ? goal : mix(shown, goal, 0.16);
    draw(shown);
    frame = shown === goal ? 0 : requestAnimationFrame(follow);
  };
  const wake = () => { if (!still.matches) frame ||= requestAnimationFrame(follow); };

  const layout = () => {
    const on = !still.matches;
    run.classList.toggle('scrubbed', on);
    hint.hidden = !on;
    holes.style.display = on ? 'none' : '';
    if (on) {
      mark.append(layer);
      hero.style.top = `${Math.min(0, innerHeight - hero.offsetHeight)}px`;
      run.style.height = `${hero.offsetHeight + innerHeight * SCREENS}px`;
      shown = target();
      draw(shown);
      return;
    }
    cancelAnimationFrame(frame);
    frame = 0;
    layer.remove();
    run.style.height = '';
    [...voices, filler, ...notes].forEach((element) => element.removeAttribute('style'));
    voices.forEach((voice) => voice.lastElementChild.removeAttribute('style'));
  };

  layout();
  document.fonts.ready.then(layout);
  addEventListener('scroll', wake, { passive: true });
  addEventListener('resize', layout);
  still.addEventListener('change', layout);

  const jots = [...document.querySelectorAll('.jots li')].map((line) => {
    [...line.childNodes].filter((node) => node.nodeType === Node.TEXT_NODE).forEach((node) => {
      node.replaceWith(...node.textContent.split(/(\s+)/).filter(Boolean).map((word) => {
        if (!word.trim()) return word;
        const span = document.createElement('span');
        span.textContent = word;
        return span;
      }));
    });
    return { line, typed: [...line.querySelectorAll('b')], rest: [...line.querySelectorAll('span')], packed: [] };
  });

  const pack = () => jots.forEach((jot) => {
    let x = 0;
    jot.packed = jot.typed.map((word) => {
      const move = { x: x - (word.offsetLeft - jot.line.offsetLeft), y: jot.typed[0].offsetTop - word.offsetTop };
      x += word.offsetWidth * 1.04;
      return move;
    });
    const lift = jot.line.children[0].offsetTop - jot.typed[0].offsetTop;
    jot.packed.forEach((move) => { move.y += lift; });
  });

  const unfold = () => jots.forEach(({ line, typed, rest, packed }) => {
    const open = still.matches ? 1 : clamp((innerHeight * 0.82 - line.getBoundingClientRect().top) / (innerHeight * 0.42));
    const spread = part(open, 0.1, 0.65);
    typed.forEach((word, i) => {
      const { x, y } = packed[i];
      const across = y ? part(open, 0.35, 0.65) : spread;
      word.style.transform = `translate(${x * (1 - across)}px, ${y * (1 - part(open, 0.1, 0.35))}px)`;
    });
    rest.forEach((word, i) => { word.style.opacity = part(open, 0.5 + 0.35 * (i / rest.length), 0.65 + 0.35 * (i / rest.length)); });
  });

  const repack = () => { pack(); unfold(); };
  repack();
  document.fonts.ready.then(repack);
  addEventListener('scroll', unfold, { passive: true });
  addEventListener('resize', repack);
  still.addEventListener('change', unfold);

  const talk = $('.talk');
  const buttons = [...document.querySelectorAll('.switch button')];
  const show = (view) => {
    talk.classList.toggle('kept', view === 'kept');
    buttons.forEach((b) => b.setAttribute('aria-pressed', String(b.dataset.view === view)));
  };
  const watcher = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) return;
    watcher.disconnect();
    show('kept');
  }, { rootMargin: '0px 0px -55% 0px' });
  watcher.observe(talk);
  buttons.forEach((b) => b.addEventListener('click', () => {
    watcher.disconnect();
    show(b.dataset.view);
  }));
}
