{
  const $ = (selector) => document.querySelector(selector);
  const still = matchMedia('(prefers-reduced-motion: reduce)');

  const clamp = (t) => Math.min(1, Math.max(0, t));
  const ease = (t) => t * t * (3 - 2 * t);
  const part = (t, from, to) => ease(clamp((t - from) / (to - from)));

  const band = $('.sift');
  const canvas = band.querySelector('canvas');
  const ctx = canvas.getContext('2d');
  const strays = [...document.querySelectorAll('.strays i')];
  const VOICES = ['#c93321', '#14213a', '#ffd35c', '#ffffff'];
  const SPACING = 30;

  let seed = 7;
  const random = () => {
    seed = (seed * 16807) % 2147483647;
    return seed / 2147483647;
  };
  const crowd = Array.from({ length: 70 }, (_, i) => ({
    base: random(),
    speed: 0.6 + random() * 0.8,
    off: random() * 2 - 1,
    size: 4 + random() * 9,
    pill: random() < 0.3,
    spin: random() - 0.5,
    phase: random() * 6.28,
    pace: 0.5 + random(),
    color: VOICES[i % VOICES.length],
  }));

  let width = 0;
  let height = 0;
  let playing = 0;
  let near = false;

  const paint = (now) => {
    const seconds = now / 1000;
    const flow = seconds * 0.02 + scrollY * 0.0005;
    const middle = width / 2;
    const level = height / 2;
    const count = Math.min(crowd.length, Math.max(22, Math.round(width / 20)));
    ctx.clearRect(0, 0, width, height);

    const wave = (x) => level + Math.sin((x - middle) / 140) * height * 0.07;
    ctx.beginPath();
    for (let x = middle; x <= width + 20; x += 10) ctx.lineTo(x, wave(x));
    ctx.lineWidth = 24;
    ctx.lineCap = 'round';
    ctx.strokeStyle = '#fff';
    ctx.stroke();

    const run = Math.ceil((width - middle + 60) / SPACING) * SPACING;
    for (let d = 0; d < run; d += SPACING) {
      const x = middle + ((d + flow * 900) % run);
      ctx.beginPath();
      ctx.arc(x, wave(x), 6, 0, 6.3);
      ctx.fillStyle = VOICES[(d / SPACING) % 3];
      ctx.fill();
    }

    crowd.slice(0, count).forEach((one) => {
      const p = (one.base + flow * one.speed) % 1;
      const calm = part(p, 0.6, 1);
      const size = one.size + (6 - one.size) * calm;
      ctx.save();
      ctx.globalAlpha = part(p, 0, 0.04) * (1 - part(p, 0.97, 1));
      ctx.translate(-30 + (middle + 30) * p, level + (one.off * height * 0.42 + Math.sin(seconds * one.pace + one.phase) * 9) * (1 - calm));
      ctx.rotate((one.phase + seconds * one.spin * 0.5) * (1 - calm));
      ctx.beginPath();
      if (one.pill) ctx.roundRect(-size * 1.6, -size * 0.75, size * 3.2 - size * 1.7 * calm, size * 1.5, size);
      else ctx.arc(0, 0, size, 0, 6.3);
      ctx.fillStyle = one.color;
      ctx.fill();
      ctx.restore();
    });

    strays.forEach((stray, i) => { stray.style.translate = `0 ${scrollY * (0.06 + 0.05 * i)}px`; });
    playing = still.matches || !near ? 0 : requestAnimationFrame(paint);
  };

  const size = () => {
    const sharp = Math.min(devicePixelRatio, 2);
    width = band.clientWidth;
    height = band.clientHeight;
    canvas.width = width * sharp;
    canvas.height = height * sharp;
    ctx.setTransform(sharp, 0, 0, sharp, 0, 0);
    cancelAnimationFrame(playing);
    playing = 0;
    if (near) paint(performance.now());
  };
  size();
  new IntersectionObserver(([entry]) => {
    near = entry.isIntersecting;
    if (near && !playing) paint(performance.now());
  }, { rootMargin: '25% 0px' }).observe(band);
  addEventListener('resize', size);
  still.addEventListener('change', size);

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

  let reading = false;
  const unfold = () => reading && jots.forEach(({ line, typed, rest, packed }) => {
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
  new IntersectionObserver(([entry]) => {
    reading = entry.isIntersecting;
    if (reading) repack();
  }, { rootMargin: '50% 0px' }).observe($('.jots'));
  document.fonts.ready.then(() => reading && repack());
  addEventListener('scroll', unfold, { passive: true });
  addEventListener('resize', repack);
  still.addEventListener('change', unfold);

  document.documentElement.classList.add('js');
  document.querySelectorAll('.holes circle, .apps li').forEach((one) => {
    one.style.setProperty('--i', [...one.parentNode.children].indexOf(one));
  });
  const arrivals = new IntersectionObserver((entries) => entries.forEach((entry) => {
    if (!entry.isIntersecting) return;
    entry.target.classList.add('seen');
    arrivals.unobserve(entry.target);
  }), { rootMargin: '0px 0px -12% 0px', threshold: 0.2 });
  document.querySelectorAll('.apps, .step, .steps img, .jots, .answer').forEach((one) => arrivals.observe(one));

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
