/** Small jokes that wait for the visitor to do something: type, leave the tab, or click the big question. */
{
  const REMARKS = [[1, 'You’re on mute.'], [14, 'Still on mute.'], [32, 'We can see you talking.'], [60, 'Try the chat.']];
  const pill = document.createElement('p');
  pill.className = 'muted';
  pill.setAttribute('role', 'status');
  document.body.append(pill);
  let typed = 0;
  let hiding = 0;

  addEventListener('keydown', (event) => {
    if (event.metaKey || event.ctrlKey || event.altKey || event.repeat || !/^[\p{L}\p{N}]$/u.test(event.key)) return;
    typed += 1;
    const remark = REMARKS.findLast(([from]) => typed >= from)[1];
    if (pill.textContent !== remark) pill.textContent = remark;
    pill.classList.add('shown');
    clearTimeout(hiding);
    hiding = setTimeout(() => pill.classList.remove('shown'), 2500);
  });

  const title = document.title;
  let returning = 0;
  document.addEventListener('visibilitychange', () => {
    clearTimeout(returning);
    document.title = document.hidden ? 'you froze' : 'can you hear me now?';
    if (!document.hidden) returning = setTimeout(() => { document.title = title; }, 1500);
  });

  const heading = document.querySelector('#ask-title');
  const answer = document.querySelector('.answer');
  const [reply, source] = answer.children;
  const ASKED = [
    [heading.textContent, reply.textContent, source.textContent],
    ['What did I agree to on Friday?', 'All of it.', 'From your call on Friday, Quick sync'],
    ['Who is Greg, and why is he here?', 'Nobody knows.', 'From 14 calls, all with Greg'],
    ['Why was I in that meeting?', 'You said “sounds good” in March.', 'From your call on March 3, Quick question'],
    ['When did we decide that?', 'You didn’t. You ran out of time.', 'From your call on Monday, Decision meeting'],
    ['What was Dave trying to say?', 'He was on mute.', 'From your call on Thursday, all 41 minutes of it'],
  ];
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = heading.textContent;
  heading.replaceChildren(button);
  answer.setAttribute('aria-live', 'polite');

  let asked = 0;
  button.addEventListener('click', () => {
    asked = (asked + 1) % ASKED.length;
    [button.textContent, reply.textContent, source.textContent] = ASKED[asked];
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return;
    answer.animate(
      [{ opacity: 0, transform: 'scale(.85) rotate(2deg)' }, { opacity: 1, transform: 'none' }],
      { duration: 500, delay: 250, fill: 'backwards', easing: 'cubic-bezier(.34, 1.56, .64, 1)' },
    );
  });

  const head = 'font: 700 20px system-ui; color: #c93321';
  const label = 'font-weight: 700';
  console.log(
    `%cNotes: your visit to Sift

%cSummary%c
You came to look at a website. You are now looking at how it was made.

%cDecisions%c
None.

%cAction items%c
You: close the inspector by end of day.
Sift: pretend this never happened.

%cOpen questions%c
Is this what you do on calls?

The rest is at https://github.com/srtfisher/sift`,
    head, label, '', label, '', label, '', label, '',
  );
}
