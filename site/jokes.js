/** Small jokes that wait for the visitor to leave the tab or click something they didn't expect to. */
{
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

  const talk = document.querySelector('.talk');
  const GOODBYES = [
    'bye, bye', 'okay, bye now', 'bye', 'take care, bye', 'oh, one more thing', 'sorry, you go', 'no, you go',
    'it can wait', 'okay, bye for real', 'bye', 'I think I’m supposed to end it', 'I can’t find the button',
    'bye', 'okay I think everyone’s here',
  ];
  const last = talk.lastChild;
  last.textContent = last.textContent.replace(/bye, bye\s*$/, '');
  const say = (index) => {
    const phrase = document.createElement('button');
    phrase.type = 'button';
    phrase.textContent = GOODBYES[index];
    talk.append(phrase);
    phrase.addEventListener('click', () => {
      phrase.replaceWith(GOODBYES[index]);
      if (index + 1 === GOODBYES.length) return;
      talk.append(' ', document.createElement('i'), ' ');
      say(index + 1).focus({ preventScroll: true });
    });
    return phrase;
  };
  say(0);

  const steps = document.querySelector('.steps');
  const optional = steps.children[1].querySelector('.step');
  const two = document.createElement('button');
  two.type = 'button';
  two.className = 'number';
  two.textContent = '2';
  two.setAttribute('aria-label', 'Skip step 2');
  optional.prepend(two);
  two.addEventListener('click', () => {
    if (steps.classList.contains('skipped')) return;
    const land = () => {
      steps.classList.add('skipped');
      document.querySelector('.how h2').textContent = 'Two steps. We did say it was optional.';
    };
    if (matchMedia('(prefers-reduced-motion: reduce)').matches) return land();
    two.animate(
      [
        { transform: 'none', easing: 'ease-in-out' },
        { transform: 'rotate(-14deg)', offset: .15, easing: 'ease-in-out' },
        { transform: 'rotate(10deg)', offset: .3, easing: 'cubic-bezier(.5, 0, .9, .5)' },
        { transform: `translate(5rem, ${innerHeight}px) rotate(300deg)` },
      ],
      { duration: 1300 },
    ).finished.then(land);
  });
}
