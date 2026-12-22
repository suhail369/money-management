# Accounts and cards: build steps

**Goal:** add banks and cards, set the real balance or available limit, share limits, pay a card bill, and have the phone remember it all.

**Spec:** `docs/superpowers/specs/2026-12-23-money-app-design.md`, stage 1 step 5. Done before import (step 4), which waits for the export file.

**Architecture:** a second target, `MoneyStorage`, holds the SwiftData records and one `MoneyStore` that screens read from. After each change it saves, then rebuilds the `Ledger`, so every number on screen still comes from the money rules. Its tests run on the Mac.

## Rules this step adds

1. **Changing a limit asks for the available limit again.** Otherwise a raised limit would look like spending, and a corrected typo would look like a raise.
2. **A card inside a shared limit keeps "amount owed" as its own kind of checkpoint**, so an old available limit is never read as money owed.
3. **A limit of ₹0 counts as not set.**
4. A bank account can't turn into a card or the other way round, because its confirmed figure would change meaning.
5. An account with entries can be hidden, not deleted. Names must be unique, because import matches accounts by name.
6. A payment dated the day a figure was confirmed asks "already in that figure?" for each side.
7. A failed save changes nothing on disk or on screen.
8. When confirming, recent entries start ticked as "already in that figure". Only one you unticked last time starts unticked. An entry added after the last figure is new, not unprocessed.
9. A hidden account is left out of the totals on Home, and the app says so where you hide it.

## Tasks

- [x] **Money rules:** `.cardOwed` checkpoint, `Ledger.figure(for:on:)`, `Ledger.adding(_:)`, `Ledger.reviewItems(for:on:)`, `AmountInput`.
- [x] **Storage:** records shaped for iCloud (defaults, no unique rules, UUID links), `MoneyStore` with save, hide, reorder, delete, limit groups, confirm, pay bill, delete and restore entry. Tests cover reopening from disk, each rule above, and speed with 10,000 entries.
- [x] **Home and navigation:** empty state, in bank, card dues, accounts, cards, family, other accounts, "confirmed 12 days ago".
- [x] **Account and card form, shared limit form, arrange and hide.**
- [x] **Confirm balance and pay card bill**, each showing the result before saving.
- [x] **Check** light, dark and large text in the simulator; quit and reopen to prove the data stays.
