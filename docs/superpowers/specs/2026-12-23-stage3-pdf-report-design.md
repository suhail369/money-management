# Stage 3: PDF report

Follows [the main design](2026-12-23-money-app-design.md) and [stage 2, part 1](2026-12-23-stage2-calendar-and-stats-design.md). Their money rules, colours and wording apply here too.

## Why

Stats shows where the money went, but only on the iPhone. A report can be kept, printed, or given to someone who doesn't have the app. Excel and CSV stay for working with the numbers.

## Ways to fill it

| Way | For | Against |
|---|---|---|
| **Choose each time (chosen)** | One report for keeping and one for passing on, from the same screen | Two switches to look at |
| Summary only | Always short | Nothing can be looked up in it |
| Always everything | Nothing to choose | Long, and it shows balances to whoever gets it |

## The screen

```
 PDF report                          x

 [ Week | Month | Year | Dates ]
  <        November 2026          >

  Every entry                    [on]
  Accounts and balances         [off]

 (          Make the report         )
```

- **Opening it:** "PDF report" in Settings, Backup and export. Stats has a share button that opens it with the period shown there.
- From Settings it starts on the last full month, or on this month when that one is empty.
- Both switches are remembered. The first time, entries are on and balances are off.
- **The finished report opens in the app first.** From there it can be shared, printed or saved, so nothing is passed on unseen.

## The pages

White A4, also when the iPhone is in dark mode. Each page has its number, and the last line says when the report was made.

**1. Summary, always there**
- Spent, income, and what is left over.
- The budget, for a month that has one.
- The ring with every category, its share and amount. The colours are those of Stats.
- Columns: the 12 months up to the chosen one, the 12 months of a year, or 12 weeks. None for two dates.
- Paid from banks and cash, or with cards.
- The ten biggest notes, with how often.
- Income by category.

What doesn't fit goes on the next page.

**2. Every entry, if switched on**
- By day, newest first, as in the daily list: weekday, date and the day's total, then note, category, account and amount.
- A description, an original amount in another currency, and an instalment's number are shown too. Photos aren't.
- A day that continues on the next page repeats its heading.

**3. Accounts and balances, if switched on**
- Each bank account, wallet and cash with its balance, and each card or shared limit with its dues and what is left.
- These are the figures of the day the report is made, not of the end of the period. The page says so.
- An account without a balance says "Not set yet".

## Rules

1. **Same numbers as Stats** for the same period. The entries in the report add up to the totals on its first page.
2. Transfers are listed but aren't spending. Only their fee is.
3. Family and hidden accounts follow the app: family stays out of every total and list, and a line says so when there are any. A hidden account has no balance in the report, but its entries count.
4. A period that isn't over says "so far, up to 23 Dec".
5. An empty period can't be made into a report. The button says there is nothing in it.
6. **Nothing personal is added:** no name in the report, its file name or its properties. The file is called "2026-11 MyMoney report.pdf".
7. The file isn't locked, and the screen says so. The app's own copy is deleted after sharing.
8. The words are real text, so they can be searched, copied and read aloud. Notes in Hindi or Arabic look right, but Apple's PDF maker doesn't keep all of their letters as text, so searching may miss them.

## How it is made

Pages are drawn by the same kind of views as the app's screens and written straight into the PDF. A trial on the Mac made 60 pages with emoji in 0.7 seconds, 1.8 MB, with sharp text that can be selected. The other ways were a web page turned into a PDF, which is harder to break into pages, and drawing each line by hand, which would need a second version of the ring and the columns.

What goes in, and where a page ends, is worked out in `MoneyCore`, so it can be tested without a screen.

## Not in this part

- **Locking the PDF with a code.** Useful for sending it to someone, and can be added later as a third choice.
- **A report made by itself every month.**
- **A report for one account, or for family.** Search shows their totals for any dates.

## Build order

1. What goes in and how it is split into pages, tests first.
2. The pages, the screen, and the way in from Settings and Stats.

Each step ends tested and pushed. Then the finished app goes on the iPhone.

Both steps were built on 23 Dec 2026. A year with 2,000 entries is 125 pages or less and takes about two seconds in the simulator. A description longer than 40 lines is cut off, so one entry never fills more than a page.

## Checks

- **Totals:** the same as Stats for a week, month, year and two dates, with a refund bigger than the spending, fees, EMI, no category, and family accounts.
- **Pages:** no entry lost or doubled at a page end, a day longer than a page, 40 categories, long notes, and large amounts.
- **Empty cases:** no budget, no income, no cards, no entries.
- **The PDF itself:** opened and looked at page by page, in light and dark mode, and its text and properties read back.
- **Speed:** a year with 2,000 entries on the iPhone, with the screen still answering while it is made.
- The new screen in light, dark and very large text, with labels for VoiceOver.
