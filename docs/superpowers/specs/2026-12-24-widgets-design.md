# Widgets

**Goal:** see the money in bank, the card dues and what is left of the budget on the Home Screen, without opening the app. And add a spend from there with one tap.

## The four widgets

| Widget | Size | Shows |
|---|---|---|
| In bank | small | the same total as Home |
| Card dues | small | everything owed on the cards so far |
| Budget | small | what is left of the month's budget or how much is over, On track / Watch / High alert, the ruler with today's mark |
| All in one | wide | all three |

- The figures follow the rules of Home. Family accounts, hidden accounts and savings you can't spend today stay out.
- When an account or limit isn't set yet, the total leaves it out. The widget then says how many are missing.
- Without a card or a budget, the widget says how to get one. A small zero would look like a real figure.

## What a tap does

- A tap anywhere on a widget opens **New entry**, an expense for today with the keypad ready. Closing it shows the page that was open before.
- Only a widget that asks for something leads there instead: without a card to Card bills, without a budget to Budget, without any figures to Home.
- A form that is open stays, so nothing typed is lost. If it isn't a new entry, New entry comes after it is closed.
- A new entry left open over midnight moves to the new day, as long as nothing was typed in it.
- With the app's lock on, the lock comes first.

## How the figures get there

A widget is a separate program. It can't open the app's database, and iOS stops it when it uses much memory.

**Chosen:** the app works the figures out and leaves them in a small file, `glances.json`, in a folder that only the app and its widgets can read (an app group).

- It does so after every change, when it opens and when it is left. Widgets are drawn again only when the file really changed.
- The file holds **31 days ahead**. Instalments and repeating entries come in on their day and a new month starts with a full budget, so the widgets are also right when the app stays closed. The days ahead come from the same function that adds those entries in the app (`MoneyState.after(.dayCame)`), so the two can't disagree.
- After those 31 days the widgets say "Open MyMoney to see your figures" and show no old ones.

**Not chosen:**
- *Move the database to the shared folder, so the widget reads it.* All real data would have to move once, for a file of a few numbers.
- *Only today's figures.* They would be wrong after midnight on the day of an instalment, and on the first of the month.

## Privacy

- The file holds only what the widgets show: totals and the budget. No names, accounts or entries.
- The widgets have the highest data protection, so iOS hides them while the iPhone is locked.
- There is no Lock Screen widget. Reminders leave amounts out for the same reason.
- The app's own Face ID lock doesn't hide widgets. The page of the lock says so.

## Looks

- The cards, icons, amounts, badge and ruler of the app, in light and dark.
- Long amounts get smaller and are never cut off. Text grows with the iPhone's setting up to a size that still fits, because a widget can't scroll.
- On clear and tinted Home Screens iOS paints everything white and keeps only how see-through it is. There the coloured tiles and the badge lose their background, and the ruler's unused marks are fainter.

## How it is checked

- Tests for the figures, the file, the change of day and the taps.
- In the simulated lives of the app, the figures worked out up to 10 days earlier must equal those of Home when the day comes.
- In the simulator: light, dark, clear and tinted, the largest text, over budget, amounts in crores, no card, no budget, an unreadable file.
- Taps in the simulator: on every widget, with the app closed, with its lock on, after midnight, and over a half typed entry, another form, a page's own sheet, an entry's details, a photo and the keyboard of the search.
- Only on a real iPhone: that the widgets are hidden while it is locked. The simulator has no passcode.
