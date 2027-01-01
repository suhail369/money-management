# Loans

**Goal:** see what is still owed on a home, car or personal loan, when it closes and what it costs until then. Change the rate, EMI or tenure when the bank does. Work out what paying more would save, and turn the answer into a payment.

All figures here are invented: ₹24,00,000 owed on 1 January 2027 at 8.50%, with an EMI of ₹25,000 on the 5th.

## What a loan is

An account of the kind Loan, plus details of its own: sanctioned and disbursed amount, rates with the day each one started, EMI and its day, first EMI, and the months the bank says are left. An account without these details works as before.

- **Owed** = the figure confirmed last + interest since − payments since.
- Interest is worked out and never saved as an entry, so it can't be counted as spending.
- On each day, interest is what is owed at the end of the day × rate ÷ 365. It is added on the last day of the month, which is how Indian banks charge a floating-rate home loan. Between month ends the app shows the amount without the running interest, like the bank.
- The interest of a month is rounded to whole rupees, as on bank statements. Everything else is in whole paise, and the same input always gives the same result.
- A rate is valid from a day on. A change that is entered late is still right, because each day uses its own rate.

### Figures around the end of a month

Banks add the interest in the night after the last day. On that day and the first three days of a month, the form asks whether the interest is in the figure already. Usually it isn't on the last day, and is from the 1st on. When it isn't, the app adds it the next day.

## Payments

**A payment is an expense that also has a "to" account, the loan.** It counts as spending once, lowers the account that pays, and lowers the loan.

- The EMI is a repeating entry with a fixed ID that follows from the loan's, so there is one at most. Changing the EMI on the loan changes the entry, and the other way around.
- Extra payments are ordinary repeating entries, once a week up to once a year. One can have a last day. After it the repeating entry is removed, and the closing date counts only the payments until then.
- The last payment is cut to what is owed. After that nothing is added any more, and the page says the loan is paid off.
- A payment never ends a no-spend streak, and the month summary never suggests to stop it.
- Deleting a loan removes its details and repeating payments. Past payments stay as normal spending, so the app doesn't ask what should happen to them.
- A transfer to a loan still works, and isn't spending. The entry form says so.

**Not chosen:**
- *A transfer with a switch "counts as spending".* Every rule about transfers would need an exception.
- *Splitting an EMI into interest and loan paid off.* The bank only knows the split at the end of the month, and a correction would change old entries.

## History

A loan is often older than the app. Its past can be kept with it, as lines like those on a statement: paid out, payment, interest, and fee or insurance.

- The lines belong to the loan and aren't entries. So they never count as spending, and don't change the amount owed, which still comes from the confirmed figure.
- After the last line the history goes on by itself, with the payments in the app and the interest it works out. Where the bank's figure was different, a line says by how much, so the totals always explain what is owed.
- A line that doesn't come from a statement is marked "Worked out".
- Backups have the lines, and Undo brings them back with the loan. Deleting the loan deletes them.

**Not chosen:** *importing old payments as entries.* They would change the spending of months that are over, and their balances.

There is no form for these lines yet. They can only come in with a backup.

## Screens

1. **Home → Loans.** A card for each loan: how much is paid off, what is still to pay, closing month, next EMI, and a red line when money is short. The section can be moved and hidden like the others, and only shows when there is a loan with details.
2. **Loan page.** Amount owed, closing month, EMIs and interest left, rate and EMI. Payments and activity below.
3. **Loan form, payment form.** Like the other forms of the app.
4. **Rate, EMI or tenure changed.** The new rate and its day, then what the bank did: kept the EMI, changed it, or set a tenure, for which the app works out the EMI. Before and after are shown before saving.
5. **Calculator.** *Pay more*: an amount, once or repeating, and an EMI that grows each January. *Finish by*: the extra it takes to close by a month. *Rate*: another rate, with a one-time cost. Below it, ready ways to save, the largest first. Nothing is saved until the user goes on to a form.
6. **Year by year.** Interest and loan paid off from April to March, and what is left.
7. **Loan history.** What was paid so far and where it went, then one financial year at a time with its totals and every line. Only there when the loan has a history.

The bank's number of months is often higher than the app's, because banks keep counting their first plan. The loan page shows both and says why.

## When money is short

The account that pays the EMI is looked at on the day of the next one, with every repeating entry that comes in or goes out by then. When it isn't enough, the loan shows it in red. With the reminder on, a notification comes 3 days before and the day before. It names the account and the loan, never an amount.

## Limits

- The app is offline, so a new rate has to be entered when the bank announces it.
- A bank that counts 366 days in a leap year, or charges on monthly balances, differs by a little. Confirming the amount now and then puts it right.
- The calculator gives figures, not financial advice. It says so.

## How it is checked

- The expected results in the tests come from a separate calculation that goes day by day: closing day, number of EMIs, and interest to the rupee.
- The simulated lives of the app also add, change, pay and delete loans.
