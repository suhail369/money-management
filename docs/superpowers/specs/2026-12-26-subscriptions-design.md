# Subscriptions and EMIs

**Goal:** see every subscription on one screen, with when it started, the next payment, the discount, the price after it and the renewal date. Know in time when one renews, while it can still be cancelled. See every EMI the same way.

## What a subscription is

A repeating expense that knows a little more:

| Detail | Meaning |
|---|---|
| Started | The day the user signed up. It can be years before the app knew about it |
| Price now | What each payment costs today |
| How often | Every week up to every year, like any repeating entry |
| Next payment | The day the app adds it, once, by itself |
| Discount | Off, or a full price and the day it starts |
| **Renewal** | With a discount: the first payment at the full price. Without one: the next payment |

- From the first payment at the full price on, the app adds the full price. Budget, "still to come" and the widgets count it too, because they all use the same function.
- A yearly plan with a cheap first year is the same thing: the next payment is already at the full price, so that is its renewal.
- A free trial needs nothing extra: the next payment is the first day that costs something.
- Only spending can be a subscription. One on a hidden account is paused, like every repeating entry.

**Chosen:** build on repeating entries. Payments add themselves once, Undo and backups work, and a repeating entry can become a subscription with one tap.

**Not chosen:**
- *A list of its own, apart from entries.* Every payment would have to be typed as well, and the two would drift apart.
- *Guessing subscriptions from old entries.* It would be wrong often enough to be annoying. Can come later.

## When one is coming up

- Within 7 days of a renewal its card gets a **red line** along the side and its renewal is in **red text**, such as "Renews in 3 days". The words say it too, so colour is never the only sign. It moves to the top under "Renews soon".
- When the price goes up, the card says from what to what.
- Home shows it as well.
- While a discount runs, the cheaper payments in between don't turn red. Otherwise a monthly one would be red all the time, and the one that matters would not stand out.
- A weekly one turns red only 3 days before: never earlier than halfway between two payments. A daily one never does.
- **Notification**, when turned on: 7 days before and again the day before. The days can be changed in Reminders, and the red follows the same number. Never an amount, like all reminders. The page itself offers to turn it on, because iOS has to ask first.

## The screens

- **Home** gets one card, below the budget: Subscriptions and EMIs, each with what it costs a month and what comes next. It can be moved and hidden like the others.
- **Subscriptions**: the cost a month on top (a yearly one counts for a twelfth), then one card for each, with all details in view. A tap opens it, to change or remove it.
- **EMIs**: what goes out each month and what is still to pay, then a card for each with its price, the day it was bought, the next and the last instalment, how many are left, and the bar of its page. Paid off ones stay below.
- An EMI doesn't turn red. Its instalments come with the card's bill, which has its own reminder, so there is nothing to decide.
- Both are also in Settings, and holding + offers a new subscription.
- Removing a subscription keeps its past payments, and says that it doesn't cancel it with the seller.
- "Not a subscription" turns one back into an ordinary repeating entry. That has a single price, so it takes the one of the next payment.

## How it is stored

Three optional fields on a repeating entry: the start, the full price, and the day it starts. Old data opens as it is. They are optional in backups too, so older backups still open.

## How it is checked

- Tests for the price on each day, the renewal, totals, reminders, old settings, storing, backups and Undo.
- The simulated lives of the app add and change subscriptions too.
- A database made by the version before opens with everything in it.
- In the simulator: light, dark, very large text, an empty page, a renewal coming up, a price going up.
