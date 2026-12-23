# Stage 2, part 1: calendar, months and stats

Follows [the main design](2026-12-23-money-app-design.md). Its money rules, colours and wording apply here too.

## Why

Money Manager shows a month as a calendar, a year as a list of months, and spending as a pie. MyMoney only has the daily list, so questions such as "which week was expensive?" or "how much goes to food?" still need the old app. After this part they don't.

## Order of stage 2

| Part | What |
|---|---|
| **1. Calendar, months, stats** | This document |
| **2. Cards on time** | Statement and due day per card, amount due, reminders to pay and to confirm balances. [Its design](2026-12-23-stage2-cards-on-time-design.md) |
| 3. Search and filters | Find by note or amount; filter by account, category and dates. [Its design](2026-12-23-stage2-search-design.md) |
| 4. Less typing | Repeating entries such as salary, copy an entry, bookmarks. [Its design](2026-12-23-stage2-less-typing-design.md) |
| 5. Extras | Check a bank statement, amounts in other currencies, photos. Tags and a month start day are left out for now. [Its design](2026-12-23-stage2-extras-design.md) |

Each part gets its own short design. The order of 3 to 5 can still change.

## Ways to show the split

| Way | For | Against |
|---|---|---|
| **Ring with a list (chosen)** | Closest to the pie in Money Manager, shows the split at a glance | Similar slices are hard to compare, so the list gives exact amounts |
| Bars in one colour | Easier to compare | Less like the old app |

## Entries: Days, Calendar, Months

A switch under the month's name changes the view. The app remembers the last one used.

**Calendar**
- One month, Monday first. Saturday is blue and Sunday red, as in the daily list. Today is marked in purple.
- Each day shows money in (green) and money spent, in whole rupees without the sign. The exact amounts are in the list below.
- Tapping a day shows its entries under the calendar, in the same rows as the daily list. This month starts on today.
- With a day chosen, + adds an entry on that day.
- With very large text, a day shows a dot instead of amounts. VoiceOver reads each day with its amounts.

**Months**
- One year, newest month first, with income, spent and the difference for the year on top.
- Tapping a month opens its weeks. This month starts open.
- A week only counts its days inside that month, so the weeks always add up to the month. The first and last week can be shorter than seven days.
- Tapping a week opens the daily list at that week.

## Stats

A fourth button in the bottom bar.

- **Period:** week, month, year, or any two dates. Arrows go back and forward. It starts on this month.
- **Spending or income:** one switch for the whole page.
- **Ring:** the total in the middle. The five biggest categories have a colour and the rest are grey.
- **List:** every category, biggest first, with emoji, share and amount.
- **Each month:** the last 12 months as columns, with the chosen one in purple. Tapping a column goes there. For a week it shows 12 weeks, for a year the years with entries, and for two dates nothing.
- **Paid from:** how much went from banks and cash, and how much on cards, as in Money Manager's Summary. Only for spending.
- **Notes:** the same period by note, with how often and how much. Can be sorted by either. Spellings that differ only in capitals count as one note, and "(5/6)" endings are left off, as in the note suggestions.

Tapping a category opens its page: the total, the 12 columns for that category, its sub-categories, and its entries. Tapping a note shows its entries.

## Rules

1. **Same numbers everywhere.** A month in Stats, in Months, in Calendar and on Home is the same amount: family accounts stay out, a refund lowers its category in the period it arrives, an EMI counts one instalment at a time, and a transfer only counts its fee.
2. **The list adds up to the total.** Spending without a category and transfer fees get their own rows.
3. **More refunded than spent** in a category shows as a minus amount at the end of the list. It is left out of the ring, and the shares are those of the other categories.
4. Shares are whole percentages. Less than one shows as "<1%", and nearly everything as ">99%".
5. A sub-category counts in its main category.
6. Weeks run from Monday to Sunday.

## Ring colours

Tested for colour blindness in this order. The emoji, name and amount always stand next to a colour, so colour is never the only clue.

| | 1 | 2 | 3 | 4 | 5 | Rest |
|---|---|---|---|---|---|---|
| Light | `#5227E7` | `#EB6834` | `#1BAF7A` | `#EDA100` | `#E87BA4` | `#C9C9C9` |
| Dark | `#8468F5` | `#D9692F` | `#199E70` | `#C98500` | `#D55181` | `#4A4A4A` |

Colours go by size, as in the old app, so a category can have another colour next month.

## Not in this part

- **A Summary page like Money Manager's:** its budget is on Home, its bank and card split is in Stats, its export is in Settings, and its repeating entries come with part 4. A [month summary](2026-12-23-month-summary-design.md) with what changed and where to save came later the same day.
- **A budget page inside Stats:** it stays one tap away on Home.
- **Stats for family accounts:** their entries are on each account's page. Search, in part 3, adds them up for any dates.

## Build order

All four steps were built on 23 Dec 2026. Steps 3 and 4 went in together, because the lists in Stats open the pages of step 4.

1. **Totals for any dates** in `MoneyCore`: periods, per category, note and account type. Tests first, including a refund bigger than the spending, fees, no category, EMI, family, weeks across two months, a leap year and a year without entries.
2. **Calendar and Months** in Entries.
3. **Stats page** with ring, list, columns and "Paid from".
4. **Category page and Notes.**

## Checks

- The real export gives the same days, weeks, months, categories and notes as the Money Manager screenshots. Only the results stay on this Mac, in `Private/`.
- Every page in light, dark and very large text, and with VoiceOver labels.
- Opening Stats with 10,000 entries has no visible delay.
