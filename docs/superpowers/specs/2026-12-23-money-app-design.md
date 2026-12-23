# Money app for iPhone: design and build plan

## Context

You track all spending in Money Manager (Realbyte). It is good for fast logging, but its balances can't be trusted: cash and most banks show negative, and credit cards count as money you own because their limits were entered as balances. You want your own iPhone app that keeps the features in your 35 screenshots, shows correct balances and card limits on one home page, looks and feels like Fuse, and can take over your old data.

**Success:** you open the app and the bank balances and card limits match your bank apps, you know whether this month's budget is in trouble, and logging a spend is at least as fast as today.

**Failure even if everything works:** numbers you have to double-check, slower entry than Money Manager, or lost data.

## What you decided

| Topic | Decision |
|---|---|
| Platform | iPhone only. For you now, public possible later |
| Home | Balances first, plus this month's budget: remaining, and whether it is on high alert |
| Notes | Typing suggests past notes. Fills the note text only, never category, account or amount |
| Card figures in old app | They mean "limit still available", not money owned |
| Card limits | Mixed: some cards share one limit, some don't. You choose the grouping |
| EMI | Limit used counts the full remaining EMI. Monthly spend counts one instalment at a time |
| Old data | Import all history, then enter today's real balances and count from there |
| Card bill payments | Not recorded today, so old spending totals are right. "Ongoing EMIs" imports as normal spending |
| Parents' accounts | Tracked separately in a Family group, outside your totals and budget |
| Apple account | Start free. iCloud waits for the paid programme ([its design](2026-12-23-stage3-icloud-design.md)) |
| Delivery | Daily-use features first, the rest in later stages |
| Look | Everything from Fuse, with `#5227E7` buttons instead of black. Light and dark |

## Approaches considered

1. **Native Apple app: Swift, SwiftUI, SwiftData (chosen).** Best feel, no outside code, iCloud sync can be switched on later. iPhone only.
2. Native with own database and sync code. More control, far more to build and maintain, no gain at this data size.
3. React Native. Android later, but weaker fit for iCloud and iPhone features.

This was my recommendation. Approving this plan approves it.

## Money rules (the part that must be right)

1. **Money is stored as whole paise**, never as decimals that can drift.
2. **Balance = last confirmed balance + entries not already in it.** You type the real figure from your bank app; the app saves it as a checkpoint with date and time.
   - Entries from earlier days, and same-day entries created before the checkpoint, are treated as already included. Same-day entries created afterwards count, and so does anything dated after the checkpoint day, even if it was created earlier (a scheduled EMI, for example). An EMI instalment due on the checkpoint day counts as already included, because it posts by itself.
   - A choice made by hand applies to the checkpoint it was made for. Confirming again starts fresh.
   - An entry added after confirming but dated the same day is unclear, so the app asks once: "Already in that balance?" The choice can be changed on any entry.
   - The correction screen lists the last few days' entries, so you can untick any the bank hasn't processed yet. Transfers have this choice for each side.
   - History shows "Balance corrected by ₹X". It never counts as spending or income.
3. **Future-dated entries** don't affect today's balance.
4. **Transfers are not spending.** "Pay card bill" is a transfer from bank to card. Transfer fees are spending.
5. **Cards are anchored on the available limit your bank app shows**, typed once per card, or once for a shared group.
   - Limit used = limit − confirmed available limit + new card spends + new EMI purchases at full price − bill payments − refunds.
   - Left = limit − limit used.
   - Card dues = limit used − EMI instalments still to come. This is everything owed so far, not only the current statement.
   - EMI can bring the dues down to zero, never below. When less of the limit is used than the EMI still to come, the bank doesn't block all of it. The card page then says the dues may be higher.
   - A card inside a shared group can also store its own amount owed (optional).
6. **EMI**
   - Stores purchase price, instalment amount, count, start date and card.
   - Buying blocks the full price at once. Each instalment is then posted as that month's spend and only adds its interest part to limit used, so nothing counts twice.
   - Turning an existing purchase into EMI replaces that purchase with instalments and leaves limit used unchanged.
7. **Refund** is its own kind of entry. It puts money back in the account or card and lowers that category's spending in the month it arrives. It is not income.
8. **Assets and debts never mix.** Home shows "In bank" (bank, cash, wallets) and "Card dues" separately.
9. **Family accounts** sit in their own group on Home. Their balance and spending stay out of "In bank", your spending total and your budget. Buying something for them from your own account is still your spending.
10. **Budget** counts EMI instalments and repeating expenses still due this month, so "left" and "safe per day" are honest.

    | Status | When (spent plus what is still due) |
    |---|---|
    | High alert | 90% or more of budget, or over it |
    | Watch | at least half of budget, and ahead of the days gone |
    | On track | everything else |

**Keeping balances right in daily life:** you don't record card bill payments today, and the app can't see your bank. So a balance stays correct only if salary and bill payments are logged, or the balance is confirmed now and then. The app helps with a "Pay card bill" button, a "confirmed 12 days ago" label on every account, and a monthly confirm reminder that takes one screen.

## Accounts and cards

Asked for on 23 Dec 2026: add a bank or card under any name, and delete one even after it was used. No bank names are built in; the first ones come from the Money Manager file.

- **Add** sits beside "Accounts" and "Cards" on Home, and in Settings. Only a name is needed. The balance or limit can wait.
- **Share a limit** with "Share limit with another card", on a card's page, in its form, and where its first figure is asked for. One question per screen: which cards have one limit together, then whether the limit, what is left and the name are right. The app fills in all three from the cards, asks only for what it can't know, and shows how Home will look. A card brings those it shares with already. "Stop sharing" gives each card its own limit again. A new card can take the "Same limit as" another one.
- **Rename** with Edit on the account's page, or the pencil on the balance pad. Entries keep pointing at the same account, and a later Money Manager import still finds it.
- **Delete** is in the same place, and by swiping in Settings. An account with no entries just goes. One with entries, EMIs or repeating entries asks what happens to them:
  - *Keep them under this name*: hides the account instead.
  - *Move them*: a card's entries go to another card, others to another account that isn't a card. A transfer between the two disappears, and only its fee stays, as spending.
  - *Delete them too*: asks once more, because past months change.
- If another account's balance would change, the screen says from what to what before anything happens.
- Undo puts everything back for a few seconds. It refuses once something else has changed.

## Categories

Asked for on 23 Dec 2026: the user makes their own categories and sub-categories, each with an emoji.

- Two levels only, a category and its sub-categories. Expense and income categories are separate, and a sub-category has its parent's kind.
- Nothing is forced. The list starts empty, with an optional starter set that can be changed or deleted.
- An emoji is optional. A sub-category without one shows its parent's, and a main category without one shows its first letter. One typed in front of the name is used as the emoji.
- Emoji come from the app's own picker with search by everyday words. Any other emoji can be typed into the search. The iPhone's emoji keyboard isn't used, because it stays open when moving on to the name.
- Names are unique among siblings, ignoring capitals. The same name is allowed inside different categories.
- A sub-category can move to another category or become a main one. A category that has sub-categories can't go inside another.
- Deleting a category deletes its sub-categories, after a warning that names them. One used by any entry can't be deleted, so past spending keeps its name.

## Adding entries

Built on 23 Dec 2026.

- Tapping + opens a new expense at once. Holding it offers expense, income, transfer, refund, card bill payment, and account or card. With no account yet, + asks for one first.
- It starts with today and the account last used for that kind of entry. The main button names the next missing thing: an amount, where it goes, a category. A category can be skipped.
- "Save, add more" keeps the kind, account and day, and clears the rest.
- Each line has its name small on the left and what was chosen large on the right. All five lines show above the number pad, also on a 6.1-inch iPhone.
- The key at the top right of the number pad hides it, which shows the rest of the screen. Tapping the amount brings it back.
- A line under the account says what the account or card will have after saving, or that the entry is already counted in the confirmed figure.
- An entry dated the day a balance was confirmed asks whether that figure already had it. A transfer asks for each side.
- A new category or sub-category can be made while choosing one, and is picked right away.
- A description is separate from the note and is never suggested.
- A transfer's fee comes from the sending account and counts as spending.
- Editing keeps when the entry was added and the earlier "already in" answers, so fixing a note never moves a balance. Changing the account or day asks again.
- Saving, editing and deleting can each be undone from the message at the top.
- Family entries are listed but stay out of the month's totals.
- Something bought on EMI is added here too; see "Buying on EMI".

## Entries list

Asked for on 23 Dec 2026: the layout of Money Manager's daily list, in this app's look.

- Income, spent and the difference for the month stand side by side at the top.
- Each day starts with the date in large, its weekday, and that day's income and spending. Saturday is blue and Sunday red, so weeks are easy to see. A wide band separates the days, and a thin line separates the date from its entries.
- A row has three parts: category with its sub-category, then the note with the description in grey and the account or card below it, then the amount.
- An instalment shows its number after the note, such as "(5/6)".
- Spending stays in the normal text colour and only money in is green, as everywhere in the app.
- With very large text the three parts stand below each other.

## Buying on EMI

Built on 23 Dec 2026. How it counts is in the money rules above.

- It starts from "EMI purchase" when + is held, from the EMI button on an expense that is paid by card, or from "Turn into EMI" on a card expense that was already added. It works for credit cards only.
- It asks for the full price and the number of months (2 to 120). The monthly amount can stay empty, which splits the price evenly without interest. The first instalment is a month after buying unless another day is picked.
- When the bank charges interest, its monthly amount is entered, and the form says how much of the total is interest. The last instalment takes what rounding left over. Amounts that add up to clearly less than the price are refused.
- Instalments are added by themselves on their day, or the next time the app opens after it. An older purchase gets all its past instalments at once.
- The purchase is listed on the day it was bought, in grey, with its full price. It adds nothing to what was spent. Only its instalments do, each in its own month.
- Buying something avoidable breaks a no-spend streak on the day it was bought, like any other purchase. Its instalments never do.
- The card's page lists what is on EMI, with the next instalment. An EMI has its own page with every instalment, and is changed or deleted there. A single instalment can't be changed on its own.
- Changing an EMI changes all its instalments, also past ones. Deleting it takes them along. "Not on EMI" makes it a normal purchase again. Each of these can be undone.
- The budget says how much it keeps for instalments still due this month.
- Confirming a card's limit lists the purchase, so it can be left out when the bank hasn't processed it yet. Instalments aren't listed.
- Closing an EMI early isn't built yet.

## Budget

Built on 23 Dec 2026. The levels (On track, Watch, High alert) are in the money rules above.

- There is one monthly total, and an optional budget for each expense category and sub-category.
- A budget repeats every month until it is changed. A change counts from the current month, and earlier months keep the budget they had. Removing it works the same way, and both can be undone.
- A category's budget covers everything inside it. A sub-category's own budget is only for watching it more closely. The form warns when the sub-categories add up to more than the category.
- The budget page says how much of the total the category budgets add up to, and warns when it is more.
- Spending without a category, and transfer fees, count only in the total. The page says how much that is.
- Home shows the total under the bank balance: what is left or over, the level, and a safe amount a day in whole rupees, rounded down. It also names categories on High alert, even when the total is fine. Without a budget it offers to set one.
- The form shows last month's spending as something to go by.
- Deleting a category deletes its budgets.
- Looking back at earlier months comes with the statistics in stage 2.

## No-spend streaks

Asked for on 23 Dec 2026: reward not spending for a week, a month or a year, the way Duolingo rewards daily practice, with a streak view that is easy to see.

**Rule (confirmed on 23 Dec 2026: only avoidable spends break a streak):**

- A day is a **no-spend day** when nothing streak-breaking was spent on it. EMI instalments, repeating entries that added themselves, card bill payments, transfers, refunds and family accounts never break a streak. Buying something on EMI counts on the day it was bought.
- Each category and subcategory has a "breaks my streak" switch. Home, bills, EMI, loan, insurance, health, food, transport, pets, education, work, grooming and investment start switched off, because otherwise a month or a year could never be reached.
- Avoidable names start switched on even inside those, such as Junk Food inside Food. A category the app doesn't recognise also starts on, so a reward is never given too easily.
- The page that opens after an import leads to these switches, so they can be checked before the first streak starts.
- **A day must be answered.** Logging any entry answers it, and so does tapping "No spend today". An unanswered past day pauses the streak and the app asks about it, so a forgotten entry can't earn a reward.
- Adding a forgotten spend later corrects the streak.
- Today counts only after "No spend today" is tapped, even when something needed was logged, because more can still be spent. Until then the streak shows the days completed so far.
- Counting starts on the day the first entry is added, or on the first answered day. Imported history doesn't start it.
- Spending without a category ends a streak.

**Rewards:** a badge and a full-screen celebration at 7, 30 and 365 days. Smaller marks at 3, 14, 100 and 180 days, so the gaps don't feel empty. Earned badges are kept even when a streak ends. A new streak can celebrate the same reward again, but one streak never does it twice. When several are reached at once, only the biggest is celebrated. Rewards wait while a day is unanswered. Badges are worked out from the days themselves, so adding a forgotten spend can take one back. Artwork is our own, not Duolingo's.

**Where you see it:** a flame with the number at the top of Home. Tapping opens the streak screen: current streak, best streak, this month's days, next reward, badges earned.

Built on 23 Dec 2026:

- The streak screen lists the days that need an answer since the last spend, newest first, each with "No spend" and "Spent". "Spent" opens a new expense on that day. All of them can be answered at once, with Undo.
- When today's streak ended, the screen shows the spend that ended it, so its category can be corrected.
- The calendar goes back to the month counting began.
- The screen names the categories that end a streak and leads to one page with all the switches.

## Import from Money Manager

Built on 23 Dec 2026 against a real export.

- **The file** is what Money Manager's "Export data to Excel" makes: one sheet, one row per entry, with date and time, account, category, subcategory, note, amount, kind and description. The app reads it itself, without outside code. Any other file is refused with the reason, and nothing changes.
- **Preview first.** It shows the period, how many entries are new, already here or gone, new categories, EMIs still running, what is left out, and every row that can't be read with its row number.
- **Accounts.** The type is guessed from the name and can be changed before importing, because a card can't become a bank account later. Each one is marked as mine or family, or put into an account that already exists.
- **Balance corrections are left out.** They are neither income nor spending. Imported accounts have no balance until the real one is entered, so old entries can't make a wrong one.
- **Kinds.** A negative expense becomes a refund. For an amount in another currency, the rupee value counts and the original is kept with the entry. For an EMI, or a currency the app does not know, it goes into the description. Transfers aren't supported yet and are listed as rows left out, because the real file has none to check against.
- **EMI.** Notes ending in "(1/6)", "(2/6)" and so on become one EMI when all instalments are there, a month apart, equal within ₹1, and on a credit card. Past instalments keep their exact amounts, and later ones are added when they are due. Anything else stays a normal entry with its note unchanged.
- **Importing again** adds only what is new. Each row has a fixed ID made from its content, so entries changed in this app stay changed. Imported entries that Money Manager no longer has are removed, but only within the period of the file, so a partial export can't delete the rest. A row edited in Money Manager counts as one gone and one new. An imported entry that was deleted only in this app comes back.
- Accounts and categories renamed in this app are still found, by where their earlier entries went.
- **Undo** right after an import puts everything back. "Remove imported entries" does it later: accounts, categories, confirmed balances and entries added here stay.
- **Update balances** opens after an import, from the warning on Home, and any time from Settings. It lists every account and card that still needs its figure. One that is no longer used can be hidden with a swipe. It also leads to the switches for what ends a streak.

## Backup and export

Built on 23 Dec 2026.

- **Daily backup** goes to a folder the user picks, which can be in iCloud Drive. It is off until a folder is chosen. It runs when the app is opened or left, if today has no backup yet or something changed since the last one.
- Each day has one file, such as `2026-12-23 MyMoney.mymoneybackup`. The date comes first because the Files app cuts long names in the middle. The newest 30 are kept, and nothing else in the folder is touched.
- It only replaces the file it wrote itself that day. After a restore, or next to a file from another iPhone, it writes a second one ending in "(2)". An empty app is never backed up, so a new install can't replace a good backup.
- A backup that fails is said once when the app opens, in Settings, and on the backup page with the reason. A deleted folder counts as gone, also while it is still in Recently Deleted.
- **A backup file** holds everything in the app. It is compressed JSON with a version number. A file from a newer version of the app is refused with a request to update. Version 2 added EMI, and files from version 1 still open.
- **Restoring** replaces everything. The file is checked in full first, then its date, accounts, entries and period are shown before anything changes. A damaged or foreign file changes nothing.
- What a restore replaced is kept in the app, one copy only. It can be brought back with Undo, or later from the backup page.
- **Excel** has a sheet with every entry, a sheet with each account's balance or limit today, and a sheet with what was bought on EMI, if there is any. Dates and amounts are real dates and numbers. **CSV** has the entries only.
- Spreadsheets are for reading and can't be restored. Text that starts like a formula is kept as text.
- The files are not locked with a password. The page says so.

## Face ID lock

Built on 23 Dec 2026.

- It is off until it is turned on in Settings. Turning it on or off asks for Face ID first, so it can't lock out someone whose Face ID doesn't work, and nobody else can turn it off.
- It opens with Face ID, Touch ID on an iPhone that has it, or the iPhone's passcode. There is no separate code to remember or lose.
- It locks right away when the app is left, or after 1 or 5 minutes. A closed app always starts locked. Setting the iPhone's clock back doesn't help, because the time away isn't measured with it.
- It asks by itself once after opening. After Cancel it waits for the button.
- What was open stays open behind the lock, such as a half-filled form. Messages and rewards wait until it is unlocked.
- While the lock is on, the app switcher shows only a lock, also before the app is locked. The keyboard is put away too, because it suggests words that were just typed.
- The cover is a window of its own, because sheets sit above everything in the app's window.
- An iPhone without a passcode can't unlock it. The lock screen then says to set one.
- The setting belongs to this iPhone, so it isn't in backups. The lock covers the app's screens only, not backup or spreadsheet files.

## Note suggestions

- Starts from the first letter, matches anywhere in the note, ignores capitals, highlights the matched letters.
- Order: notes starting with the letters, then words starting with them, then anywhere. Ties go to the most used, then most recent.
- Tapping fills the note only. Imported notes are included from day one; "(5/6)" endings are stripped.

## Design system (from the Fuse screens on Mobbin)

Colours were sampled from compressed captures and sizes measured by scaling them, so they are close, not exact. We take Fuse's layout, components and feel. We don't copy its logo, name, illustrations or icon artwork, which matters if you go public.

**Colour**

| Token | Light | Dark | Use |
|---|---|---|---|
| background | `#FFFFFF` | `#000000` | screens |
| card | `#FDFDFD` | `#141414` | cards, fields |
| cardBorder | `#EDEDED` | `#262626` | 1pt outlines; dashed when empty |
| textPrimary | `#000000` | `#FFFFFF` | amounts, titles |
| textSecondary | `#767676` | `#8E8E8E` | labels |
| textLargeMuted | `#949494` | `#7A7A7A` | paise in big numbers |
| **accent** | `#5227E7` | `#5227E7` | buttons, + button, switches, selected state |
| accentText | `#5227E7` | `#9B82FF` | purple text and icons |
| income | `#2F7D3B` | `#6ABF6E` | money in |
| danger / background | `#A32D2D` / `#FAE4E3` | `#F09595` / `#3A1616` | high alert, delete |
| warning / background | `#854F0B` / `#FBF1DC` | `#EFB65A` / `#33240A` | watch |

Fuse's own grey text (`#B1B1B1`) is too faint to read easily, so labels are darker. Spends stay in the main text colour, because a list that is almost all red says nothing.

**Type:** Apple's system font, equal-width digits. Big number 46 bold, with paise in grey; typed amount 32 semibold and what was chosen on a form line 17 medium; screen title 17 semibold; row title 15 medium; label 13 regular. Text follows the iPhone's text-size setting.

**App icon:** a ₹ inside a ring of ticks, partly filled like the budget bar, white on `#5227E7`. Chosen from four ideas on 23 Dec 2026. The ₹ is our own drawing, because Apple's font and symbols may not be used in an icon. There is a dark version, and a grey one that iOS tints. The drawings are in `docs/design/icon/`; the app uses 1024 pixel PNG copies of them.

**Shape:** side margin 24, card radius 20, card gap 11, sheet radius 32, buttons 48 high and fully rounded, + button 52, icon tile 33 with radius 10, list row 68 with 43 round icon.

**Fuse pattern → your app**

| Fuse | Your app |
|---|---|
| Big balance on home | In bank, with card dues below |
| Tick ruler (0 to 100%) | Budget and card limit bars |
| Two-column cards with icon tiles | Accounts and cards |
| Round + with choices over a blurred screen | Tap: new expense at once. Hold: Expense, Income, Transfer |
| Amount screen with large keypad | Entry sheet with calculator keys |
| Activity list grouped by day | An account's page. Entries follow Money Manager's layout; see "Entries list" |
| Detail sheet over a blurred list | Entry details, edit, delete |
| Floating pill bar and round back button | Navigation: Home, Entries, Stats, Settings |
| Top pill "Sending / Done" | "Saved", with Undo |
| Pale red button for blocked action | "Enter an amount" |
| Emoji picker | Category icon |
| Settings list with coloured icons | Settings |
| 1D 1W 1M 6M 1Y picker | Period picker in Stats |
| Dashed ghost shape when empty | Empty states with one button |

## Data model

SwiftData, shaped for iCloud from the start (every field has a default, links optional, no unique rules, random IDs).

- **Account**: name, group (the 11 from your screenshots), mine or family, currency, hidden, order; for cards: limit, statement day, due day, limit group
- **LimitGroup**: name, shared limit
- **Checkpoint**: account or limit group, date and time, confirmed amount (balance, or available limit)
- **Entry**: kind (expense, income, transfer, refund), date, created time, amount, fee, original currency and rate, from account, to account, "already included" choice per side, category, note, description, tags, photo, EMI link and number, import batch
- **EMIPlan**: purchase price, instalment amount, count, first day, purchase day, created time, card, category, note, description, "already included" choice. It has the ID of the purchase it replaces
- **Category**: name, emoji, kind, parent, order, breaks streak
- **NoSpend**: day marked "no spend"
- **Reward**: length in days, first day of the streak it was last celebrated in
- **Badge**: days reached, day earned
- **Budget**: category or total, amount, starting month
- **Tag**, **RepeatRule**, **Bookmark**: used from stage 2

## Project layout

```
Money-manager/
  MyMoney.xcodeproj
  MyMoney/            app: DesignSystem/, Home/, Entry/, Entries/, EMI/, Accounts/,
                      Categories/, Budget/, Streak/, Backup/, Lock/, Import/, Settings/
  MoneyCore/          Swift package: all money rules, notes, import, export, backup
    Sources/  Tests/
  docs/superpowers/specs/   this design
```

`MoneyCore` has no screens, so its tests run on the Mac in seconds without a simulator. Needs iOS 18 or later. Working name "MyMoney"; you can rename it any time before the App Store.

**Private data:** `Example-photos/`, exports and backups are listed in `.gitignore` before the first commit, so your finances never enter the code history.

## How changes work

Everything stored is one plain value, `MoneyState`. Every change is an event, such as "entry deleted" or "import saved". One function, `MoneyState.after(event, at: moment)`, works out what is stored next. It gets the time and any new ID from outside, so the same events always give the same result. `MoneyStore` saves only the difference, all of it or none, and shows it only once it is saved.

- **Undo** is made of events too. It is checked when it is tapped, not when it was made, and several events of one Undo are saved together.
- **Import, restore, daily backup and lock** are state machines: `ImportFlow`, `RestoreFlow`, `BackupFlow` and `LockFlow`. Each has one state, takes events, and asks for files, the database or Face ID with an effect. An event that doesn't fit the state is ignored, such as a second tap or an answer that comes too late.
- **Daily backup** saves one file at a time and reads it back. What changes meanwhile is saved right after it, before iOS may stop the app. One that was cut off is made again at the next opening.
- **Simple screens stay simple.** Forms, lists and filters keep their own few values. They have no waiting, no failures and nothing that can come in the wrong order, so a state machine would only add code.

**Simulation.** `World` lives random lives of the app: it adds, changes, deletes, imports, restores, taps Undo late, lets days pass, fills the disk and kills the app while it saves. After every step it checks the rules, such as "what is shown is what is stored". One seed gives one life, down to every ID, so a broken rule can be looked at again. `FlowWorld` does the same for the state machines, with answers that come late or in another order. A normal test run has 12 lives. For more:

```
SIMULATED_LIVES=2000 SIMULATED_STEPS=300 swift test --package-path MoneyCore --filter SimulationTests
```

## Stages

### Stage 1: daily use (this plan)

1. **Set up**: save this design and the four approved sketches (redrawn in purple) in the repo, start git, create the project and `MoneyCore`. Mobbin's own images are not stored.
2. **Money rules**: balances, checkpoints, cards, shared limits, EMI, budget status, note suggestions. Tests written first.
3. **Design system**: colours, type, buttons, cards, tick bar, sheet, keypad, rows, pill bar, in light and dark, on one gallery screen for you to check.
4. **Import** from Money Manager:
   - pick the Excel file, see a preview (entries, dates, accounts, categories, problem rows), choose each account's type and mark family accounts, confirm
   - rebuilds EMI plans from "(5/6)" style notes
   - you can keep using Money Manager and import again later: only what changed there is added or removed, and everything you added or edited in the new app stays
   - imported entries can be removed again; accounts, categories and confirmed balances stay
   - then one screen to enter each account's real balance, and each card's limit and available limit, also for shared limits
   - built on 23 Dec 2026; see "Import from Money Manager"
5. **Accounts and cards**: add, edit, hide, reorder, group limits, confirm balance, pay card bill.
6. **Add entry**: expense, income, transfer with fee, refund, EMI; categories and subcategories; note suggestions; description; Save and Save + add another. Built on 23 Dec 2026; see "Adding entries" and "Buying on EMI".
7. **Entries**: daily list by month, open, edit, delete, undo. Built on 23 Dec 2026; see "Entries list".
8. **Categories** with subcategories, emoji, reorder. Built early on 23 Dec 2026; see "Categories".
9. **Budget**: monthly total and per category, with status. Built on 23 Dec 2026; see "Budget".
10. **Home**: in bank, card dues, budget with alert, accounts, cards, family group, recent entries. Built on 23 Dec 2026 except recent entries.
11. **Streaks**: flame on Home, streak screen, daily answer, badges and celebration. Built on 23 Dec 2026; see "No-spend streaks".
12. **Backup and export**: Excel, CSV and full backup file, restore, plus daily automatic backup to a folder you pick. That folder can be in iCloud Drive, so your data is safe off the phone even before paid sync. Built on 23 Dec 2026; see "Backup and export".
13. **Face ID lock.** Built on 23 Dec 2026; see "Face ID lock".

### Stage 2: rest of the screenshots

Split into five parts; see [calendar, months and stats](2026-12-23-stage2-calendar-and-stats-design.md) for the order and the first one.

Calendar, monthly and summary views; stats (pie, by note, week/month/year/custom, trend); search and filters; repeat entries such as salary; statement amount and due-date tracking for cards; bookmarks; copy entry; tags; photos; US$ and other currencies; reminders; start day of month; CSV import with column matching.

### Stage 3: sync and extras

iCloud ([its design](2026-12-23-stage3-icloud-design.md), after paid membership), PDF report ([its design](2026-12-23-stage3-pdf-report-design.md)), app icon choices, languages.

Stages 2 and 3 each get their own short plan when we reach them.

### Left out on purpose

Reading bank SMS (iPhone doesn't allow it), direct bank connection, PC manager, Android, ads.

## What I need from you

| What | When |
|---|---|
| Money Manager "Export data to Excel" file, placed in the project folder | Before step 4. Steps 1 to 3 don't wait for it |
| A Money Manager backup file | Same time, optional. May hold budgets and EMI details that Excel lacks |
| Your Apple ID signed in to Xcode, by you | When you first put the app on your iPhone |
| Real balances, card limits, and which cards share a limit | Typed by you in the app after import |

## Main risks

- **Money Manager can change its Excel file.** The importer is written against a real export from December 2026. A file with other columns is refused, never half imported.
- **Free Apple ID:** the app stops opening after 7 days until reinstalled from this Mac. Data stays as long as the app isn't deleted; automatic backup covers the rest.
- **Banks block EMI differently** (with or without interest). Confirming the available limit fixes any gap in one step.

## Verification

- **Money rules:** `swift test` in `MoneyCore`, including: back-dated and same-day entries after a checkpoint, transfer processed by the bank but not yet by the card, shared limit across 4 cards, EMI at 5 of 6, purchase turned into EMI, card bill not counted as spend, refund, family spending left out, EMI due later in the month, over-budget month, second import after edits.
- **Import, against your screenshots** (all accounts, as the old app counts):

  The expected totals (three full months, December to the 23rd, three accounts, one category) are in `Private/import-checks.md`, which is not committed. All of them matched on 23 Dec 2026.
- **Backup:** export, wipe, restore, and compare every total.
- **Screens:** run in the iPhone simulator in light, dark and large text; compare with the four approved sketches and the design tables above.
- **Speed:** a repeat spend takes no more taps than in Money Manager.
- **On your phone:** each account and card compared with your bank apps.

## After approval

I save this design in the repo, break stage 1 into small build tasks, and start with step 1. You see the app at step 3 (design gallery), step 4 (your own data) and step 10 (home).
