{
  const SVG = 'http://www.w3.org/2000/svg';
  const ENAMEL = [207, 228, 236];
  const NAVY = [20, 33, 58];
  const SPEED = 13;
  const BRAKE = 3;
  const GAP = 0.27;
  const HOP = 0.55;

  const $ = (selector) => document.querySelector(selector);
  const still = matchMedia('(prefers-reduced-motion: reduce)');
  const mark = $('.mark');
  const holes = $('.holes');
  const notes = $('.notes');
  const replay = $('.replay');
  const voiceDots = [...document.querySelectorAll('.voices i')];
  const noteItems = [...notes.children];

  const track = document.createElementNS(SVG, 'path');
  track.setAttribute('d', 'M16.4 2.9H6.8a2.5 2.5 0 0 0 0 5H11.2a2.5 2.5 0 0 1 0 5H7C5.6 12.9 5.2 14.6 1.6 16.7');
  const trackLength = track.getTotalLength();

  const mix = (a, b, t) => a + (b - a) * t;
  const clamp = (t) => Math.min(1, Math.max(0, t));
  const ease = (t) => t * t * (3 - 2 * t);

  const nearest = (x, y) => {
    let best = 0;
    let distance = Infinity;
    for (let s = 0; s <= trackLength; s += 0.05) {
      const p = track.getPointAtLength(s);
      const d = (p.x - x) ** 2 + (p.y - y) ** 2;
      if (d < distance) [best, distance] = [s, d];
    }
    return best;
  };

  const stops = [...holes.children].map((c) => {
    const [x, y, r] = ['cx', 'cy', 'r'].map((name) => Number(c.getAttribute(name)));
    return { x, y, r, s: nearest(x, y) };
  });
  const drop = stops.pop();
  const exit = nearest(5.6, 13.9);

  // The first dots in travel furthest: three become notes, one is the logo's drop, the rest fill the S.
  const plan = [
    ...noteItems.map((_, note) => ({ s: trackLength, r: drop.r, note })),
    drop,
    ...stops.reverse(),
  ];

  const inMark = (element) => {
    const box = element.getBoundingClientRect();
    const p = new DOMPoint(box.x + box.width / 2, box.y + box.height / 2)
      .matrixTransform(mark.getScreenCTM().inverse());
    return { x: p.x, y: p.y, r: box.width / 2 / mark.getScreenCTM().a };
  };

  let frame = 0;
  let layer = null;

  const finish = () => {
    cancelAnimationFrame(frame);
    layer?.remove();
    layer = null;
    holes.style.display = '';
    notes.classList.remove('waiting');
    replay.hidden = still.matches;
  };

  const play = () => {
    finish();
    if (still.matches) return;
    replay.hidden = true;
    holes.style.display = 'none';
    noteItems.forEach((item) => item.classList.remove('in'));
    notes.classList.add('waiting');
    const ours = mark.appendChild(document.createElementNS(SVG, 'g'));
    layer = ours;

    const dots = plan.map((target, i) => {
      const voice = voiceDots[(i * 2) % voiceDots.length];
      const circle = layer.appendChild(document.createElementNS(SVG, 'circle'));
      circle.setAttribute('visibility', 'hidden');
      return {
        target,
        circle,
        voice,
        color: getComputedStyle(voice).backgroundColor.match(/\d+/g).slice(0, 3).map(Number),
        start: 0.5 + i * GAP,
      };
    });

    const place = (dot, now) => {
      const { target, circle } = dot;
      const t = now - dot.start;
      if (t < 0) return false;

      let x, y, r, color;
      let done = false;
      if (t < HOP) {
        const from = inMark(dot.voice);
        const to = track.getPointAtLength(0);
        const k = ease(t / HOP);
        x = mix(from.x, to.x, k);
        y = mix(from.y, to.y, k) - Math.sin(k * Math.PI) * 0.8;
        r = mix(from.r, 0.85, k);
        color = dot.color;
      } else {
        const run = (t - HOP) * SPEED;
        const hopsOut = target.note !== undefined;
        const beforeBrake = target.s - BRAKE;
        const s = hopsOut || run < beforeBrake
          ? Math.min(run, target.s)
          : target.s - BRAKE * Math.exp((beforeBrake - run) / BRAKE);
        const p = track.getPointAtLength(s);
        const settled = ease(clamp(1 - (target.s - s) / BRAKE));
        x = p.x;
        y = p.y;
        r = mix(0.85, target.r, settled);
        const entered = clamp(s / 1.6);
        const left = clamp((s - exit) / 1.8);
        color = dot.color.map((c, i) => mix(mix(c, ENAMEL[i], entered), NAVY[i], left));

        if (hopsOut) {
          const k = clamp((run - target.s) / SPEED / HOP);
          if (k > 0) {
            const to = inMark(noteItems[target.note].firstElementChild);
            x = mix(p.x, to.x, ease(k));
            y = mix(p.y, to.y, ease(k)) - Math.sin(k * Math.PI) * 0.8;
            r = mix(target.r, to.r, ease(k));
          }
          done = k === 1;
          if (done) noteItems[target.note].classList.add('in');
        } else {
          done = target.s - s < 0.01;
          if (settled > 0.5) {
            x = mix(x, target.x, (settled - 0.5) * 2);
            y = mix(y, target.y, (settled - 0.5) * 2);
          }
        }
      }
      circle.setAttribute('visibility', 'visible');
      circle.setAttribute('cx', x);
      circle.setAttribute('cy', y);
      circle.setAttribute('r', r);
      circle.setAttribute('fill', `rgb(${color.map(Math.round)})`);
      return done;
    };

    let began;
    const tick = (time) => {
      began ??= time;
      const now = (time - began) / 1000;
      const landed = dots.map((dot) => place(dot, now));
      if (landed.every(Boolean)) finish();
      else frame = requestAnimationFrame(tick);
    };
    const start = new IntersectionObserver(([entry]) => {
      if (!entry.isIntersecting) return;
      start.disconnect();
      if (layer === ours) frame = requestAnimationFrame(tick);
    }, { rootMargin: '0px 0px -45% 0px' });
    start.observe(mark);
  };

  replay.addEventListener('click', play);
  still.addEventListener('change', finish);
  document.fonts.ready.then(play);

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
