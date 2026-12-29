# How Sift knows who's talking

Sift doesn't recognize anyone by the sound of their voice, and it keeps no voiceprints. It tells the voices on a call apart, then uses other clues to work out whose each one is.

## Telling voices apart

Sift records your microphone and the sound of the call separately, so it knows which side is yours. On your Mac, it splits the call's sound into voices it can't name yet. They show up as "Speaker 1" and "Speaker 2", or as "Them" when there is only one.

## Putting names to them

During a call, Sift uses the first of these that gives an answer:

1. **Who is unmuted in Zoom.** If you allow **Settings… → Use Zoom's names**, Sift checks Zoom's window about twice a second. When only one other person is unmuted, what the call plays is theirs. Once a voice has been heard that way for two seconds, and at least 80% of that time points to the same person, it keeps their name even after others unmute. Zoom has to be showing everyone.
2. **Your calendar.** If the event has one other guest and Sift hears one other voice, it uses the guest's name.
3. **What people say.** Otherwise, Sift sends the transcript so far and the guests' names to Claude or ChatGPT, which looks for things like introductions and people answering to their name. It is told to leave out anyone it isn't sure of. This happens only while the live transcript is open, at most about once a minute.

When a voice gets a name, everything it said earlier gets the name too. That is why "Speaker 2" can turn into a name partway through a call.

## After the call

Sift tells the voices apart again from the whole recording, which is more accurate than doing it live. It uses what it saw in Zoom, and then Claude or ChatGPT names anyone left from the conversation while writing your notes. Names worked out from the calendar or the conversation during the call aren't carried over, so the finished transcript can differ from the live one.

## How names are written

Sift leaves out what people add to their name, such as a company, pronouns, job title, degree, device or emoji. It also puts "Last, First" in order, so "Shah, Priya (she/her) | Acme" becomes "Priya Shah". When it can't tell what is part of the name, as in "Garcia Lopez, Maria", it leaves the name alone. If you change a name in the list of guests, it stays there as you typed it.

## When it gets a name wrong

- Claude or ChatGPT can misread the conversation.
- If someone comes in place of the only guest on the event, they can get the guest's name.
- If two people share a microphone in Zoom, both can get the name on that account.
- During a call, Sift tells up to four other voices apart.

See [Privacy](privacy.md) for what is sent and when, and [Troubleshooting](troubleshooting.md) if names don't show up. The code is in `core/src/voices.rs`, `app/Sources/SiftKit/LiveNames.swift` and `app/Sources/SiftKit/ZoomPeople.swift`.
