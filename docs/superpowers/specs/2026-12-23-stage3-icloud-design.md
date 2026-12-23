# Stage 3: iCloud

Follows [the main design](2026-12-23-money-app-design.md), above all its part on backup and export. Its wording and rules apply here too.

**Planned on 23 Dec 2026, not built.** It waits for Apple's paid membership. Nothing in the app changes until then.

## Why

The data must survive a lost or broken iPhone without anybody thinking of it, and a new iPhone should fill up by itself. It is for one person with one iPhone.

## What was decided

| Topic | Decision |
|---|---|
| Membership | Plan now, join later |
| Where the data shows up | On one iPhone. Two iPhones at the same time, and other people, are left out |

## What is there already, for free

The daily backup can go to a folder in iCloud Drive. It runs when the app is opened or left and something changed, keeps 30 days, and includes the photos. So the data can be safe today, without the membership.

| | Daily backup, now | With this design |
|---|---|---|
| Copy after changes | Yes | Yes |
| Setting it up | Pick a folder | One switch |
| Knowing that the copy reached iCloud | No, only that it was written on the iPhone | Yes |
| A new iPhone | Find the file and restore it | The app finds it and asks |
| Cost | None | US$99 a year |

For one iPhone, the bigger gain of the membership is something else: the app keeps opening for about a year after it was installed, not 7 days.

## Ways to do it

| Way | For | Against |
|---|---|---|
| **The app's own folder in iCloud Drive (chosen)** | Uses the backup that is built and tested. The iPhone uploads by itself, also when the app is closed. 30 days to go back to | Not for two iPhones at the same time |
| Entry by entry, with Apple's sync engine (CKSyncEngine) | Two iPhones can both add entries | Much more to build and to go wrong. Not needed for one iPhone |
| SwiftData's built-in sync | Little to build | Apple's staff say it deletes the data on the iPhone when iCloud is turned off for the app, on purpose. Not acceptable here |

## Rules

1. **The iPhone has the real data.** iCloud only gets copies. Nothing in iCloud ever changes or deletes something in the app by itself.
2. Turning iCloud off, signing out, a full iCloud or no internet never touches the data in the app.
3. Off until the user turns it on, because their money data leaves the iPhone.
4. "Saved in iCloud" is only said once the upload is finished. Until then it says "Waiting to upload".
5. An empty app never saves a copy, so a new iPhone can't replace a good one.
6. Bringing data back always shows what is inside first, and keeps what it replaces. This is the restore that exists.
7. The last 30 days are kept, and each photo once.
8. A copy that hasn't reached iCloud for 3 days is said once when the app opens, like a failed backup now.

## The screens

Settings, Backup and export. The new section comes first, and the daily backup to a folder stays below it for those who want both.

```
 iCloud
 +--------------------------------------+
 | Copy to iCloud                  [on] |
 | Saved in iCloud: Today, 4:10 PM      |
 +--------------------------------------+
```

| Situation | What it says |
|---|---|
| Off | Keeps a copy of everything in your iCloud. A new iPhone can pick it up. |
| Uploading | Waiting to upload |
| iCloud off or signed out | iCloud is off on this iPhone. Your data is still here, but it isn't being copied. |
| iCloud full | Your iCloud is full. The last copy is from 21 Dec. |

**A new iPhone.** The app opens empty and looks in iCloud. When it finds a copy, Home shows this above the other ways to start:

```
 Welcome back
 Your data from 23 Dec 2026, 4:10 PM is in iCloud.
 6 accounts, 1,240 entries

 (       Bring it back       )
        Start without it
```

"Bring it back" opens the restore page. Without internet it says that it couldn't look, not that there is nothing.

**An old iPhone that is still used.** Both save their own files, and neither replaces the other's. They don't come together. The app says once: "Another iPhone also saves copies here. Use MyMoney on one iPhone only."

## Who can read it

- The copy is in the user's own iCloud. Nobody gets it from the app, and it uses the user's iCloud storage.
- With Apple's normal settings, Apple holds the keys. With Advanced Data Protection, which the user turns on in the iPhone's settings, only their own devices can open it. The page says so in one line.
- The folder is visible in the Files app. So the copies can be reached even when the app doesn't open.

## Moving to the paid membership

This is the part that could lose data, so it comes first and slowly.

1. **The user joins** in Apple's Developer app on the iPhone: legal name, two-factor sign-in, US$99 a year. Apple may take a while to approve it. I never enter their sign-in or payment details.
2. Before anything else, a full backup file with photos is saved in iCloud Drive and on this Mac. It is opened again and its accounts, entries and totals are compared with the app.
3. Then check whether the paid membership signs with the same team ID as the free one.
   - **Same:** install over the app, as always.
   - **Different:** iOS probably refuses to install over it. Then the new version goes next to the old one, as a second app with its own ID. The backup is restored there and compared. The user deletes the old app only after that.
4. The app is never deleted first to make room for the new one.

The ID of the app and the name of its iCloud folder can't be changed easily later. Choose them before the first copy is saved, with a public release in mind.

**When the membership ends:** the app stops opening once its signing runs out, and iCloud copies stop. Before that date, save a backup file and go back to the free signing. The app should warn 30 days ahead.

## Order of building

1. **Move to the paid membership**, as above.
2. **Copy to iCloud:** the switch, the copies, and what it says about them.
3. **A new iPhone:** finding the copy and bringing it back.

Each step ends tested and pushed. Then the app goes on the iPhone.

## How it is checked

- **Automatic tests**, with ordinary folders in place of iCloud: an empty app saves nothing; a failed copy changes nothing in the app; both kinds of backup work next to each other; the newest copy is found by the time inside the file, not by its name; one that is still in iCloud only is not taken for damaged.
- **On the real iPhone, with a separate test app and invented data**, so the real app isn't touched: add entries offline and see them arrive later; turn iCloud off and on; delete the test app, install it again and bring the data back.
- **Photos:** all of them are back after restoring, and the ones that aren't are counted.
- Light, dark, very large text and VoiceOver, like every screen.

## What it takes

- The iCloud Documents capability and one iCloud folder for the app. Asking for that folder must not happen on the main thread, because it can take long.
- `Backups` saves to one place now. It gets a second one with the same rules, not a copy of the code.
- Sizes, measured with invented data: 10,000 entries make a file of 404 KB, so 30 days are about 12 MB. 600 photos took 68 MB.

## If two iPhones are wanted later

Then the second way is the right one. A trial on the Mac showed that the storage is ready for it:

- What was added, changed or deleted can be read from the storage's own history, without touching each place that saves something. It also tells the app's own changes from those that came from iCloud.
- A deleted entry's ID can still be read, after one small change to the tables. 5,000 entries stayed as they were.
- EMI instalments, repeating entries and card bills get the same ID on every iPhone, so they wouldn't be added twice. Budgets and no-spend days would need that too.

## Not sure yet

| Question | When it is answered |
|---|---|
| Does the team ID change with the paid membership? Apple's pages don't say | Right after joining, before installing |
| Can copies be tried in the simulator? Apple's pages don't say | Step 2. The real iPhone is used either way |
| Price in rupees | Apple's Developer app shows it before paying |

## Sources

- [Apple: enrolment and price](https://developer.apple.com/support/enrollment/) and [what a free account can do](https://developer.apple.com/support/compare-memberships/)
- [Apple: iCloud folder of an app](https://developer.apple.com/documentation/foundation/filemanager/url(forubiquitycontaineridentifier:)) and [finding files in it](https://developer.apple.com/documentation/uikit/synchronizing-documents-in-the-icloud-environment)
- [Apple: who holds the keys](https://support.apple.com/en-in/102651)
- [Apple: CKSyncEngine](https://developer.apple.com/documentation/cloudkit/cksyncengine-5sie5) and [its sample](https://github.com/apple/sample-cloudkit-sync-engine)
- Developer forums, seen only through a search and not read in full: [built-in sync deletes the data on the iPhone](https://developer.apple.com/forums/thread/766668), [a paid signing lasts a year](https://developer.apple.com/forums/thread/712540)
