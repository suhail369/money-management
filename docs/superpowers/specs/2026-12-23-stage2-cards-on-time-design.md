# Stage 2, part 2: cards on time

Follows [the main design](2026-12-23-money-app-design.md) and [stage 2, part 1](2026-12-23-stage2-calendar-and-stats-design.md). Their money rules, colours and wording apply here too.

## Why

MyMoney knows what is owed on every card, but not when it has to be paid. With several cards, each with its own dates, one late payment costs a fee and interest. After this part, Home shows which bill is next, and the iPhone reminds you before it is due.

The same reminders keep balances right: once a month the app asks you to compare its figures with your bank apps.

**It fails if** a reminder comes for a bill that is already paid, or doesn't come for one that isn't.

## Ways to know the amount

| Way | For | Against |
|---|---|---|
| **Add up what was spent in the statement (chosen)** | No typing. Works for each card, also when cards share a limit. You can see the entries behind the amount | Misses fees and interest, so the real amount can be typed instead |
| Type each bill | Always exact | 6 or 7 amounts a month |
| Only due dates | Simplest | Doesn't say how much to keep ready |
| Work back from the limit used | Would include fees | Cards that share a limit have one figure together, and banks block EMI differently |

## The rules

1. **Two days per card.** The statement day and the due day, as printed on the statement. In a shorter month, day 29, 30 or 31 becomes the last day. A due day that isn't after the statement day falls in the next month: statement on the 20th and due on the 8th means the 8th of the month after.
2. **What is in a bill.** Everything on that card from the day after the last statement up to and including the statement day: spending, EMI instalments and cash taken out, minus refunds. The full price of an EMI purchase never counts, only its instalments. Each card has its own bill, also when it shares a limit.
3. **The bank is right.** You can change the amount and the due date of one bill. What you type replaces what the app worked out, until you remove it. The amount can be below zero, after a refund or an early payment: choose "Bank owes me" instead of "I owe this".
4. **Payments.** Money moved to the card from the statement day on, until the day before the next one, pays that bill. The statement day itself counts, because a bill is often paid the day it arrives. A payment started from a bill always counts for that bill. A refund after the statement goes into the next bill.
5. **Paid** means the payments cover the bill, or you said so. If you pay less than the app worked out, it asks "Was that the whole bill?", because its amount can be a little off. If not, the bill shows what is left.
6. **"Already paid"** ticks off the bill and changes no balance. It is for a payment your confirmed figures already include. It can be undone.
7. **Late** starts the day after the due day.
8. **Nothing to pay.** A bill of zero or less isn't shown as due and gives no reminder. One below zero shows its amount with a minus. The app doesn't take it off the next bill by itself, see rule 10.
9. **Only the latest bill counts.** When a new statement comes, the earlier bill leaves the list. If it wasn't marked as paid, the new bill says "₹2,180 of the bill before wasn't marked as paid", with "It was paid" and "Add it". Nothing is added without asking. Paying the amount the app worked out doesn't end this question, because that amount leaves the earlier bill out.
10. **Too high is safer than too low.** Money paid above the bill isn't taken off the next one by itself.
11. **No false start.** Bills begin when you enter a card's days. If the latest bill's due day has already passed by then, it counts as paid.
12. **Other figures stay the same.** Card dues, limit used, budget and spending don't change. Card dues remain everything owed so far; a bill is the part with a date.
13. **Family and hidden cards.** A family card has its own bills and reminders, marked "Family", outside "Still to pay". A hidden card has none.

## Screens

**Home:** "Due soon", between card dues and the budget. The three unpaid bills due first, with the day and amount. Late is red, three days or less is amber. "All bills" opens the list. With nothing due the section is gone. Until the first card has its days, one row offers to add them, and can be closed.

**Card bills:** the total still to pay, then five groups: to pay, nothing to pay (when the bank owes you), statement not out yet (with the amount so far), paid, and days not set.

**One card:** its bill on top, with the due day, "Pay bill", "Already paid" and "Change". Below it the entries in the bill, then the next bill so far. On a shared limit each card has its own bill.

**Pay bill:** the screen that exists, with the amount left already filled in. It records the payment from your bank account to the card, so both figures stay right.

**Statement and due days:** in each card's own form, and on one screen with all cards, so all can be done in one go.

## Reminders

A new page in Settings.

- **Card bills:** 3 days before and on the due day, at 9 am. The number of days, the due-day reminder and the time can be changed.
- **Check my balances:** once a month, on the 1st, at the same time. Opens the balances screen, now with the app's figure and when it was last confirmed, oldest first.
- Both are off until you turn them on. Only then does the iPhone ask for permission. If that was refused, the page says so and opens the iPhone's settings.
- A reminder names the card and the day, never an amount: others can see a lock screen, and the amount can change after the reminder is planned.
- Bills due on the same day share one reminder.
- Tapping a reminder opens the bill. With the lock on, Face ID comes first.
- A paid bill has no more reminders.

The reminders are planned on the iPhone, without a server or a paid Apple account. The app plans them again whenever an entry, bill or setting changes, and each time it opens: for the bill to pay and the next two statements, but only where there is something on them. The iPhone keeps 64 planned reminders per app, so only the 60 nearest are planned. Someone who doesn't open the app for months stops getting them.

## What is stored

- **Card:** statement day, due day, and the day they were first entered.
- **Bill:** only when you type an amount or due date, or mark it as paid. One per card and statement month, with an ID made from those two, so two devices can't make a double later.
- Everything else is worked out from the entries.
- Backups include both, and older backups still open. The Excel export gets the two days in its accounts sheet.

## Not in this part

- **Minimum due, interest and late fees.** Type the bank's amount when they are in it.
- **Paying from the app.** It records payments and doesn't move money.
- **Reading statements** from PDF, email or SMS.
- **Reminders for loans, rent or subscriptions.** Repeating entries come with part 4.

## Build order

1. **Bill rules** in `MoneyCore`, tests first: short months, a due day in the next month, 29 February, EMI, refunds, cards sharing a limit, part payments, typed amounts, an unpaid earlier bill, and days entered late.
2. **Storing** the days and bills, with backup and export.
3. **Screens:** the days, the bill on a card's page, the list, Home, and the pay screen.
4. **Reminders** and the monthly balance check.

All four steps were built on 23 Dec 2026.

## Checks

- Every rule above has a test.
- Data saved by today's version opens in the new one with nothing lost. Tested on a copy before it goes on the iPhone.
- For three cards, the app's bill is compared with the bank's latest statement. Only you can do this one. **Still open.**
- The planned reminders are checked for a paid bill, a changed bill, a hidden card and changed settings.
- Every page in light, dark and very large text, and with VoiceOver labels.
- A reminder arrives and opens its bill with the app open, closed and locked. Checked in the simulator, not yet on the iPhone.
- **Not known yet:** whether reminders still arrive after the free 7-day signing ends. This will be tried on the iPhone.
