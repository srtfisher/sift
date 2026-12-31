import type { Meta } from './vault'

export type Sample = { id: string; meta: Meta; notes: string; transcript: string }

const DAY = 24 * 60 * 60 * 1000

function at(daysAgo: number, hour: number, minute = 0): number {
  const date = new Date(Date.now() - daysAgo * DAY)
  date.setHours(hour, minute, 0, 0)
  return date.getTime()
}

const people = (...names: string[]) => names.map(name => ({ name }))

/** Made-up meetings, used to show what a synced library looks like before there is one. */
export function samples(): Sample[] {
  return [
    {
      id: '5f0c1c5e-2f0b-4d5e-9b1a-0000000000a1',
      meta: {
        title: 'Northwind website launch',
        started_at: at(0, 14),
        duration_minutes: 32,
        app: 'Zoom',
        attendees: people('Priya Shah', 'Marcus Lane', 'Ellie Park', 'Sam Reyes'),
        location: null,
        tags: ['northwind', 'website-launch'],
        has_open_items: true,
        snippet: 'The new Northwind site goes live on Friday if testing wraps up by Thursday afternoon.',
      },
      notes: `The new Northwind site goes live on Friday if testing wraps up by Thursday afternoon. We agreed on a rollback plan, but still need someone to cover the weekend.

## Your action items

- [ ] Send the revised budget to Priya (due Wednesday)
- [ ] Confirm who’s on call this weekend
- [x] Share the staging link with the client

## Decisions

- Launch on **Friday** morning so the team can watch traffic all day.
- Keep the old homepage at a hidden address for two weeks.

## Everyone else

- [ ] **Marcus:** Finish testing by Thursday afternoon
- [ ] **Priya:** Confirm the launch date with the client

## Open questions

- Who covers the weekend?
`,
      transcript: `**Priya Shah** 0:08
Are we still on for Friday? The client wants to send a newsletter that afternoon.

**Marcus Lane** 0:22
Yes, as long as we get through testing by Thursday afternoon. I’ll take that.

**You** 4:12
Let’s go in the morning. That gives us all day to watch traffic. I already sent the staging link over.

**Ellie Park** 9:36
Can we keep the old homepage somewhere hidden for two weeks in case we need it?

**Sam Reyes** 9:48
Sure. I’ll set that up today.

**Priya Shah** 21:07
I’ll confirm the date. Could I get the revised budget by Wednesday?

**You** 31:18
Absolutely. I’ll also find out who can cover the weekend.
`,
    },
    {
      id: '5f0c1c5e-2f0b-4d5e-9b1a-0000000000a2',
      meta: {
        title: 'Daily standup',
        started_at: at(0, 9, 30),
        duration_minutes: 14,
        app: 'Slack',
        attendees: people('Alex Kim', 'Sam Reyes', 'Ellie Park'),
        location: null,
        tags: ['team'],
        has_open_items: false,
        snippet: 'The new search is ready for a team trial.',
      },
      notes: `The new search is ready for a team trial. Sam fixed the last import bug and Ellie is checking keyboard navigation today.

## Your action items

- [x] Try a search across two workspaces

## Decisions

- Keep the new search internal until Monday.

## Everyone else

- [ ] **Ellie:** Test keyboard navigation in Safari
`,
      transcript: `**Sam Reyes** 0:15
Imports are passing now. Search is ready to try.

**Ellie Park** 8:12
I’ll check keyboard navigation in Safari.

**You** 12:48
Let’s keep this internal until Monday. I’ll try searching across workspaces.
`,
    },
    {
      id: '5f0c1c5e-2f0b-4d5e-9b1a-0000000000a3',
      meta: {
        title: 'Mobile app roadmap',
        started_at: at(1, 15),
        duration_minutes: 45,
        app: 'Google Meet',
        attendees: people('Ellie Park', 'Alex Kim'),
        location: null,
        tags: ['mobile', 'planning'],
        has_open_items: true,
        snippet: 'The first mobile beta will focus on reading notes offline.',
      },
      notes: `The first mobile beta will focus on reading notes offline. Editing can wait until we know how often people use the app on the go.

## Your action items

- [ ] Invite five customers to the beta
- [ ] Draft the welcome email

## Decisions

- Start with read-only access on iOS.
- Measure repeat visits over the first two weeks.

## Everyone else

- [ ] **Alex:** Prepare the first TestFlight build
`,
      transcript: `**Ellie Park** 1:20
Every person I talked to wanted their notes on the train.

**Alex Kim** 12:04
Read-only offline access is doable for the first build.

**You** 41:50
I’ll invite five customers and write a short welcome email.
`,
    },
    {
      id: '5f0c1c5e-2f0b-4d5e-9b1a-0000000000a4',
      meta: {
        title: 'Q1 budget review',
        started_at: at(2, 13),
        duration_minutes: 50,
        app: 'Zoom',
        attendees: people('Priya Shah', 'Sam Reyes'),
        location: null,
        tags: ['finance', 'planning'],
        has_open_items: true,
        snippet: 'We have room for two more contractors next quarter.',
      },
      notes: `We have room for two more contractors next quarter if we renew our software licenses at the current rate.

## Your action items

- [ ] Check the renewal quote against last year’s invoice

## Decisions

- Wait for the final quote before opening both roles.

## Everyone else

- [ ] **Priya:** Update the hiring forecast
`,
      transcript: `**Priya Shah** 1:52
We can make two hires work at the current rates.

**You** 38:14
I’ll check the invoice before we open the roles.
`,
    },
  ]
}
