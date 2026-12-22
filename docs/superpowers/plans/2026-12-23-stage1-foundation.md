# Stage 1 foundation: money rules and design system

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A tested `MoneyCore` package holding every money rule, and an iPhone app that shows the design system running in light and dark.

**Architecture:** `MoneyCore` is pure value types and functions with no storage and no screens. The app maps its stored records to these values later (step 4 onwards). The app target reads components from `DesignSystem/`; a gallery screen shows them with sample data.

**Tech stack:** Swift 6, SwiftUI, Swift Testing. No third-party code.

**Spec:** `docs/superpowers/specs/2026-12-23-money-app-design.md` (stage 1, steps 1 to 3). Import and later steps get their own plan once the Excel export is available.

## Global constraints

- iOS 18.0 or later, iPhone only. `MoneyCore` also builds for macOS 15 so tests run without a simulator.
- Money is `Int64` paise. No `Double` anywhere in money code.
- Dates of entries are calendar days (`Day`), not instants, so travel and time zones never move an entry.
- Accent `#5227E7`. Colours, sizes and type exactly as in the spec tables.
- Sample data in code is invented. No figures, notes or account names from the user's screenshots.
- Screen text in sentence case and plain words.

## Review focus

1. EMI starting on the 31st: later instalments land on the last day of shorter months, and return to the 31st.
2. An "already included" choice made for an old checkpoint must not affect a newer one.
3. A card or account that was never confirmed shows as unconfirmed, not as ₹0.
4. Notes with emoji, Hindi text or repeated matches highlight the right letters.
5. Over budget, last day of month, and no budget set: no division by zero, no negative "safe per day".

## Files

| File | Holds |
|---|---|
| `MoneyCore/Sources/MoneyCore/Money.swift` | `Money`, Indian formatting |
| `.../Day.swift` | `Day`, `Month` |
| `.../Ledger.swift` | `Account`, `LimitGroup`, `LedgerEntry`, `Checkpoint`, `InclusionChoice`, `EMIPlan`, `Ledger` |
| `.../Balances.swift` | inclusion rule, balances, card lines |
| `.../Spending.swift` | month and category spending, home totals |
| `.../Budget.swift` | `BudgetReport` |
| `.../NoteIndex.swift` | note suggestions |
| `.../Calculator.swift` | keypad arithmetic |
| `.../Streak.swift` | no-spend streaks and rewards |
| `MyMoney/DesignSystem/*.swift` | tokens and components |
| `MyMoney/Gallery/*.swift` | gallery and sample data |

## Tasks

### Task 1: Money and days

**Produces:** `Money(paise:)`, `Money(rupees:paise:)`, `+ - *`, `Money.zero`, `sum()`, `parts -> (isNegative, whole: String, fraction: String)`, `formatted(alwaysShowPaise: Bool = false) -> String`; `Day(_:_:_:)`, `Day.month`, `adding(months:)`, `Month(year,month)`, `Month.dayCount`, `Day(date:calendar:)`.

- [x] Tests: `₹1,20,000`, `₹12,34,567.89`, `-₹4,321.50`, `₹0`, `₹999`, `₹1,000`, `₹1,00,00,000`; paise hidden only when zero unless asked; 31 Jan + 1 month = 28 Feb 2027, + 2 months = 31 Mar 2027; Feb 2028 has 29 days.
- [x] Implement, run `swift test --package-path MoneyCore`, commit.

### Task 2: Balances and the "already included" rule

**Produces:** `Ledger(accounts:groups:entries:checkpoints:plans:)`, `ledger.balance(of: UUID, on: Day) -> Money?`, `ledger.isIncluded(...)`, `ledger.needsInclusionAnswer(entry:side:) -> Bool`.

- [x] Tests, each on a bank account confirmed at ₹40,000 on 23 Dec, 8 pm:
  - spend dated 22 Dec added on 24 Dec: still ₹40,000
  - ₹640 spend dated 23 Dec created 1 pm: ₹40,000; created 9 pm: ₹39,360 and an answer is needed; answered "already in": ₹40,000 and no answer needed
  - ₹500 dated 26 Dec, created 1 Dec: ₹40,000 on 23 Dec, ₹39,500 on 26 Dec
  - imported entry dated 23 Dec: always included
  - bill of ₹30,000 dated 22 Dec, bank side included, card side "not yet": bank unchanged, card use drops by ₹30,000
  - choice tied to an old checkpoint is ignored after a new one
  - no checkpoint: `nil`
  - transfer with ₹10 fee: from side loses amount and fee, to side gains amount
- [x] Implement, run, commit.

### Task 3: Cards, shared limits and EMI

**Produces:** `ledger.creditLine(for: CreditLineID, on: Day) -> CreditLine?` with `limit, used, left, emiToCome, dues`; `EMIPlan.instalments -> [Instalment(number, day, amount, interest, principal)]`; `EMIPlan.missingEntries(posted:through:)`; `ledger.amountOwed(card:on:) -> Money?`.

- [x] Tests:
  - limit 1,00,000, available 70,000: used 30,000; spend 5,000: 35,000; bill 20,000: 15,000; refund 1,000: 14,000
  - shared limit 2,00,000 across 4 cards, available 1,91,500: spends on two cards both raise the one figure
  - EMI 25,000 in 6 of 4,166.66/4,166.70: used rises by full price on purchase and does not change as instalments post; after 5 of 6, dues = used − last instalment
  - EMI 60,000 in 12 of 5,415: interest 4,980 is added across instalments and ends exactly at 64,980
  - purchase already in the checkpoint, turned into EMI: used unchanged; purchase not in it, turned into EMI: used unchanged
  - EMI from 31 Jan (review focus 1)
  - never confirmed: `nil`
- [x] Implement, run, commit.

### Task 4: Spending, home totals and budget

**Produces:** `ledger.spending(in: Month) -> Spending(total, byCategory)`; `ledger.homeTotals(on:) -> HomeTotals(inBank, cardDues, unconfirmed: [UUID])`; `ledger.emiStillDue(on:) -> Money`; `BudgetReport(budget:spent:emiStillDue:today:)` with `left, percent, daysLeft, safePerDay, level: .onTrack/.watch/.highAlert`.

- [x] Tests: bill payment is not spending, its fee is; refund lowers its category in its own month; family account spend and balance left out; investments left out of in bank; budget 80,000: spent 75,200 on 23 Dec gives left 4,800, 8 days, 600 a day, high alert; spent 50,000 on 10 Dec with 4,166.66 EMI due gives left 25,833.34 and 1,230.15 a day; 40,000 on 10 Dec is watch; 40,000 on 20 Dec is on track; 83,500 gives safe per day 0; last day; zero budget gives `nil`.
- [x] Implement, run, commit.

### Task 5: Note suggestions and keypad arithmetic

**Produces:** `NoteIndex(uses: [NoteUse(text, day)])`, `suggestions(for:limit:) -> [NoteSuggestion(text, matches: [Range<String.Index>])]`, `NoteIndex.clean(_:)`; `Calculator` with `press(_ key:)`, `display`, `value: Money?`.

- [x] Tests: "ch" returns starts-with, then word-start, then inside; ties by use count then recency; same note in different capitals appears once; "Refrigerator(5/6)" becomes "Refrigerator"; blank query returns nothing; emoji and Hindi notes; `120+80×2` = 280; `100÷3` = 33.33; divide by zero gives `nil`; third decimal digit ignored; delete works across operators.
- [x] Implement, run, commit.

### Task 6: No-spend streaks

**Produces:** `StreakReport(breakingDays: Set<Day>, answeredDays: Set<Day>, today: Day)` with `current, best, state(of: Day) -> DayState (.noSpend/.spent/.unanswered/.future), unanswered: [Day], nextReward: Int?, daysToNextReward`; `StreakReward.milestones = [3, 7, 14, 30, 100, 180, 365]`, `StreakReward.major = [7, 30, 365]`; `ledger.streakDays(ignoring: Set<UUID>) -> (breaking, answered)`.

- [x] Tests: 7 answered days gives 7 and next reward 14; a spend yesterday resets to 0; today unanswered keeps yesterday's count; an unanswered day pauses (neither counts nor resets); a late entry on a past day corrects current and best; EMI, bill payment, refund, family spend and ignored categories don't break; best survives a break; no history gives 0; 365 days has no next reward.
- [x] Implement, run, commit.

### Task 7: App project and design system gallery

**Produces:** `MyMoney.xcodeproj`, `Theme`, `AmountText`, `PrimaryButton`/`SecondaryButton`/`DangerButton` styles, `Card`, `IconTile`, `TickBar`, `Badge`, `EntryRow`, `Keypad`, `SegmentedPill`, `ChipButton`, `PillBar`, `StatusPill`, `BottomSheet`, `EmptyState`, `NoteSuggestionList`, `StreakChip`, `StreakWeek`, `RewardBadge`, `GalleryView`.

- [x] Project with file-system groups, so new files need no project edits; links local `MoneyCore`.
- [x] Tokens and components from the spec tables; text scales with the system setting; every icon-only button has a spoken label.
- [x] Gallery with four pages: sample home with streak flame, sample entry with live note suggestions and keypad, streak screen, all parts.
- [x] Build for the simulator with no warnings; check light, dark and large text by screenshot; commit.
