/** One sheet of notes that changes three ways: rewritten on request, fitted to a kind of call, or opened as files. */
{
  const ways = [...document.querySelectorAll('.way')];
  const views = [...document.querySelectorAll('.view')];
  const pick = (all, index) => all.forEach((one, i) => one.classList.toggle('on', i === index));

  const send = document.querySelector('.request button');
  const drafts = [...document.querySelectorAll('.asking .stack > *')];
  let touched = false;
  const rewrite = (done) => {
    pick(drafts, done ? 1 : 0);
    send.textContent = done ? 'Undo' : 'Send';
  };
  send.addEventListener('click', () => {
    touched = true;
    rewrite(send.textContent === 'Send');
  });

  const buttons = ways.map((way, index) => {
    const heading = way.querySelector('h3');
    const button = document.createElement('button');
    button.type = 'button';
    button.textContent = heading.textContent;
    button.setAttribute('aria-pressed', String(index === 0));
    heading.replaceChildren(button);
    button.addEventListener('click', () => {
      touched = true;
      pick(ways, index);
      pick(views, index);
      buttons.forEach((one, i) => one.setAttribute('aria-pressed', String(i === index)));
    });
    return button;
  });

  document.querySelectorAll('.chips').forEach((chips) => {
    const all = [...chips.children];
    const pages = [...chips.nextElementSibling.children];
    all.forEach((chip, index) => chip.addEventListener('click', () => {
      pick(pages, index);
      all.forEach((one, i) => one.setAttribute('aria-pressed', String(i === index)));
    }));
  });

  const watcher = new IntersectionObserver(([entry]) => {
    if (!entry.isIntersecting) return;
    watcher.disconnect();
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    setTimeout(() => { if (!touched) rewrite(true); }, 2800);
  }, { threshold: 0.6 });
  watcher.observe(document.querySelector('.sheet'));
}
