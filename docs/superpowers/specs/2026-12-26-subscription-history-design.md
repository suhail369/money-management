# Past subscriptions, sign-up email and UPI wallets

**Goal:** replace a hand-kept sheet of subscriptions. It lists the ones that were cancelled as well, with the day they were cancelled and the email used to sign up. Builds on [Subscriptions and EMIs](2026-12-26-subscriptions-design.md).

## What the app was missing

| Column of the sheet | Before | Now |
|---|---|---|
| Platform, purchase date, renewal date | Yes | Yes |
| Day the discount ends, amount, renewal amount | Yes | Yes |
| Free at first | No, the price had to be above zero | Price 0 with a discount, shown as Free |
| Cancellation date | No, removing one deleted it | **Past subscriptions** |
| Sign-up email | No | Yes |
| Words about the discount, a price in dollars | No | Notes |

## Past subscriptions

A past one has a name, start, day it was cancelled, day it was paid until, price, renewal price, how often, email, notes, account and category. All but the name, start and price can be unknown, because old ones often are.

- **"I cancelled it"** on a running one moves it to the history with today as the day. Undo brings it back exactly.
- One that ended before the app knew about it is added by hand.
- **"Start again"** opens the form of a new subscription with everything filled in. The old one stays in the history.
- The history is at the bottom of the Subscriptions page, the one that ended last first.

**Chosen:** a past subscription is a thing of its own, not a repeating entry that was stopped. So it can never add an entry, warn, count in a total, or keep an account or category from being deleted.

**Not chosen:** *a cancelled mark on the repeating entry.* Every place that uses repeats would have to remember to skip it, and it needs an account, which nobody remembers for one from years ago.

Rules:
- One ID is either running or past, never both.
- When its account or category is deleted, the past one stays, without it. When the entries move to another account, it moves along.

## Free at first

The price can be 0 when there is a discount with a full price and its day. Nothing is added on days that cost nothing. The renewal is the first payment, so the warning comes before the free time ends, which is when it matters most.

## UPI wallets

The account kind "Wallet" is now called "UPI wallet", and offers the usual names (Google Pay, PhonePe, Paytm, Amazon Pay) as buttons that fill in the name. The form says when to use one: only for money kept in the app itself. A UPI payment straight from a bank belongs to that bank account, or else its balance is wrong.

## How it is stored

A new kind of record for past subscriptions, and two texts on a repeating entry. Everything has a default, so old data opens as it is. In backups all of it is optional, so older ones still open.

## How it is checked

- Tests for cancelling, undoing, starting again, free time, storing, backups, and deleting accounts and categories.
- The simulated lives of the app cancel, change and delete past subscriptions too.
- A database made by the version before opens with everything in it.
- In the simulator: light, dark, very large text, only past ones, and every button.
