# Stage 2, part 4: less typing

Follows [the main design](2026-12-23-money-app-design.md) and [stage 2, part 1](2026-12-23-stage2-calendar-and-stats-design.md). Their money rules, colours and wording apply here too.

## Why

Rent, a subscription or a weekly payment is the same entry every time, and much of the rest was typed before with the same note, category and account. MyMoney makes you type all of it again. A salary or payment you forget to add also makes a balance wrong.

This part adds three things: entries that repeat by themselves, a copy of an old entry, and a list to add from.

**It fails if** a repeating entry is added twice, one you deleted comes back, or anything else is saved without you tapping Save.

## Ways to do it

**When a repeating entry comes due:**

| Way | For | Against |
|---|---|---|
| **Add it by itself (chosen)** | Nothing to do. Works like Money Manager, and like EMI instalments here | A late salary shows before it arrives |
| Ask first | Balances never run ahead of the bank | One more thing to do. A forgotten one makes a balance wrong |
| Choose for each one | Fits both | The most to build, and one more setting to understand |

**Bookmarks:**

| Way | For | Against |
|---|---|---|
| **Starred and often used (chosen)** | Useful from the first day | The often used part changes over time |
| Only starred | Short and fixed | Empty until you star something |
| None | Least to build | You first have to find the old entry |

## Repeating entries

```
 New entry                    (star)  (x)
        Expense | Income | Transfer | Refund
                  ₹12,000
 [ Rent ] [ Blue Bank ] [ Today ] [ Every month ]
 Note: Flat rent
 Next one: 23 Jan 2027
```

1. **Setting it up.** The add screen has a "Repeat" chip, and the card of an old entry has a "Repeat" button. Expenses, income and transfers can repeat. A refund can't, and an EMI already does.
2. **How often.** Every day, Monday to Friday, Saturday and Sunday, every week, 2 weeks or 4 weeks, every month, the last day of the month, every 2, 3, 4 or 6 months, and every year. This is Money Manager's list.
3. **Short months.** One that started on the 31st comes on the last day of a shorter month, and on the 31st again after that.
4. **The next day** is shown before saving, and you can pick a later one. The repeat then counts from that day. It is always after today: nothing is filled in for days gone by, because those entries may already be there. You can also pick the last day, for something that ends. The form then says how many there will be, and after the last one the repeat is gone. A subscription has no last day, because it goes on until it is cancelled.
5. **It is added on its day,** or the next time the app opens after it. Missed days are all added, each on its own date. The app then says so once, such as "Rent added" or "3 repeating entries added".
6. **It is a normal entry** in lists, totals, stats, search and card bills, with a small repeat sign. Future ones aren't listed among the entries.
7. **Changing one** changes only that one. **Changing the repeat** (amount, account, category, note, how often, next day) counts from the next one on. Earlier ones stay as they are.
8. **Deleting one** removes only that one, and it doesn't come back by itself. The message says when the next one comes.
9. **"Stop repeating"** keeps everything already added. It can be undone.
10. **Balances.** On the day you confirm a balance, a repeating entry of that day counts as already in it. The confirm screen lists it, so it can be left out if the bank hasn't processed it.
11. **Budget.** Repeating expenses still due this month are kept aside, as EMI instalments are, so "left" and "safe per day" stay honest. Family accounts stay out.
12. **Streaks.** One that was added by itself neither ends a streak nor answers the day, like an instalment. The first one, which you add yourself, counts like any other entry.
13. **Hidden accounts.** Nothing is added while the account is hidden, and nothing is caught up when it is shown again. An account or category that a repeat uses can't be deleted, as with entries.
14. **Importing again.** Money Manager may have added the same repeating entry. A row with the same day, kind, account and amount as one this app added by itself counts as already here.

**Where to find them:** "Repeating entries" in Settings lists them with the next one first. In Entries, the current month shows one line above the days, such as "Still to come this month: 2, ₹13,000", which opens the same page. Without repeats the line isn't there.

Money Manager's export doesn't say which entries repeat, so each one has to be set up once: find it with search, then tap "Repeat".

## Copy

- The card of an entry has a "Copy" button. It opens the add screen with everything filled in: kind, amount, fee, accounts, category, note and description.
- The date is today, or the day chosen on the calendar.
- Nothing is saved until you tap Save.
- A hidden account is left empty, so you choose another. "Already in that balance?" is asked again where needed.
- An EMI, its instalments and its purchase can't be copied. The copy of a repeating entry doesn't repeat.

## Quick add

```
 Quick add                           (x)
 ( Find something you added before )

 Starred
   Bus ticket     Travel · Cash       ₹40
   Gym            Health · Blue Bank ₹900

 Often used
   Vegetables     Food · Cash
   Milk           Food · Cash
   Petrol         Travel · Red Card
```

1. **The star on the add screen** opens this list. Tapping a row fills in the add screen. You check it, then save.
2. **Starred** ones are those you star on the card of an entry. They fill in everything, with the amount, and stay in the order you starred them. Deleting or changing the entry doesn't change the star. A swipe removes one, with Undo.
3. **Often used** needs no setting up: the same kind, note, category and accounts at least twice in the last 90 days, at most 8. Recent use counts more than old use. The amount stays empty, because it usually differs.
4. **The field** finds everything added in the last 90 days, also what was added only once. A short list alone misses most of what was typed before.
5. "Often used" and the field leave out repeating entries, EMI, and anything on a hidden account. What is starred isn't listed twice.
6. **Typing a note still suggests notes only.** It never fills in a category, account or amount.

**Typing over an amount.** When Copy or a star filled in the amount, the first digit you type replaces it. An operator such as + continues from it.

## Not in this part

- **An end date for a repeat.** "Stop repeating" does it.
- **Asking first, or a reminder before a repeating entry.** Both can be added later without changing what is stored now.
- **Finding repeats by itself** in old entries.
- **Changing all earlier entries of a repeat at once.**
- **Copying or repeating several entries at once.**
- **Folders or your own order for starred ones.**

## What is stored

- **Repeat:** what it adds, how often, the day it counts from, and the last day it has dealt with. That last day is why a deleted one doesn't come back.
- **Entry:** which repeat added it. Its ID is made from the repeat and the day, so adding it twice can't make a double.
- **Star:** its own copy of kind, amount, fee, accounts, category, note and description.
- "Often used" is worked out from the entries.
- Backups include repeats and stars, and older backups still open. The Excel and CSV exports stay the same.

## Build order

1. **Repeat rules** in `MoneyCore`, tests first: every interval, short months, 29 February, missed days, a moved next day, a deleted one, budget, streaks and balances.
2. **Storing** repeats and stars, adding what is due, backup, and importing again.
3. **Screens for repeating:** the chip, the entry card, the list and the line in Entries.
4. **Copy and Quick add,** with their rules tested first.

All four steps were built on 23 Dec 2026.

## Checks

- Every rule above has a test.
- Data saved by today's version opens in the new one with nothing lost. Tested on a copy before it goes on the iPhone.
- Opening the app several times on one day, after a week away, after midnight, and after restoring an old backup never adds anything twice.
- Adding something from the list takes four steps: +, star, the row, Save. Often used ones also need the amount.
- 10,000 entries: the list opens without a wait in the simulator.
- Every page in light, dark and very large text, and with VoiceOver labels.
- On your iPhone: set up one real repeating entry and see it arrive on its day. Only you can do this one.
