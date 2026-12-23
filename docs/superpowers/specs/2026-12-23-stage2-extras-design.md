# Stage 2, part 5: statements, other currencies, photos

Follows [the main design](2026-12-23-money-app-design.md) and [stage 2, part 1](2026-12-23-stage2-calendar-and-stats-design.md). Their money rules, colours and wording apply here too.

## Why

Balances are right only while every payment is in the app, and nothing tells you which one you forgot. A bank statement does. This part compares one with your entries and shows what is missing. It also keeps the original amount of something paid in another currency, and a photo of a bill with its entry.

**It fails if** a payment is added twice, a statement adds or removes something without you tapping Save, or photos make the app slower to open or the daily backup much bigger.

**Left out for now:** tags, because they weren't used in Money Manager, and a month that starts on another day than the 1st. That one changes how the budget, stats and every monthly total are counted, a risk without a gain while your month starts on the 1st. Both can still be added later.

## Ways to do it

**Adding what is missing from a statement:**

| Way | For | Against |
|---|---|---|
| **One at a time, in the usual add screen (chosen)** | Every row gets the right type, category and note. All existing checks apply | A few taps for each row |
| Tick rows and add them together | Fastest for a long list | A card bill or cash withdrawal goes in as spending, and then counts twice |
| Add everything by itself | Nothing to do | The same, and entries you never looked at |

**An amount in another currency:**

| Way | For | Against |
|---|---|---|
| **Rupees count, the original is kept (chosen)** | Totals, budget and balances work as they do now | You type the rate, or what the bank charged |
| Get rates from the internet | No typing | Needs an outside service, and your bank uses its own rate anyway |
| Accounts in other currencies | Right for money kept abroad | Every total then needs a rate. Far more to build |

**Photos in backups:**

| Way | For | Against |
|---|---|---|
| **Next to the daily backups, each saved once (chosen)** | Daily backups stay small | Restoring on a new iPhone may need one more step |
| Inside every backup | One file has everything | The app keeps 30 backups, so 30 copies of each photo |
| Not in backups | Least to build | A lost iPhone loses them |

## Check a statement

Opened from an account's or card's page, or from Settings > Import, where you choose the account first.

```
 ‹          Blue Bank statement
 1 Dec to 23 Dec, 41 rows

 Not in the app                       3
 05  Saturday
     NEFT SALARY NORTHWIND      +45,000
 09  Wednesday
     ATM CASH 0042                2,000
 12  Saturday
     SMS CHARGES                     18

 Not on the statement                 1
 20  Sunday
     Groceries · Food               640

 Already in the app                  38 ›
```

### The file

1. It reads CSV and other text files, web tables saved as `.xls`, and Excel `.xlsx`. Banks use all of these names loosely, so the app looks at the contents, not the ending.
2. Older Excel files, locked Excel files, and PDFs can't be read. The message says so and what helps: open the file in Numbers, export it as Excel, and choose that one. A statement that only comes as a PDF can't be checked in this part.
3. The table is found by its titles, so bank details above it and totals below it are skipped. The app needs a date and either one amount or separate money out and money in. A text and a balance are used when they are there.
4. **Which column is which?** opens when the titles aren't clear, and from a button when the app got it wrong. It shows the first rows, so you can see what you choose. The choice is remembered on this iPhone for files with the same titles.
5. Dates are read day first. If that is impossible for any row, the whole file is read the other way. The period on top shows what came out.
6. With a balance column, each amount must explain the change in balance. That shows which column is money out, and whether rows are missing.
7. A row that can't be read is listed with its number and the reason, as in the Money Manager import.
8. The file is read on the iPhone, never sent anywhere, and not kept.

### What counts as the same payment

1. Same account, same direction, and the same amount to the paisa. Text isn't compared, because banks write it their own way.
2. Each row and each entry is used once. Two equal payments need two entries.
3. The day may differ by up to 7 days, because cards and transfers often arrive later. The app makes many pairs with days as close as possible. When a payment comes back every week, it rather shows one as missing than pair all of them a week off.
4. Entries just outside the period can match too when they are at most 3 days from the row, but only when nothing inside fits it.
5. A transfer matches on both sides: money out of one account, money into the other. A transfer with a fee matches one row with both, or one row for each.
6. On a card, the full price of something bought on EMI and its instalments can each match a row.
7. **Already in the app** starts with the pairs whose days differ and shows both days. "Not the same" splits a pair and leaves all others as they are.
8. When few rows match although the account has entries in that period, the page asks whether this is the right account.

### What you can do

1. **Not in the app:** tapping a row opens the usual add screen, filled in with the day, amount and account. Money out starts as an expense and money in as income. On a card or loan, money in starts as a transfer, because it is usually the bill being paid. Change it to a transfer for a card bill or cash from an ATM, or to a refund.
2. The bank's text goes into the description, where search finds it. The note stays empty, so your note suggestions don't fill up with bank codes. Until you type one, lists show the bank's text.
3. No category is guessed. **Save, next** goes straight to the next missing row. Once saved, a row moves to "Already in the app".
4. **Not on the statement:** tapping an entry opens its card, to correct or delete it. It may be on the wrong account, or not processed yet. The app never removes one by itself. Only entries inside the period are listed.
5. A row you don't add simply stays in the list. It shows again the next time you check the same days.
6. A saved entry changes a balance by the usual rules: one from before the last confirmed balance changes nothing, and one from that same day asks "Already in that balance?".
7. For a bank account, the page also shows the last balance on the statement. If that is from today or yesterday, **Confirm balance** opens with it filled in.
8. These entries count as added by you, not as imported. A later import from Money Manager therefore leaves them alone.

## Amounts in another currency

```
 [Description]  [US$12.50]

 Paid in another currency
 Currency                  US dollar ▾
 Amount                          12.50
 Rate                  ₹88.40 for US$1
 In rupees                      ₹1,105
```

1. A **Currency** chip, last in the row of the add screen, opens this. The big amount stays in rupees, as everywhere.
2. You type the amount and either the rate or the rupees. The other one follows. When the bank's real charge arrives, correct the rupees.
3. The rate starts as the last one you used for that currency, and is empty the first time.
4. The currencies you used come first, then all others, with a search.
5. It works for expenses, income and refunds, not for transfers or EMI.
6. Changing the big amount later changes the rate and keeps the original. Removing the currency keeps the rupees.
7. The entry card shows "US$12.50 at ₹88.40". Lists show rupees only. Search finds the original amount and the currency's name or code.
8. Excel and CSV get two more columns at the end: original amount and original currency.
9. From now on, a Money Manager import fills this in as well. Entries imported earlier keep the line in their description.

## Photos

1. A **Photo** chip on the add screen takes a photo or picks from your library, up to 3 for each entry. iOS asks for the camera the first time. The library needs no permission, because the app only gets the photo you pick.
2. The entry card shows them small. Tapping one opens it full screen, where you can zoom, share or remove it.
3. Every photo is compressed before it is saved: at most 2,000 pixels on the long side, in the iPhone's own HEIC format. A 4.6 MB photo becomes about 100 KB, and tiny print on a bill reads as well as before. The place and other hidden details are removed. Sharing a photo makes a JPEG, because not every device opens HEIC.
4. They are stored apart from the entries and read only when an entry is opened, so the app opens as fast as before.
5. Copy, repeats and stars don't take the photo along.
6. Deleting an entry or a photo can be undone as usual. The picture itself goes the next time the app opens, unless an entry or the copy from before a restore still needs it.
7. **Daily backup:** the pictures go into a "MyMoney photos" folder next to the backup files, each one once. One that none of the kept backups needs is removed there too.
8. **Save a backup file** makes one file with the photos inside.
9. **Restoring a daily backup** takes pictures that are still on this iPhone or in the backup folder. If some are missing, it says how many and lets you choose the folder. Without them everything else still comes back.
10. Excel and CSV exports don't include photos, and Money Manager's own photos can't be imported, because its Excel file doesn't have them.

## Not in this part

- **Tags and a month start day.** See above.
- **PDF statements** and files from other money apps.
- **Suggested categories** for a row, and one category for many rows.
- **Repeats, Copy and stars in another currency.** They use the rupees.
- **A photo filter or sign in lists**, and reading the amount from a bill.

## What is stored

- Entry: the original amount in thousandths, because some currencies have three decimals, its currency code, and the IDs of its photos. The rate is worked out, so it can't disagree with the amounts. Something bought on EMI only gets photo IDs.
- Pictures: a table of their own with an ID and the picture, which SwiftData keeps as a separate file. iCloud sync can use the same table later.
- Statements: nothing. Columns you chose are a setting on this iPhone.
- Backups include the new fields, and older backups still open.

## Build order

1. Reading statement files: text, web table, Excel, columns, dates and amounts.
2. Matching and the statement page.
3. Amounts in another currency, with search, export and import.
4. Photos, then photos in backups.

All four steps were built on 23 Dec 2026.

Each step ends tested, pushed, and usable by itself. Real statements help with step 1: one from each bank and card, saved in the ignored `Private/` folder. Without them it is built against invented files in the usual layouts.

## Checks

- **Statement files:** comma, semicolon and tab files, quotes and line breaks inside a cell, amounts such as `1,20,000.50`, `500.00 Dr` and `(500.00)`, both date orders, newest row first, bank details above and totals below, and each kind that can't be read.
- **Matching:** two equal payments on one day with one or two entries, a payment that arrives later, equal amounts on neighbouring days, the edges of the period, both sides of a transfer, a separate fee, a refund on a card, EMI, and a file for the wrong account.
- **Nothing twice:** checking the same file again after adding every row finds nothing missing, and a later Money Manager import keeps what was added.
- **Balances:** rows from before, on and after the day a balance was confirmed.
- **Currencies:** yen without decimals and dinar with three, very small amounts, and changing the rupees, the rate and the original in any order.
- **Photos:** undo after deleting, restoring on the same and on an empty phone, a missing photo folder, and that a daily backup doesn't grow with them.
- **Upgrade:** data from the version before opens with nothing lost, and just as fast with many photos.
- Every new screen in light, dark and very large text, with labels for VoiceOver.
