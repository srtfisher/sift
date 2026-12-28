/** An easter egg for visitors on Windows, where Sift doesn't run. Add ?windows to the address to see it anywhere. */
if (/Windows/.test(navigator.userAgent) || new URLSearchParams(location.search).has('windows')) {
  const LINES = [
    ['Sift.exe', 'Sift.exe was never made. You’re on Windows, and Sift only runs on a Mac.'],
    ['Sift.exe (Not Responding)', 'We understand. It’s still a Mac app.'],
    ['Are you sure?', 'You’re very persistent. You’d like Sift. It writes that sort of thing down.'],
    ['Task Failed Successfully', 'That was the last window. Do you know anyone with a Mac?'],
  ];
  let open = [];

  const close = () => {
    open.forEach((box) => box.remove());
    open = [];
  };

  const show = () => {
    const depth = open.length;
    const [title, line] = LINES[depth];
    const box = document.createElement('div');
    box.className = 'oops';
    box.setAttribute('role', 'dialog');
    box.setAttribute('aria-labelledby', `oops-${depth}`);
    box.setAttribute('aria-describedby', `oops-line-${depth}`);
    box.style.setProperty('--depth', depth);
    box.innerHTML = `
      <div class="oops-bar"><b id="oops-${depth}">${title}</b><button type="button" aria-label="Close">×</button></div>
      <div class="oops-body"><i aria-hidden="true">!</i><p id="oops-line-${depth}">${line}</p></div>
      <div class="oops-actions"><button type="button">OK</button></div>`;
    box.querySelectorAll('button').forEach((button) => button.addEventListener('click', close));
    if (depth < LINES.length - 1) {
      const more = document.createElement('button');
      more.type = 'button';
      more.textContent = 'Not OK';
      more.addEventListener('click', () => {
        more.disabled = true;
        show().querySelector('.oops-actions > :last-child').focus();
      });
      box.querySelector('.oops-actions').append(more);
    } else {
      box.querySelector('.oops-actions').insertAdjacentHTML('beforeend', '<a href="https://www.wikihow.com/Make-Friends" target="_blank" rel="noopener">How to make friends</a>');
    }
    document.body.append(box);
    open.push(box);
    return box;
  };

  addEventListener('keydown', (event) => { if (event.key === 'Escape') close(); });
  setTimeout(show, 1500);
}
