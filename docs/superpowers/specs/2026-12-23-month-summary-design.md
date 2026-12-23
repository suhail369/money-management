# Month summary

Asked for on 23 Dec 2026: show what changed since last month, how much of the total the biggest spends make up, and where money could be saved, going by earlier months.

Follows [the main design](2026-12-23-money-app-design.md) and [stage 2, part 1](2026-12-23-stage2-calendar-and-stats-design.md). Their money rules, colours and text sizes hold here too.

## Approaches considered

1. **A page of its own, opened from Stats and from Home (chosen).** Stats keeps its ring and list, and the summary has room to explain itself.
2. **More sections inside Stats.** Nothing new to open, but Stats is long already, and suggestions would sit far below the ring.
3. **A notification or a PDF on the 1st.** Easy to miss, and it can't be tapped to see what is behind a figure.

## Where it is

- **Stats:** a card on top while a month and spending are shown. It opens the month chosen there.
- **Home:** a card during the first seven days of a month, for the month before. It can be closed, and comes back a month later.

## What it shows

1. **Spent**, and how much more or less than the month before.
2. **What changed:** the five main categories that moved most, with both amounts. When one sub-category explains most of it, that is named. Tapping one opens its page.
3. **Biggest spends:** the biggest tenth of all spends, their part of what all spends cost, and the first five of them. From ten spends on. Refunds are not taken off here.
4. **Where you could save:** at most five ideas, the biggest first.

## Rules

1. **Same numbers as Stats.** Family accounts stay out, refunds lower their category, an EMI counts one instalment at a time.
2. **A month that isn't over is compared with the same days of the month before**, and the page says so. Otherwise every running month would look cheap.
3. **Ideas are only about avoidable spending:** the categories whose "ends my no-spend streak" switch is on. Payments in a category called subscriptions count too. The page says so and leads to the switches. Rent, bills, food and instalments never get a warning.
4. **Ideas need three full months** before the month shown. The very first month with entries doesn't count, because it usually began halfway. Up to six months are looked at.
5. **Nothing is predicted.** A running month only gets an idea when what is spent already is too much.
6. **Whole rupees.** What changed and the ideas leave out paise, and each difference is worked out from the figures shown, so they add up.

| Idea | When | What it could save |
|---|---|---|
| **Above usual** | The category had spending in at least half of the months before, and is now ₹500 and a fifth above its usual | The difference |
| **Lower before** | Not above usual, but bought at least five times, and an earlier month was ₹500 and a fifth lower | The difference |
| **Habit** | The same note at least six times in three full months and in two of them, ₹600 or more in all, in a category without an idea of its own | Half of it, per month |
| **Regular payments** | The same note and amount exactly once in each of three full months | Their sum, if they are stopped |

"Usual" is the middle one of the earlier months, so one expensive month doesn't change it. A single spend larger than a usual month in its category is a one-off, not a trend. It is left out of the first two ideas and named there.

## Not in this part

- Advice on investing or loans.
- A forecast for the rest of the month. The budget on Home does that.
- The summary inside the PDF report.

## Checks

- Built on 23 Dec 2026, tests first. The total of each month is the same as in Stats and on Home, also with real data. Only the results of that stayed on this Mac.
- Light, dark and very large text, on the smaller iPhone size too, and with VoiceOver labels.
- About a hundredth of a second for 4,000 entries.
