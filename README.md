# MyMoney

A personal money manager for iPhone. It keeps every bank account, credit card and rupee in one place, shows balances that match the bank, and stores everything on the phone.

It is a native app written in Swift and SwiftUI, with no third-party code and no server.

<table>
  <tr>
    <td><img src="docs/images/home.png" width="200" alt="Home, with the money in bank, card dues, bills due soon and this month's budget"></td>
    <td><img src="docs/images/new-entry.png" width="200" alt="New entry, with a calculator keypad"></td>
    <td><img src="docs/images/note-suggestions.png" width="200" alt="Earlier notes suggested after two letters"></td>
    <td><img src="docs/images/entries.png" width="200" alt="Entries grouped by day"></td>
  </tr>
  <tr>
    <td align="center">Home</td>
    <td align="center">New entry</td>
    <td align="center">Note suggestions</td>
    <td align="center">Entries</td>
  </tr>
  <tr>
    <td><img src="docs/images/stats.png" width="200" alt="Stats, with a ring of spending by category"></td>
    <td><img src="docs/images/month-summary.png" width="200" alt="Month summary, with the biggest spends and ideas to save"></td>
    <td><img src="docs/images/streak-dark.png" width="200" alt="No-spend streak in dark mode"></td>
    <td><img src="docs/images/home-dark.png" width="200" alt="Home in dark mode"></td>
  </tr>
  <tr>
    <td align="center">Stats</td>
    <td align="center">Month summary</td>
    <td align="center">No-spend streak</td>
    <td align="center">Dark mode</td>
  </tr>
  <tr>
    <td colspan="4"><img src="docs/images/widgets.png" width="830" alt="Widgets for the money in bank, card dues and the budget, and one with all three, in light and dark mode"></td>
  </tr>
  <tr>
    <td colspan="4" align="center">Widgets</td>
  </tr>
</table>

Every name and amount in these pictures is invented.

## What it does

**Accounts and cards**
- Any number of bank accounts, wallets and credit cards, with your own names.
- Balances you confirm from your bank app. From then on, each new entry keeps them right.
- Credit limits, how much of each is used, and limits shared by several cards.
- Family accounts that are tracked but stay out of your own totals.
- Card bills with statement and due days, and reminders before they are due.

**Adding entries**
- Expense, income, transfer and refund, with a calculator keypad.
- Notes you typed before are suggested after the first letter. Only the note is filled in, never the category, account or amount.
- Your own categories and sub-categories, with emoji.
- Purchases on EMI, where the instalments add themselves each month.
- Repeating entries such as rent and salary, with a last day if they have one, and starred entries for the ones you add often.
- Photos of bills, made small enough to store and still easy to read.
- Amounts in other currencies.

**Subscriptions and EMIs**
- Every subscription on one screen: when it started, the next payment, the discount, the price after it and the renewal date.
- One that renews within a week turns red, and a reminder comes in time to cancel it. Also when a free trial ends.
- The ones you cancelled stay in a history, with their dates, prices and sign-up email. Start one again with a tap.
- Every EMI on one screen, with what goes out each month and what is still to pay.

**Loans**
- What you still owe on a home, car or personal loan, the month it closes and the interest until then. Interest is added each month, like the bank does.
- Change the rate, EMI or tenure, and see the new closing date before you save.
- EMIs and extra payments from your account add themselves, and come off the loan. Extra ones can end on a day you choose.
- A calculator: what paying more saves, what it takes to finish by a month, and what another rate does.
- A warning when the account won't have enough for the next EMI.
- The history of a loan: payments, interest, fees and rate changes since its first day, with the totals of each financial year.

**Seeing where the money goes**
- Entries by day, calendar or month, with search and filters.
- A monthly budget, in total and per category, with a warning before it runs out.
- Stats by category or note, for a week, month, year or any dates.
- A month summary: what changed since last month, the biggest spends, and where you could save.
- No-spend streaks with rewards. Only spending you could avoid ends a streak.

**On the Home Screen**
- Widgets for the money in bank, the card dues and this month's budget, and one with all three.
- They change as soon as you save an entry, and stay right for a month without opening the app.
- A tap opens a new entry, so a spend is noted right from the Home Screen.

**Your data**
- Import from the Excel file that Money Manager (by Realbyte) exports.
- Check a bank or card statement (`.xlsx` or CSV) against your entries, to find what is missing.
- A daily backup to a folder you choose, and restore from any backup.
- Export to PDF, Excel and CSV.
- Face ID lock.

It works in light and dark mode, the same as the iPhone or your own choice in Settings, and follows the iPhone's text size.

## How the money is counted

- Amounts are stored as whole paise, so nothing is lost to rounding.
- **Balance** is the last figure you confirmed, plus every entry that wasn't in it yet.
- **Transfers aren't spending**, and neither is paying a card bill. A transfer fee is.
- **A refund** lowers its category's spending in the month it arrives. It isn't income.
- **An EMI** blocks the full price on the card at once, but only one instalment a month counts as spending.
- **Paying a loan** is spending, and lowers what you owe. Its interest is worked out from the daily balance and never counted as spending on top.
- **The budget** also counts the instalments and repeating expenses still due this month, so what is left is really left.

The full rules, with the reasons, are in the [design document](docs/superpowers/specs/2026-12-23-money-app-design.md#money-rules-the-part-that-must-be-right).

## Privacy

- Everything stays on the iPhone. The app has no account, no ads, no tracking and no network code.
- Data leaves the app only when you export it, or when you choose a folder for the daily backup. That folder can be in iCloud Drive.
- Backup and export files aren't locked, so anyone who has one can read it.
- Widgets show their amounts on the Home Screen, also while the app's Face ID lock is on. They are hidden while the iPhone itself is locked. The app leaves them only the totals they show.
- Real financial data never belongs in this repository. Spreadsheets, backups and databases are ignored by git, and all sample data is invented.

## Build and run

You need a Mac with Xcode. The app is built with Xcode 27.3 and Swift 6, and older versions weren't tried. It runs on an iPhone or simulator with iOS 18 or later. There is nothing else to install.

1. Clone this repository.
2. Open `MyMoney.xcodeproj` in Xcode.
3. Choose the **MyMoney** scheme and an iPhone simulator, then press Run.

To look around without adding your own data, open **Settings → Design gallery** in the app. It shows sample screens with invented numbers. Its first page is different: there you choose which screen opens for a new entry, and what you save with it is a real entry.

### On your own iPhone

1. In Xcode, sign in with your Apple ID under **Settings → Accounts**.
2. Select the MyMoney target, open **Signing & Capabilities** and choose your team. Do the same for the MyMoneyWidgets target.
   - If Xcode says a bundle identifier is taken, change it to one of your own. The one of the widgets must start with the one of the app.
   - If it says the app group is taken, change `group.app.mymoney.MyMoney` in both `.entitlements` files and in [`Glance.swift`](MoneyCore/Sources/MoneyCore/Glance.swift).
3. Connect the iPhone, then turn on **Developer Mode** on it, under **Settings → Privacy & Security**.
4. Choose the iPhone in Xcode and press Run.
5. If the iPhone says "Untrusted Developer", trust your Apple ID there under **Settings → General → VPN & Device Management**, then open the app again.

With a free Apple ID the app stops opening after 7 days. Run it from Xcode again and it continues with all its data. Don't delete the app first, because that deletes the data too.

## Tests

All money rules live in a package without screens, so its more than 800 tests run on the Mac without a simulator:

```bash
swift test --package-path MoneyCore
```

Some of them simulate random lives of the app: adding, importing, restoring, late Undo taps, a full disk, and the app being stopped while it saves. The rules are checked after every step. To run many more of those lives:

```bash
SIMULATED_LIVES=2000 SIMULATED_STEPS=300 swift test --package-path MoneyCore --filter SimulationTests
```

## How it is built

| Folder | What is in it |
|---|---|
| [`MyMoney/`](MyMoney) | The app: one folder per screen or feature, and the design system |
| [`MyMoneyWidgets/`](MyMoneyWidgets) | The Home Screen widgets. They show figures the app leaves for them |
| [`MoneyCore/Sources/MoneyCore/`](MoneyCore/Sources/MoneyCore) | Money rules, budgets, stats, note suggestions, file reading and export. No screens and no database |
| [`MoneyCore/Sources/MoneyStorage/`](MoneyCore/Sources/MoneyStorage) | Saving with SwiftData, photos, import, backup and restore |
| [`MoneyCore/Tests/`](MoneyCore/Tests) | The tests for both |
| [`docs/superpowers/`](docs/superpowers) | Designs and plans |

Every change follows the same path:

```
a tap → StoreEvent → MoneyState.after(event, at: moment) → saved → shown
```

The middle step is a plain function. It reads no clock, file or database, so the same events always give the same result. That makes Undo dependable and the simulated lives repeatable. Import, restore, daily backup and the Face ID lock are state machines, so a second tap or a late answer can't put them in a wrong state.

## Design documents

- [The app: money rules, screens, data and stages](docs/superpowers/specs/2026-12-23-money-app-design.md)
- [Calendar and stats](docs/superpowers/specs/2026-12-23-stage2-calendar-and-stats-design.md)
- [Card bills and reminders](docs/superpowers/specs/2026-12-23-stage2-cards-on-time-design.md)
- [Search and filters](docs/superpowers/specs/2026-12-23-stage2-search-design.md)
- [Repeating and starred entries](docs/superpowers/specs/2026-12-23-stage2-less-typing-design.md)
- [Statements, currencies and photos](docs/superpowers/specs/2026-12-23-stage2-extras-design.md)
- [Month summary](docs/superpowers/specs/2026-12-23-month-summary-design.md)
- [PDF report](docs/superpowers/specs/2026-12-23-stage3-pdf-report-design.md)
- [Widgets](docs/superpowers/specs/2026-12-24-widgets-design.md)
- [Subscriptions and EMIs](docs/superpowers/specs/2026-12-26-subscriptions-design.md)
- [Past subscriptions, sign-up email and UPI wallets](docs/superpowers/specs/2026-12-26-subscription-history-design.md)
- [Loans](docs/superpowers/specs/2027-01-01-home-loan-design.md)
- [iCloud sync](docs/superpowers/specs/2026-12-23-stage3-icloud-design.md), designed but not built

## Not there yet

- **iCloud sync.** It needs a paid Apple Developer membership. Until then, the daily backup keeps a copy off the phone.
- **Bank connections.** The app can't see your bank, so entries are typed, imported or checked against a statement.
- **iPad, Mac and Android.** It is an iPhone app.
- **A main currency other than the rupee.** For another currency you enter the rate or the rupee amount, and the original amount is kept with the entry.

## Status

Version 0.1, in daily use. This is a personal project without a licence, so all rights are reserved.
