# Stage 2, part 3: search and filters

Follows [the main design](2026-12-23-money-app-design.md) and [stage 2, part 1](2026-12-23-stage2-calendar-and-stats-design.md). Their money rules, colours and wording apply here too.

## Why

Years of entries came over from Money Manager, but MyMoney can only step through them month by month. Questions such as "when did I last pay the electrician?", "what was that ₹720?" or "how much went to food on this card this year?" need a search.

## Ways to do it

| Way | For | Against |
|---|---|---|
| **One search page (chosen)** | Words and filters work together, over all dates. The totals on Entries never change | A category can't be shown on the calendar |
| Search, and a separate filter on Entries | Closest to Money Manager. The filter also works on Calendar and Months | Two places to look. A filter you forget to clear makes a month's totals look wrong |

## The page

```
 Entries:  [ Days | Calendar | Months ]  (search)

 +-------------------------------------+
 | [ pizza                        x ]  |
 | (This year) (Account) (Food) (Type) |
 |                                     |
 | 4 entries             Newest first  |
 | Spent ₹1,480                        |
 |                                     |
 | December 2026                 ₹1,030|
 | 19 Sat                        ₹720  |
 |   Food    Pizza night         ₹720  |
 |           Blue Bank                 |
 | 10 Thu                        ₹310  |
 |   Food    Pizza and juice     ₹310  |
 |           Red Card                  |
 +-------------------------------------+
```

- **Opening it:** a round magnifier next to Days, Calendar and Months. An account's or card's page has one too, with that account already chosen.
- **Before you type:** the keyboard is open, and a short text says what can be searched. Nothing is listed until there is a word or a filter.
- **While typing:** the results follow every letter. Matching letters in a note are purple, as in the note suggestions.
- **Results** look like the daily list, under a heading for each month with its income and spending. Tapping an entry opens its details, or its EMI page. Coming back keeps the search, and a changed entry is updated in the list.
- **Order:** newest first, or biggest first. Biggest first is one list without months, and each entry shows its day.
- **Nothing found:** the page says so, and offers to clear the filters if any are on.
- Leaving the page clears the search. What you type isn't stored.

## What is found

1. **Words** are looked for in the note, the description, the category, its main category and the account names. Capitals and accents don't matter, and part of a word is enough.
2. **Several words** must all be there, in any order and in any of those places. "pizza red" finds a pizza paid with Red Card.
3. **A number also finds amounts.** "720" finds ₹720 and ₹720.50, "720.50" only the second. "₹1,500" and "1500" are the same. A number still finds notes such as "iPhone 15".
4. **Filters** narrow the result, and all of them must fit:

| Filter | Choices |
|---|---|
| Dates | Any date, this month, last month, this year, last year, or two dates |
| Accounts | One or more, including family and hidden ones. A transfer fits with either of its accounts |
| Categories | One or more. A main category includes its sub-categories. "No category" finds entries without one, but not transfers |
| Type | All, expenses, income, transfers or refunds |

5. Within one filter, any of the choices is enough: Food and Travel finds both.
6. A chip shows what was chosen, such as "Food" or "3 accounts". One tap clears all filters.

## What the totals count

They follow the money rules, so they agree with Entries and Stats:

- **Spent** is expenses and transfer fees, minus refunds. Something bought on EMI is listed, but only its instalments count.
- **Income** and **Moved** (transfers) are shown apart, and only when there are any.
- **Family accounts** are left out, and a line says so. When you choose a family account, they count. This also gives the family totals that Stats doesn't have.

## Not in this part

- **Changing many entries at once,** such as giving everything found another category. It needs its own confirmation and undo.
- **Amount ranges,** such as "above ₹5,000". Biggest first answers most of these.
- **Saved and recent searches.**
- **Filters on Calendar, Months or Stats.**
- **Tags.** They were left out of [part 5](2026-12-23-stage2-extras-design.md). If they are added later, they get their own filter.

## How it is built

- The rules go in `MoneyCore`, next to the ones for note suggestions, and both use the same letter matching.
- Every entry's searchable text is prepared once and again after a change, not for each letter. In a trial with 10,000 invented entries, preparing took 0.03 seconds and each search about 0.002 on the Mac.
- Nothing new is stored, so your data, backups and exports stay as they are.

## Build order

1. **Search rules and totals** in `MoneyCore`, tests first.
2. **The page:** field, results, totals and order.
3. **Filters:** dates, accounts, categories and type.
4. **The magnifier** on Entries and on the account pages.

All four steps were built on 23 Dec 2026.

## Checks

- Every rule above has a test, including accents, Hindi notes, two words in different places, a transfer found by its second account, a refund, EMI, a hidden account and an entry without a category.
- With only a month chosen, the totals equal that month in Entries. With a month and a category, Spent equals that category in Stats.
- 10,000 entries: the results keep up with typing in the simulator, and scrolling stays smooth.
- Every page in light, dark and very large text, and with VoiceOver labels.
- On your iPhone: search a note you know in both apps and compare. Only you can do this one.
