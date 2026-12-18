# Session Log

Date-stamped log of what each work session accomplished.

---

## 2026-12-18 — 0.4.28: calls in the browser noticed sooner, which meeting records, talk time colors, new folders, calendar changes within a minute (W31)

- Branch `claude/project-thread-9bcuro`, from `main` at f0b8c57
- The maintainer's six asks after a day of calls. First a read-only look on their Mac: their browser's windows can't be read through Accessibility, so a Meet call there was never found, and recordings started by hand never stopped. See DECISIONS.md and KNOWN_ISSUES.md
- `BrowserCalls` and `CallEvidence` (OmanCore): a browser's call from the extension's Meet codes, the calendar, or 15 s of microphone; `CallWatcher` reads the main and focused window too, keeps a call while its app listens and takes a surer word on it; `MeetingsController` offers microphone-only calls, records only sure ones by itself, and renames the recording as the call gets surer
- Menu bar: "Recording" with the meeting's name, app and since when, in the meeting item's menu and the wave's; the sign's help tag says the name
- Talk time: `MeetingTalkTime.colors(of:count:)`, 8 colors per mode in `HomePalette.voices`, hover on a part of the bar or a name
- `FolderSuggestions.newFolders` and `FolderOffer`: a folder to make where none fits; File Suggested on Unfiled makes them. The chip says less in a narrow row
- Calendar: `changes(in:since:)` asked every minute, a full read on a change or after 30 minutes; the app follows Coming Up from launch
- Site, README and Settings texts; 0.4.28's notes carry 0.4.27's two lines, as 0.4.27 wasn't released
- Linux (OmanCore): 35 tests in 4 suites pass. On the maintainer's Mac (macOS 27): 1,176 tests pass and the app builds with no new warning; 24 pictures drawn off screen of talk time, new folders and Settings. The first round found the New Folder chip squeezing meeting names on Unfiled at 700 points, fixed in the second
- Not tried: noticing and ending a real call, the calendar check in the running app, real pointer hover

---

## 2026-12-17 — 0.4.27: a long meeting's transcript scrolls more smoothly

- Branch `claude/project-thread-f42gjq`, from `main` at 31b645a (the menu bar's meeting item, also in 0.4.27)
- The maintainer found the transcript of a 20-minute Meet call laggy to scroll. A temporary test on their Mac scrolled a copy of that meeting's shape (101 turns, 36 pictures, invented words) off screen, in 21 runs with parts of the page switched off one at a time. The cause was the card under the transcript: its clip and shadow made AppKit put 36 layers as tall as the transcript under the text. See KNOWN_ISSUES.md
- Fix: `meetingSheet()` draws the shadow from the card's shape alone and clips nothing. Same look: what lies on each card keeps clear of its corners
- On the maintainer's Mac (macOS 27): 1,142 tests pass and the app builds, with no new warning. Not measured on screen

---

## 2026-12-17 — 0.4.26: the meetings list after OmanAI starts

- Branch `claude/project-thread-pf7r9j`, from `main` at 5cbe3ec (0.4.25)
- After updating to 0.4.25 the maintainer saw "0 meetings" and no folders. A read-only copy of their database on their Mac held all 6 meetings, 112 turns and the folder, and the running app wrote the same file. The cause was in the window, since 0.4.18: its read never filled the meetings list; only a change to the meetings did. See KNOWN_ISSUES.md
- Fix: the window's read reads the list too, until a change to the meetings has. New test `WindowReadingTests.theFirstReadListsTheMeetingsKept`
- On the maintainer's Mac: 1,142 tests pass and the app builds. A copy of their database, read the way the window reads, lists the 6 meetings and the folder; with 0.4.25's code it listed none

---

## 2026-12-17 — 0.4.25: the meetings list, suggested folders, and Your words in transcripts (W30 steps 4 to 6)

- Branch `claude/project-thread-pf7r9j`, from `main` at bfaa6af (0.4.21), merged with 0.4.22 (0851995)
- Planned as 0.4.23, 0.4.24 and 0.4.25; the maintainer had them go out as one release, 0.4.25. Its notes carry 0.4.22's too, whose release run was cancelled before it started, and 0.4.21's, whose run built the app but got no GitHub runner to publish it. Both tags stay on GitHub, unpublished
- Step 4: a meeting's row has its name over who was there; Unfiled is a sidebar row and a chip; Select picks several meetings to move, copy or delete, and selected rows that touch join, among turns too; meetings drag onto a folder or Unfiled, and folders drag into order (`position` column, migration v14, an iCloud field); a search shows the first turn that says the words
- Step 5: `FolderSuggestions` finds the folder for a meeting in none from its calendar series (`calendar_series` column, migration v15, an iCloud field), its people, their company or its name, with no model. "Move to" where the folder would show; on Unfiled each meeting's reason, a folder pop-up and Move, and File N Suggested; Settings › Meetings › Transcripts › Suggest folders
- Step 6: a meeting's transcript writes Your words the person's way, in everyone's turns, off the main thread. Close spellings are found without working out every edit distance: the same results on 20,000 made-up texts, and an hour of talk with 50 words took 1.8 s instead of 33 s in a debug build
- Checked on GitHub's Mac (macOS 26) at step 6: 1,141 tests pass and the app builds. On the maintainer's Mac (macOS 27): 1,144 tests pass and the Mac and iPhone apps build. 37 pictures drawn off screen with invented meetings showed the rows, Select, Unfiled, the suggestions with their reasons, a meeting's page and Settings as designed. They also showed a long folder name running the chips off the edge with tabs, a meeting's folder pop-up as wide as the longest folder name, which cut the meeting's date and length, and a search keeping the shelf's full count. Fixed and drawn again: a long folder name ends in "…" at 170 points with the chips after it in reach, the pop-up is 180 points wide and the whole date line shows, and a search counts the meetings it found. The 1,144 tests pass again and the app builds
- Not tried on screen: dragging meetings and folders, and suggestions from a real calendar

---

## 2026-12-17 — Names and screen pictures after a real Meet call (0.4.22, published in 0.4.25)

- Branch `claude/project-thread-jos9za`, from `main` at 8c0fdd1 (0.4.20)
- The maintainer's six-person Meet call left most of the others' lines as "Others" and pictured the people's tiles, not their own share. Read from the call's notes and pictures on their Mac: Meet had moved the call into its picture-in-picture window, which leaves the tab without tiles, redrew all of them on each return, no longer marks the person's own tile, and the browser ran a day-old helper from a deleted test build that ignored share messages (KNOWN_ISSUES.md, 2026-12-17)
- Names: `HeardSpeakers` in MeetNames.swift gives each of the others' words, and then each unnamed turn, the person Meet showed speaking, finds the person at this Mac by their showing, and leaves out presentation tiles and redraws. `MeetNames.nameAgain` names the last week's meetings again when OmanAI starts. Replayed on that call's notes: 14 of its "Others" lines take names; the 9 minutes with no notes stay "Others"
- Extension 1.2.0: audio-hook.js hears who speaks from the call's sound streams while the Meet tab is hidden, the call is in Meet's picture-in-picture window or the tab shows no tiles (`TileView`); presentation tiles never speak; the 1.5 s after the tab comes back are ignored; a Meet page that shows the call's tiles says "nobody shares"; the person's own share is pictured whatever it is; the extension reloads itself after an update while no Meet or Teams page is open
- The app: in Meet, while the extension is heard, no word on shares means no pictures; the whole screen is pictured when shared. The browser's helper ends once its file is replaced or deleted (`FileStamp`)
- Checked in the cloud only, the maintainer's Mac being asleep: OmanCore and the helper build in Swift 6 mode on Linux, where 21 name, share and helper tests pass; 18 extension tests pass under node; a simulated Meet page (jsdom) gives the right names through a hidden tab, a tab hidden from the start, the call in a picture-in-picture window with the tab in front, a slide change and a redraw. On GitHub's Mac (macOS 26) and then on the maintainer's (macOS 27), 1,116 tests pass and the app builds. The call's 36 pictures show no own share, and one shows the tab's placeholder for Meet's picture-in-picture window where the notes stop, which led to the last change. A real call is still to come
- 0.4.22's tag was pushed, but its release run was stopped before it began: the maintainer had 0.4.21 to 0.4.25 go out as one release, 0.4.25. Once 0.4.25 was installed, the extension was reloaded on their Mac from Terminal with the browser's command line tool: the browser had been running 1.0.0 all along and now runs 1.2.0, the helper from the deleted test build ended, and the Meet start page opened before the reload was reloaded too. The extension is in one of the browser's four profiles (KNOWN_ISSUES.md, 2026-12-17)

---

## 2026-12-17 — 0.4.21: Write, and a call's recording stops by itself (W30 step 3)

- Branch `claude/project-thread-pf7r9j`, from `main` at 8c0fdd1 (0.4.20)
- Step 3: Write, a page over the page it was opened from, from a toolbar button left of Record. Proofread, Rewrite, Explain and the person's actions are one switch beside the title and run as soon as one is picked; Your Text is on the left, the Result on the right, and Describe your change sits in a floating glass bar. Open in Write is on a dictation's row and on a meeting's selected turns. The page runs on a panel model of its own that keeps every result on the page
- During a call, the maintainer asked to choose how a recording shows in the menu bar; after it, for the recording to stop by itself when the call ends. Settings › Meetings › Recording has While recording (Dot and Time, Dot Only, Time Only, Off) and Stop when the call ends (after 10 seconds, the new default, 30 seconds, a minute, or never). A recording started by hand takes the call found while it runs and stops with it (DECISIONS.md, 2026-12-17)
- Checked on the maintainer's Mac: the tests passed and the Mac and iPhone apps built. Pictures drawn off screen with invented text showed a result being written starting at the foot of its pane, the buttons under the panes breaking onto two rows in a narrow window, two of the talk time's three voices alike in Dark Mode, and a subtitle in Settings that read badly. All fixed
- On GitHub's Mac (macOS 26), 80 tests failed at once while the test process stalled; a pasteboard test read a promise off the main thread (KNOWN_ISSUES.md, 2026-12-17). After the fix, 1,107 tests in 131 suites pass there and the app builds

---

## 2026-12-17 — 0.4.20: Recent lists dictations and meetings together (W30 step 2)

- Branch `claude/project-thread-pf7r9j`, from `main` at b93ffd2 (0.4.19)
- Home's Recent is one list of dictations and meetings, newest first, with All, Dictations and Meetings and no search. A meeting's row says how long it ran and who was there and shows its folder; a click opens it. Every row keeps a place for Copy. The Mac's Dictation page uses the same rows. Settings › General › Dictations shown is Shown in Recent
- New: `MeetingPeopleStore.peopleByMeeting()` and `MeetingStore.speakerNamesByMeeting()`, every meeting's invited people and named speakers in one query each
- 0.4.19's release ran four times: GitHub had no macOS runner twice, then three clipboard tests timed out while its machine stalled for about 7 seconds (KNOWN_ISSUES.md, 2026-12-17). Their wait limit is 15 s now
- Checked on the maintainer's Mac in one round: 1,091 tests pass, the Mac and iPhone apps build, and 15 pictures drawn off screen with invented data show one line per row at 900 and 700 points, the people and folders on meeting rows, Copy in the same place on every row with nothing moving, the three empty texts, and Dark Mode. The folder chips share the row's baseline, so they sit about 1 point lower than the badges, which are centred on the line

---

## 2026-12-17 — 0.4.19: Home shows dictation and meetings together (W30 step 1)

- Branch `claude/project-thread-pf7r9j`, from `main` at 0c72442 (0.4.18)
- The maintainer asked for the app redesigned around dictation and meetings together, approved the drawings and picked the recommended option of each of four choices; built in six steps, each released on its own (PLAN.md, W30; DECISIONS.md, 2026-12-17)
- Step 1: Home has a Dictation card and a Meetings card (with the next call from Google Calendar), four tiles (Streak, Speed, You Spoke, Top Folder), the year map with Meetings beside Words and Fixes, and the stretch's dates in its title. The Dictations page is the Dictation page, with Time Saved, Fixes, Your English and Where You Dictate. The window opens 900 points wide
- New: `MeetingStore.talkByMeeting()`, one query for how long each meeting's speakers talked
- Checked on the maintainer's Mac in two rounds: the first found one test failing every time (KNOWN_ISSUES.md, 2026-12-17), the days' labels off their days and running together at 700 points, a flat line drawn over an empty week, units after a dash, and the next call's app never fitting at 900. All fixed; after the second round, 1,084 tests pass and the Mac and iPhone apps build. The shortest Fixes note and a narrower margin for the labels came after that round, checked in the cloud only
- Not changed: the site's picture of the window still shows the old Home; it is redrawn once the redesign's pages settle

---

## 2026-12-17 — 0.4.18: a faster window and clearer Settings (W29)

- Branch `claude/project-thread-2z6r7a`, from `main` at cf73c6a (0.4.17)
- At the maintainer's request, a plan for speed, Settings and refactoring, then all of it built (DECISIONS.md, 2026-12-17): one copy of the settings that every part shares; the window reads its data only when it changed, away from the main thread, with signposts for launch, reloads and readings; Settings › Meetings in three parts, a Tidy part in Dictation, the panel's switches in Writing; one line under each row; a meeting's page worked out once, thumbnails drawn off the main thread, and only the level bars redrawn while recording; a long Parakeet dictation reads only its end; after a call the speaker split runs beside the reading
- The first try at settling a long dictation never settled on the Mac: Parakeet's word times leave no gap between words. The pause is now found in the sound (KNOWN_ISSUES.md, 2026-12-17)
- Measured on the maintainer's Mac (macOS 27.3): a 44-second dictation with Parakeet Ultra finished in 0.19 s, against 0.44 s for one reading of all of it; no reading passed 15 s of sound, and the text was word for word the same as one whole reading. After an 18-minute call, reading and the speaker split took 51 s one after the other and 37 s side by side, so about 2 minutes instead of 3 for an hour
- Settings drawn off the screen there, with invented data: every row's text fits one line on all 15 pages and each part of Meetings fits the window; Dictation's Model, General, Writing and Shortcuts scroll
- On the maintainer's Mac: 1,071 tests pass, 31 of them new, the live Parakeet tests pass, and the Mac and iPhone apps build. Not tried on screen: the window with thousands of dictations

---

## 2026-12-17 — 0.4.17: what trying 0.4.16 on the maintainer's Mac found

- Branch `claude/project-thread-x0o5xi`, from `main` at 024c765
- At the maintainer's request, the installed app was updated through its own updater (0.4.10 to 0.4.15, then 0.4.16, whose publish job had waited for a runner and was run again) and tried with invented content and a solo Zoom call. What worked, what didn't and what was tried: KNOWN_ISSUES.md, 2026-12-17
- Fixed: screen pictures in Zoom only of its meeting window, and none while the call's app has let go of the microphone; a recording's time with no room beside the notch, or hidden behind macOS's "«", moves to OmanAI's icon, and a next call's name with no room gives way to its time; More's "⋯" drawn as a character. DECISIONS.md, 2026-12-17
- Whether macOS shows the meeting item is read from Accessibility (`MenuBarItems` in SystemBridge), as macOS 27 hid it while its frame looked on screen
- Export Data and Import Data were tried with a backup of the real data, which was then deleted; nothing was imported
- On the maintainer's Mac (macOS 27.3): 1,040 tests pass, 5 of them new, and the Mac app builds

---

## 2026-12-16 — The browser extension in the Chrome Web Store

- Branch `claude/project-thread-yhrzcw`, after 0.4.16's work on `main` at f07c317
- `mac/scripts/webstore-zip.sh` writes the store's upload: the extension without its tests and without the manifest's `key`, which the store refuses. Checked: the zip's manifest parses and has no key
- docs/WEBSTORE.md holds the listing, the privacy answers, the reviewer's notes and how to upload a new version. The docs' heading for the extension names Teams too
- On the maintainer's Mac, through their browser's command line for agents: a draft item, agijkgcmlihbfpmnjknhmkljfdjdgmam, with the zip, the listing, one 1280 × 800 screenshot of the real meeting page with an invented Teams call, the privacy answers and the reviewer's notes. The maintainer chose to submit it unlisted, added the account's contact email, and it was submitted the same night: Pending review, which Google says can take up to several weeks. It publishes itself, unlisted, once approved
- The helper's manifest now allows the store's id beside the id of a copy loaded by hand

---

## 2026-12-16 — 0.4.16: the rest of the meetings build, Teams on the web first

- Branch `claude/project-thread-yhrzcw`, from `main` at 2eca882 (0.4.15)
- At the maintainer's request to build everything left, built what PLAN.md and the spec still had open: renaming a speaker; the people invited in iCloud, chat and Claude Code; screen pictures that follow the browser extension's share signal, with pictures of the person's own shared window or tab; Teams on the web in the extension; dictations in iCloud; screen pictures in Export Data; a microphone in the meeting chat's Ask bar; the iPhone's Meetings tab, writing actions in Shortcuts and a Dictate control; the website's Privacy section. Choices in DECISIONS.md, 2026-12-16
- The maintainer then said their calls will mostly be in Teams on the web, so Teams came first: names from a tile's name tag, one tile per speaking ring, the person's own share, and Teams calls in Edge and in the free Teams noticed
- Written in a cloud container, where OmanCore, ClaudeAPI, OmanStorage and OmanMCP build on Linux and their 113 tests pass. On the maintainer's Mac (macOS 27.3): 1,035 tests pass, the Mac and iPhone apps build, and the live meeting-chat test passes. Three fixes there, all for the iPhone: an invited person's displayName in two places, and the controls extension's package type. See KNOWN_ISSUES.md
- Not done, as they need the maintainer's accounts or a second person: the Chrome Web Store upload, Mozilla's signing for Firefox, names in Teams' desktop app, and iCloud in release builds

## 2026-12-16 — 0.4.15: screen pictures deleted with their turns on another Mac

- Branch `claude/project-thread-shbuje` again, from `main` at 70bf14c (0.4.14)
- At the maintainer's request, 0.4.14 was reviewed again without them. A re-read found one bug: when turns are deleted on one Mac, iCloud drops their screen pictures from the meeting, and the Mac that took them deleted their rows but kept their files. Those files are now deleted too, with a test
- On the maintainer's Mac (macOS 27.3): 1,013 tests pass, 1 of them new, and the Mac and iPhone apps build. On screen, with an invented meeting: Record and Settings show as two pieces of glass with a gap (sidebar layout, dark). The clicks while selecting couldn't be checked, because the test process ended early each time; see KNOWN_ISSUES.md
- Brought in d2ef2e4, the log line for 0.4.10 that was left on `claude/project-thread-cqv13z`
- `main` fast-forwarded to it, and 0.4.15 tagged from it. Its build got no runner the first time and was run again; 0.4.15 was published at 22:25 UTC

---

## 2026-12-16 — Deleting several turns, and Record apart from Settings

- Branch `claude/project-thread-shbuje` from `main` at 8c017da (0.4.13's notes), moved onto f4b9761 after PR 49
- Select on a meeting's page picks turns, with Shift for a run, and Delete removes them with the screen pictures under them. Record and Settings in the window's toolbar are two pieces of glass on macOS 26 and later. See DECISIONS.md
- On the maintainer's Mac (macOS 27): 1,013 tests pass, 6 of them new, and the Mac and iPhone apps build with no warnings in the files changed. The meeting page was drawn off screen with an invented call, light and dark: its screen pictures, Select with three turns, the question Delete asks, and the page afterwards. Nothing was shown on screen
- At the maintainer's yes, `main` was fast-forwarded to it, and 0.4.14 is tagged from it with the next meeting in the menu bar

---

## 2026-12-16 — The next meeting in the menu bar

- Branch `claude/project-thread-aunwr2` from `main` at 8c017da, after 0.4.13's notes
- A second item beside OmanAI's icon: the next call today with its name and how soon it starts, or only how soon; No meetings when none is left today; a recording's time while one runs. Its menu lists today's calls, which join on a click, with Record or Stop, Open Meetings and Meeting Settings. Settings › Meetings › Menu Bar picks Title and Time, Time Only or Off. See DECISIONS.md, W28
- 1,006 tests pass, 11 of them new, and the Mac and iPhone apps build with no warnings in the files changed. Nothing was shown on screen
- At the maintainer's yes, `main` was fast-forwarded to it, which merged PR 49. 0.4.13's release run was cancelled during the check, as no runner took it, so 0.4.13 never published. Its changes go out in 0.4.14, whose notes cover both; `docs/release-notes/0.4.13.md` stays as written

---

## 2026-12-16 — The Chrome extension for names from Google Meet

- Branch `claude/project-thread-ws7qvc` from `main` after PR 45. No migration, so PR 46's v13 stays as it is; both touch Settings › Meetings, so a small clash is likely there
- The extension in `mac/ChromeExtension`, the helper `omanai-chrome` in OmanAI.app, Settings › Meetings › Names › Chrome extension, names put on Speaker 1, 2, 3 when the transcript is written, and an offer on a Meet call's page. See DECISIONS.md
- 952 Swift tests and 6 for the extension pass, and the app builds
- Then tested at the maintainer's yes in a real Meet call in Ardia with a build signed like a release: the extension loaded by hand reached OmanAI and the transcript named the other person. Ardia, Dia and Chromium added as call browsers after it showed no call was noticed there. Their OmanAI and data were put back. Not merged, not released

---

## 2026-12-16 — Calendar names (step 4 of the meetings build)

- Google Cloud set up with the maintainer, in their browser: the OmanAI project with the Calendar API; Google Auth Platform with the name OmanAI, External, no logo, and the website and the docs' privacy section as links; two read-only permissions; an iOS client for com.romanbitca.oman. Published, not sent for verification. The maintainer ticked the box for Google's API data policy themself
- Branch `claude/project-thread-6ij5u5`, from `main` at 36aefba, with `main` brought in once sync, speakers, pictures, the call line, PR 45 and PR 47 had landed: the Google sign-in and calendar reading (SystemBridge), matching an event to a call and finding call links (OmanCore), the people invited in a new table (migration v13), Settings › Meetings › Names, Coming Up over All Meetings, the people on a meeting's page and in the export file, and the docs, with a Google Calendar entry in Privacy and data
- 970 tests pass, 37 of them new, and the Mac and iPhone apps build. Coming Up, Settings › Names and a meeting's page were drawn off-screen in light and dark and compared with boards 3 and 8
- At the maintainer's yes, a build signed like a release ran on their Mac with their own data, copied first and put back after: the real Google sign-in worked through Safari, and Coming Up showed their next calls. Not merged or released

---

## 2026-12-16 — The writing and dictation settings on the iPhone and in iCloud

- The Donate buttons already lead to the maintainer's PayPal page (`site/index.html`, live on the site); nothing to change
- Branch `claude/project-thread-y2nsoo` from `main` after PR 45
- Six more settings sync through iCloud, and the iPhone's Settings shows Tidy, Automatic listens for and the spellings switch. See DECISIONS.md
- 933 tests pass, and the Mac and iPhone apps build. Nothing was shown on screen
- At the maintainer's yes, `main` was fast-forwarded to it, which merged PR 47. Not released

---

## 2026-12-16 — Screen pictures on the meeting page and in the export

- Branch `claude/project-thread-y2nsoo` from `main` after PR 44, put on top of `main` again after PR 43; only the notes clashed
- The meeting page shows each picture small, with its time, under its turn, and larger when clicked. The Markdown export has each picture's text after its turn
- 932 tests pass, and the Mac and iPhone apps build. Nothing was shown on screen
- At the maintainer's yes, `main` was fast-forwarded to it, which merged PR 45. Not released

---

## 2026-12-16 — The call window as one line

- The corner card is now the one line the maintainer picked on the design canvas (10c): the call's name with Record and ×, the time and Stop, Transcript ready with Copy and ×, at the bottom right or under the menu bar. Today's timings stay; Record now shrinks the line to the time and Stop for 6 seconds instead of closing it, and a click on the words opens the meeting, in place of the Open buttons. See DECISIONS.md
- Built on 0.4.12, for a pull request of its own, then put on top of `main` again once sync, speakers and pictures landed there; only the notes clashed. 930 tests pass and the app builds
- Checked off screen: sizes against the board. KNOWN_ISSUES.md says why pictures drawn off screen get glass colours wrong
- Then seen on the maintainer's screen, at their yes, over a solo Zoom call with a build signed like a release: the line offering to record, the time and Stop after Record, and Transcript ready after the call, whose words opened the meeting. Their OmanAI and its database were put back as they were. What is still untried is in KNOWN_ISSUES.md
- At the maintainer's yes, `main` was fast-forwarded to it, which merged PR 43. Not released

---

## 2026-12-16 — Meetings in iCloud sync, Speaker 1, 2, 3 and screen pictures (W24, W26, W25)

- Branch `claude/project-thread-y2nsoo`, on `main` after PR 42 and its fixes
- Sync: meetings with their transcripts, folders and chats in CloudKit, beside templates and actions. Chats merge by message
- Speakers: FluidAudio's offline speaker split on the call's sound gives Speaker 1, 2, 3; the Diarizer trait is now built
- Screen pictures: the call's window every 2 seconds while recording, kept when it has text that changed; text read by Vision, used by chat, Claude Code and sync. Settings › Meetings › Screen pictures and Keep pictures
- The maintainer chose native messaging for the Chrome extension, loaded by hand first (DECISIONS.md)
- 924 tests pass on the Mac, the meeting chat's live test 6 of 6 on Haiku, and the Mac and iPhone apps build. Nothing was shown on screen, and nothing was tried with a real call or a second device. Not merged, not released

---

## 2026-12-16 — PR 42 tested on the Mac, and what broke fixed

- 0.4.11 is the fix below: `main` fast-forwarded to it and the tag pushed, at the maintainer's word. The Release run's build waited 15 minutes for one of GitHub's Mac runners and was cancelled; started again, it waits for one
- PR 42's five commits (chat per meeting, transcript export, the Claude Code helper, talk time, the backup file) rebased onto `main` on `claude/project-thread-lmnw4j`, with one compile fix: 890 tests passed, and the live chat test on Haiku
- Built signed like a release and tested on the maintainer's Mac with their own data, copied first and put back after, through Accessibility. What was found is in KNOWN_ISSUES.md
- Fixed, each with a test that fails without the fix: Import Data… greyed out the .omanai files Export Data… writes; the chat model chosen in Settings didn't reach the open chat, and Settings could save the old one back over a choice made in the chat; the helper read 16-12-2026 as the year 16; the setup line added the helper to one folder only. Also the chat scrolls to the end when an answer is written, and Copy beside the setup line says Copied for two seconds
- 895 tests pass and the app builds. At the maintainer's yes, `main` was fast-forwarded to it with the release notes, and v0.4.12 tagged. GitHub's PR 42 is closed with a note, as its commits went onto `main` rebased. The compile error another thread found at PR 42's head on GitHub was fixed in the rebase already

---

## 2026-12-16 — 0.4.10 tested by hand, and its bugs fixed

- The maintainer found 0.4.10 buggy: a recorded meeting couldn't be opened and the sidebar took no click. Tested the installed app on their screen with real clicks, a recording and a solo Zoom call; what was found is in KNOWN_ISSUES.md
- Branch `claude/project-thread-lmnw4j`, from `main` at ab77915: the sidebar chooses its rows again, with a test that fails on 0.4.10; Stop in the toolbar is red and readable; "…" is as tall as Copy Transcript; a meeting's row opens from VoiceOver; Settings lists System Audio Recording
- 850 tests pass and the app builds. Merged into `main` as a fast-forward at the maintainer's word, and tagged v0.4.11

---

## 2026-12-15 — Backup file (W24, second part), step 6 of the meetings build

- Same branch. Settings › General › Data has Export Data… and Import Data…, with the checkboxes of board 11. One .omanai file, JSON; the API key never goes in. Import adds what isn't here and deletes nothing
- 4 new tests pass on Linux, 92 in all there; the sheets wait for the Mac. Still open in step 6: iCloud sync of meetings and chats

## 2026-12-15 — Talk time (W26), first part of step 5 of the meetings build

- Same branch. A ready meeting shows each side's talk time and share, and a bar, as board 4 draws it; the export file has the same line. 2 new tests pass on Linux; the page waits for the Mac
- Not in this part: Speaker 1, 2, 3 and the Chrome extension for names

## 2026-12-15 — Chat per meeting (W23), step 3 of the meetings build

- Branch `claude/project-thread-27528z`, from `main` at ab77915. The choices are in DECISIONS.md and what hasn't been tried in KNOWN_ISSUES.md
- A meeting with a transcript has an Ask bar under it. Claude answers from that meeting only, and the times it cites link to their turns. Chats are kept with the meeting, several per meeting, with New Chat and a history menu. Haiku 5.5 by default; the model is in the Ask bar and Settings › Meetings
- Written in a cloud container while the maintainer's Mac was offline. The storage and prompt tests pass there with Swift 6.2 on Linux; the app, the panel and the rest of the tests wait for the Mac. Not merged, not released
- Also on this branch, the first part of step 6 (W24): transcripts exported as Markdown files into a folder chosen in Settings › Meetings, such as Google Drive's. Its 8 tests pass on Linux
- And the first part of step 7 (W25): `omanai-mcp`, a read-only MCP helper inside OmanAI.app for Claude Code, behind Settings › Meetings › Claude Code access. Its 4 tests pass on Linux

---

## 2026-12-15 — 0.4.9 stopped at its tests, so the release is 0.4.10

- The maintainer wanted to try meeting recording and chose a release. Wrote its notes and brought `main` to them; the tag was pushed from the maintainer's Mac, because only their account may create tags
- The Release run for v0.4.9 failed in its tests on macOS 26, before anything was built: the window test that keeps the page's width read the sidebar's own view as 192 points, not 200. It passed on the maintainer's Mac (macOS 27). The test now checks the window's and the page's widths instead. See KNOWN_ISSUES.md
- 0.4.9 is never published. Its notes are now 0.4.10's, for a tag on `main` from the maintainer's Mac
- 0.4.10 was tagged on `main` at ab77915 from the maintainer's Mac. Its first two Release runs got no GitHub macOS runner and were dropped after 15 minutes without starting; the third published it at 23:44 UTC. Checked from outside: the feed offers 0.4.10 (build 4010), and the zip's size and signature match the feed and the update key that 0.4.8 carries. Not yet installed or tried with a real call

---

## 2026-12-15 — Meeting recording, folders and copy (W22), step 2 of the meetings build

- Branch `claude/project-thread-cqv13z`, from `main` at 01ed162. The choices are in DECISIONS.md and what hasn't been tried in KNOWN_ISSUES.md. The parked `archive/meeting-recorder` branch is the Electron app, so nothing in it could be reused
- OmanAI notices calls in Meet and Teams in a browser and in the Zoom, Teams, Slack, FaceTime and Webex apps, and offers to record from a window at the bottom right or under the menu bar, as Settings › Meetings says
- A recording keeps the microphone and the call's sound in two files until Parakeet TDT v2 has written the transcript, as You and Others, then deletes them. Live text is a setting, off by default
- OmanAI's window has a Meetings page: meetings by day with search, folders in the sidebar or as chips, a meeting's page with Copy Transcript, Copy Without Times and Copy Text Only, and a recording page with both sides' levels. Record is in the toolbar, the panel and the menu bar icon's menu, and the icon is a red clock while recording. README and the documentation page describe it
- Written in a cloud container that can't build Swift, then compiled and tested on the maintainer's Mac in a separate worktree, off screen: two fixes, both in tests (a closure the type checker gave up on, and the 0.4.5 upgrade test now also drops the meetings tables). 849 tests pass; the Mac and iPhone apps build
- Not tried with a real call. Merged into `main` as a fast-forward at the maintainer's word (PR #41). Not released

---

## 2026-12-15 — OmanAI's window redesign (W21), step 1 of the meetings build

- Branch `claude/project-thread-qs93r0`, from `main` at cefa025. The choices are in DECISIONS.md and what hasn't been tried in KNOWN_ISSUES.md
- Home takes the quiet tiles look (direction A): white cards, one blue accent, a line that stops at today. Its list is Recent Dictations, keeping the last-5 limit; a Dictations page lists every transcript
- The pages sit in a sidebar (default) or as tabs in the toolbar, chosen in Settings, General, Layout, with a drawing of each; an open window switches at once
- Tests: 2 new, 813 in all, every one passing after the toolbar test was updated for the sidebar layout; the Mac and iPhone apps build
- The real window was drawn in a window off every display, in light and dark. It showed the sidebar opening at its 170-point minimum, so the page changed width on each switch; it now opens at 200 points, with a test. Not yet seen on screen: the sidebar's highlight on the current page and the selected toolbar segment's title
- Merged into `main` as a fast-forward at the maintainer's word (PR #40). Not released

---

## 2026-12-15 — `iphone` (PR #29) rebased onto `main`

- Rebased the nine commits of `iphone` onto `main` at 829af47. Conflicts: `DictationSettingsView.swift` kept main's Paste a List sheet inside the iPhone's `#if os(macOS)`; General Settings kept main's "OmanAI's window" section and the iPhone's iCloud section after it; KNOWN_ISSUES.md and SESSION_LOG.md kept both sides, newest first. DECISIONS.md and PLAN.md merged by themselves
- The iPhone app didn't build against main's new code: words that learn imported AppKit for the spelling check, which now uses `UITextChecker` on the iPhone, and the iPhone's system bridge gained main's take back and field watching, which do nothing there
- The iPhone's footer under How long Claude thinks still says what the Mac's says
- Every test passes (810) and the Mac and iPhone apps build. Not merged or released

---

## 2026-12-15 — PRs #32 and #34 to #38 merged, 0.4.8 released

- The maintainer asked for everything to be merged and released at once. #32 (the decisions) and the stack #34 to #38 (W16 to W19 and the Mac half of W20) were merged into `main`; the notes files kept both sides where they met. #29 (`iphone`) is still a draft and was left out
- 0.4.7 was tagged but its release run was cancelled during the check, so it never published. Its changes go out in 0.4.8, whose notes cover both; `docs/release-notes/0.4.7.md` stays as written
- PLAN.md marks W16 to W19 done and W20 in progress, for the iPhone half
- On the merged `main`: 781 tests passed and the app built

---

## 2026-12-15 — The window shows the last 5 transcripts, with Show More

- The maintainer reported the window's list of 229 transcripts lagged, and asked for the last 5, a way to show more, and a setting for how many. Branch `claude/project-thread-fh4fan`, from `main` at 003382c. The choices are in DECISIONS.md
- The window lays out only the transcripts on show: 5 at first, and "Show 5 More" adds as many again. Search still covers all of them. Settings, General, has "Transcripts shown": 5, 10, 20 or 50
- Two tests: the paging with search, reopening and a count changed in Settings, and the setting saved and read back. The docs describe both
- Not yet seen on screen (see KNOWN_ISSUES.md)

---

## 2026-12-15 — Open choices decided, PLAN.md brought up to date

- The maintainer asked for the open items to be finished and the open choices decided. Tidy what I say is on by default, the last take is kept in memory for one minute, and "Write it in" is allowed only as a choice on a dictation key. See DECISIONS.md
- PLAN.md marks W1 to W15 done with the date their work reached a release, and adds W16 to W20 for the next five features, W16 (Say a change) in progress
- `.github/dependabot.yml` asks Dependabot for a monthly pull request when nginx publishes a newer image than `site/Dockerfile` pins
- The Donate buttons on the website now lead to the maintainer's PayPal page (`data-donate-url` in `site/index.html`); this goes live when the branch reaches `main`

---

## 2026-12-15 — OmanAI in the Shortcuts app (W20)

- Built W20's Mac half on branch `shortcuts-actions`, from `words-that-learn`. The choices are in DECISIONS.md, including why the iPhone half waits for PR #29, and what hasn't been tried in KNOWN_ISSUES.md
- Six actions in Apple's Shortcuts app: Proofread Text, Rewrite Text, Run Action, Explain Text, Dictate and Get Last Transcript. Text in, text out, no panel; the menu bar icon shows the work, and Spending lists them under Shortcuts
- Tests: 7 new, 779 in all, every one passing; the Mac app builds and lists the six actions. Nothing was run from Shortcuts. Not merged or released

---

## 2026-12-15 — Words that learn (W19)

- Built W19 on branch `words-that-learn`, from `language-in-pill`. The choices are in DECISIONS.md and what hasn't been tried in KNOWN_ISSUES.md
- For a minute after a dictation goes in, OmanAI reads that field to see whether a word was fixed to a close spelling, and the pill offers to learn it; learned words keep what was heard, so the same hearing is written the person's way. Settings gains Learn from my fixes, Paste a List… and a switch for the writing tools to keep the person's spellings, which they now do
- Also corrected on `language-in-pill`: the website's privacy lines now say the last take's sound stays in memory for a minute
- Tests: 18 new, 772 in all, every one passing; the Mac app builds. Live: 18 answers keeping spellings on Haiku, none failed. Not merged or released

---

## 2026-12-15 — The language beside the model (W18)

- Built W18 on branch `language-in-pill`, from `tidy-what-i-say`. The choices are in DECISIONS.md and what hasn't been tried in KNOWN_ISSUES.md
- The pill's chip names the model and the language and switches either mid-take; Automatic can be limited to the person's languages for Whisper; up to four more dictation keys each with a language, a model and Write it in; the last take is kept in memory for a minute so another model can hear it again, from the pill or the menu bar icon
- Tests: 23 new, 752 in all, every one passing; the Mac app builds. Live: three Write it in cases, 18 answers on Haiku, none failed. Real models heard a kept take again: Apple, Parakeet Unified, Nemotron Unified, Parakeet Ultra. Not merged or released

---

## 2026-12-15 — Tidy what I say (W17)

- Built W17 on branch `tidy-what-i-say`, from `say-a-change`. The choices are in DECISIONS.md and what hasn't been tried in KNOWN_ISSUES.md
- Dictated words are tidied before they go into another app, on Apple's model or Claude Haiku, in the style the panel uses there; on by default. A tag over the words chooses As said, As written or a style per app; As said takes the tidy back for four seconds; guards put the words in as said; the tidy can wait in the pill for Put in
- The transcripts table keeps the words as heard in a new column. The docs and the website's privacy lines say what leaves the Mac when Claude tidies
- Tests: 27 new, 729 in all, every one passing; the Mac app builds. Live: 18 tidy answers on Haiku, none failed. Not merged or released

---

## 2026-12-15 — Say a change (W16)

- Built W16 on branch `say-a-change`, from `main` at ba6566a. The choices are in DECISIONS.md and what hasn't been seen on screen is in KNOWN_ISSUES.md
- Select text, hold a shortcut and say what to change; the change waits in the pill, marked, for Replace, a further change, or Keep mine. With nothing selected it writes at the cursor. Naming Proofread, Rewrite, Explain or an action runs it
- A Say a change section in Settings, Shortcuts, Show Last Change in the menu, and an option for Hold to dictate to say a change when text is selected
- Tests: 33 new, 702 in all, every one passing; the Mac app builds. Four live cases on Haiku, 8 answers, none failed. Not merged or released

---

## 2026-12-15 — The iPhone's quality footer matches the Mac's

- Pushed 786e6f0, the note on installing the iPhone app on a real iPhone, to `iphone` as a fast-forward
- The footer under "How long Claude thinks" in the iPhone's Settings now says what the Mac's says since #30: "Proofread, Describe your change and your own actions always take the time to think, whatever is chosen here." `iphone` wasn't rebased onto `main`, since that doesn't merge cleanly (KNOWN_ISSUES.md conflicts), so the thinking it describes arrives with #30 when the two branches meet
- Every test passes (689) and the Mac and iPhone apps build. Not merged or released

---

## 2026-11-30 — PRs #30 and #31 merged into `main`

- The maintainer said yes to merging PR #30 (`pill-model-switch`, the instruction fix and the pill's model switch) and PR #31 (`panel-copied-at-top`, Copied at the top of a result). Both went in by fast-forward, #30 first; no release
- #31 was rebased onto #30. Both touched DECISIONS.md and SESSION_LOG.md, and both entries were kept, in date order. Before each push every test passed (669 after both) and the Mac app built
- Still to do on PR #29 (`iphone`): the quality footer in `MobileSettingsScreen` says "Proofread always takes the time to check, whatever is chosen here." Since #30 the Mac says "Proofread, Describe your change and your own actions always take the time to think, whatever is chosen here.", and the phone should match

---

## 2026-11-17 — OmanAI installed on the maintainer's iPhone

- The maintainer asked for the iPhone app on their iPhone. Built from branch `iphone` at b3af841, the branch of PR #29, in Debug, signed with their team through a `mac/Signing.xcconfig` that git ignores, without iCloud, since the Mac release doesn't sync yet
- Installed on their iPhone 14 Pro with iOS 27.2.1 over Wi-Fi, and opened from the Mac; it was running four seconds later. A locked phone stopped the first two tries (see KNOWN_ISSUES.md)
- Not tried on the phone: any tab, Claude, which needs the API key typed into Settings, and dictation. Apple's on-device model can't run on that phone
- The iPhone build was never registered with LaunchServices. Another session's unzipped copy of OmanAI, in a scratch folder of `peaceful-lehmann-b1f5d9`, still is, and was left alone

---

## 2026-11-17 — "Copied" moves to the top of a result

- The maintainer sent a screenshot of a result with an arrow from the "Copied" line under the text to the top bar, and asked for it to show there for a few seconds. Branch `panel-copied-at-top`, from `main` at 64ec520
- Copy now shows "Copied" with a checkmark in the top bar, beside the pin, for two seconds, and adds nothing under the text, so the buttons don't move. A line already under the text stays, and a new result, Back or the panel opening again clears the mark. See DECISIONS.md
- Three tests: Copied shows at the top and goes after a moment with nothing added under the text, a line under the text is kept, and Try again clears it. All 656 tests in the repository pass and the Mac app builds
- Earlier the same day: the instruction fix and the pill's model switch are in PR #30 (`pill-model-switch`), and showing the pill's chip on screen moved to a session of its own

---

## 2026-11-16 — Instructions come first, and the pill switches models

- The maintainer's action asking for five words, run on dictated words from the pill's ✨, came back about as long as the text, and they asked for a quick switch between downloaded models in the pill. Branch `pill-model-switch`, from `main` after 0.4.6. The choices are in DECISIONS.md
- Found the cause in the rewrite task, which kept "roughly its length" whatever the instruction said, and showed it with new live cases, the maintainer's own action among them. The task now puts an instruction first, and instructions are thought through first as a proofread is
- Added a chip with the model's name after the seconds in the pill, a list of the ready models in its place when clicked, switching that keeps the words heard so far, and a switch for it in Settings, under Dictation, Model
- Rereading the switch found that one chosen while the dictation was still starting could leave two sessions on the microphone, so the chip now shows only once the pill listens
- Tests: the wording, the effort, ✨ to an action with the maintainer's own instruction, and ten for the model switch. Every test passes and the Mac app builds. The look on screen waits for the maintainer's yes (see KNOWN_ISSUES.md)
- Meanwhile, research into dictation and writing apps for five new features, building on the report of 12 November

---

## 2026-11-16 — 0.4.6 released, with the disk image

- The maintainer said yes to releasing 0.4.6, and asked for its version to show on GitHub and for the installer to look good, with a small instruction to drag OmanAI to Applications
- `main` was fast-forwarded to `release-0.4.6`: the transcript times, the disk image, Quick fix, your own actions and the new icon. Two commits went on top first: release notes for 0.4.6, which the publish job now uses when a version has them (see DECISIONS.md), and the installer's arrow in the icon's blue
- The installer was checked without Finder: a disk image built from the release branch, its layout read back from its `.DS_Store`, and its window drawn from the real picture and icons. The arrow first ran from teal to violet; it now runs from the icon's slate blue into the folder's blue
- Tag `v0.4.6` was pushed and the Release workflow published OmanAI 0.4.6 nineteen minutes later, seven of them waiting for a machine: `OmanAI.dmg` and `OmanAI-0.4.6.dmg`, signed, notarized and stapled, the zip, and the signed feed, with the written notes. GitHub lists it as the latest release, the feed offers 0.4.6 to the app, and the website's address for the disk image leads to it. The repository's About box now links to the website
- The website went live in two steps: the new icon with the push to `main`, then the download buttons on `OmanAI.dmg`, the disk image in Getting started, and your own actions in the docs and the README, which had not described them
- PRs #23, #24, #26 and #27 were closed, since their commits reached `main` by cherry-pick; #28 went in as part of the website's step, and #29, the iPhone app, now targets `main`

---

## 2026-11-14 — OmanAI on the iPhone, and syncing through iCloud

- The maintainer asked, for overnight, for an iPhone version with everything OmanAI does, as easy to use and like the Mac's in look, for optional syncing through iCloud, and for the new icon everywhere. Branch `iphone`, on top of `release-0.4.6`, which has the new icon. The choices are in DECISIONS.md
- The package builds for iOS 26 as well as macOS 14. What only a Mac has is behind `#if os(macOS)`, and `Platform.swift` covers images, fonts, app icons and questions on both. The iPhone app, target `OmanMobile`, has four tabs: Write, Dictate, Home and Settings. It reuses the panel's, dictation's, the window's and Settings' view models
- Added `OmanSync`: CloudKit's sync engine in a zone of its own, records for styles, actions and the shared settings in encrypted fields, newest change wins, settings field by field, and a ledger of changes in `sync.json`. A switch in Settings on both devices, off by default, shown only in builds signed for the container. 27 tests
- The iPhone app gets a team and iCloud from `mac/Signing.xcconfig`, which git ignores; `Signing.example.xcconfig` shows how. docs/IPHONE.md says how to run it, and docs/ICLOUD.md how syncing works and what the maintainer has to set up for a Mac release to sync
- In the simulator, headless: each tab drawn, and Home with made-up numbers in the simulator's own database. Fixed what that showed: Home ran wider than the phone once transcripts were kept, two half-width tiles cut their words, tiles ran under the clock, the lone English tile was cut off, nothing closed the keyboard in Write, Apple's model showed the framework's raw error, and messages said Mac or System Settings on the phone
- The iPhone's Settings gained what the Mac's had and it lacked: how long Claude thinks, the language to write in, the rules, the default style, Try it in a style, and Spending. Write, Dictate and Home were also drawn in dark
- Apple's model fails in the iOS 26.3 simulator on macOS 27 (see KNOWN_ISSUES.md). Dictation and Claude weren't tried there: one would record the Mac's microphone, the other needs a key typed into the phone
- Every test passes, and the Mac and iPhone apps build. Not merged, released or pushed to `main`

---

## 2026-11-14 — A new app icon: the menu bar's wave on blue

- The maintainer asked for the app icon to match the menu bar icon, a white wave on slate blue, everywhere it shows. Branch `new-icon`, from `main` at f3badb6. The choices are in DECISIONS.md
- `AppIcon.icon` has a blue gradient and one glass layer, `wave.svg`: the menu bar's own path, 41 times larger, with a line of 2.4 instead of 2. The old line and lens layers are deleted, and the file now names macOS and iOS
- Tried the wave at 56% to 64% of the icon's width with lines from 2 to 2.5, and five blues, each drawn by macOS at 1024, 256, 64, 32 and 16 pixels and set beside Apple's own icons. Icon Composer's `ictool` drew the Dark, Clear and Tinted looks on macOS and iOS, and `actool` compiled the file for iPhone and iPad without a warning
- Found that macOS draws an icon's background gradient from top to bottom whatever direction the file gives, and that `NSWorkspace` can't draw the icon of an app under `/private/tmp`, so the builds for looking at the icon went into the repository's ignored `build/` folder (see KNOWN_ISSUES.md)
- The website's favicon, which is also the README's picture, and the logo at the top of both pages show the new icon. `og-2.png`, the picture shown when the site is shared, replaces `og.png` with the new icon on blue. Both pages were checked in headless Chromium at 1440 and 390 points wide, with requests to other sites blocked: the logo draws, and the favicon and the picture load
- 575 tests pass and the app builds. Its icon was drawn from the built app with `NSWorkspace` at 1024, 256 and 32 pixels and looked at, and the build was unregistered from LaunchServices and deleted. Not merged or released

## 2026-11-14 — An installer: the disk image

- The maintainer sent a screenshot of another app's disk image and asked for one for OmanAI, a direct download link on the website, and both kept up to date
- Added `scripts/make-dmg.sh`, which lays out OmanAI beside Applications over a picture of OmanAI's own, and made every release sign, notarize and staple the image and publish it with its version and as `OmanAI.dmg` (see DECISIONS.md)
- With the maintainer's yes, dmgbuild 1.6.7 and its two helpers were downloaded from PyPI into a throwaway folder; the release installs the same versions, checked by hash
- With their yes, the image was opened once in Finder on their screen to check the window (see KNOWN_ISSUES.md)
- The website's buttons move to the image once a release has one

## 2026-11-13 — Transcript times fit a 12-hour clock

- The maintainer said yes to publishing the website and to fixing the times that wrapped in OmanAI's window. The website went live by fast-forward, as commit f3badb6; Coolify deployed it in 28 seconds, and from outside each page names the new media, every picture loads and every clip answers a request for part of it
- The time column in OmanAI's window now fits the longest time the clock writes, measured in the label's font, and stays at 44 points for a 24-hour clock. Two tests cover US and UK English, and the window drawn in US English shows every time on one line

## 2026-11-13 — The website shows 0.4.5: dictation, OmanAI's window and new recordings

- The maintainer asked for the website to be updated and its recordings filmed. The drafts for dictation from 0.4.0, which waited for films, were taken up from the `dictation` branch onto `main`
- The film scripts were checked off every display first, then the maintainer said yes to one run on their screen while they kept off the keyboard. It took 167 seconds and filmed all seven recordings and two Settings pages (see KNOWN_ISSUES.md)
- The header has a dictation clip, Use cases a fifth case, and the home page a section for OmanAI's window. The docs gained the window, keys held together and words that wait, and lost the panel's gear
- Found that transcript times in OmanAI's window wrap with a 12-hour clock (see KNOWN_ISSUES.md)
- Checked in headless Chromium at two widths: each clip plays, the chat under the header changes at its paste, and every picture the pages name is there

## 2026-11-13 — Quick fix: Proofread puts its corrections straight back

- Built the second item of the research report on competitors, for the next version: an option that lets Proofread's global shortcut correct the selection and paste it back without opening the panel. The choices are in DECISIONS.md, and the phase is W14 in PLAN.md
- The Shortcuts tab has a Quick fix switch under "Proofread selection", off at first. With it on, the shortcut reads the selection, proofreads it as the panel would with the app's template, and pastes it back the way Replace does, so ⌘Z in the app brings back the original
- Nothing is pasted when nothing is selected, there was nothing to correct, the selection changed or another app is in front, most of the words changed, the app is a terminal, or the request failed
- The menu bar icon's wave rocks while it works. A check mark shows for 3 seconds when it is done, and an exclamation mark stays until clicked when nothing was pasted. VoiceOver says how each one ended. A click on the mark, or Show Last Quick Fix in the icon's right-click menu, shows the last quick fix on the panel's Proofread result screen
- `QuickFixController` in OmanUI holds the logic. The panel and the quick fix now share `TemplateMemory` for the template an app opens on
- 34 new tests, and all 609 of the package pass. The app builds, and its build copy was unregistered and deleted. The icon's states were drawn off the screen and looked at, light and dark
- The documentation's Shortcuts section and the README describe Quick fix
- Not verified: anything on the screen, above all the shortcut in real apps and ⌘Z afterwards (see KNOWN_ISSUES.md). Not merged or released

## 2026-11-13 — The person's own actions, saved in Settings and run from the panel or a shortcut

- Built item 3 of the research report on competitors for the next version: instructions such as "Make it shorter", written once in Settings and run on the selection. The choices are in DECISIONS.md and the phase is W15 in PLAN.md, after Quick fix's W14 in its own pull request
- New: an action with a name, an instruction and a result that is pasted or only read; a `custom_actions` table (migration v8); a shortcut for each action, `ShortcutAction.custom`; an Actions tab in Settings with a sheet for each action, and the actions' rows in the Shortcuts tab; one line of chips under Proofread, Rewrite and Explain in the panel; rules of their own for an answer that is only read, for Claude and for Apple's model
- An action whose result is pasted sends exactly what typing its instruction into Describe your change sends: one test compares the two requests the panel makes, and another the prompts, byte for byte
- 43 new tests; all 618 pass. The app builds, and its build copy and its Sparkle `Updater.app` were unregistered and deleted
- Drawn off the screen, light and dark: the Actions tab, its sheet and the Shortcuts tab, with all eight tabs fitting the toolbar; and the panel's home screen, for its layout only, since glass isn't drawn there
- Not verified: the panel's new tile on the screen; the real models' answers to an action whose answer is only read, since `LiveWritingTests` and its four new cases need a key; the sheet's shortcut recorder and the delete alert by hand
- Merged, as a trial in a copy that was thrown away, with Quick fix's pull request #23: the four record files and six lines of the panel's code conflict, because #23 adds its own condition where this branch renamed `isExplanation`. With both kept, all 652 tests of the two together pass. The phase is W15 so that the two plans' entries both fit
- Not merged or released

## 2026-11-13 — 0.4.5: a lighter background behind the Floating look's words

- The maintainer had asked for less of a shadow behind the Floating look's words, with variants. Away from home, they said the variants could be tried on their screen if it wasn't locked, that the assistant should choose the best, and that a release should follow
- The Mac was unlocked and they had been away for over half an hour. Five short runs of a test window, 84 seconds in all, showed the words over a white sheet, a dark sheet and the desktop picture, or grey bars, and measured them. Nothing was clicked or typed, and nothing was left on the screen. The first run's pictures of the bare desktop held the windows open on it and were deleted
- Measured on grey bars how Core Animation's curve filters bend brightness: a cubic through the four values given. The values first guessed darkened mid-greys about as much as white, and the brightness-only filter turned the desktop picture's colours grey
- Chose a curve that brings white down to 0.55 and leaves dark alone, applied to each colour in a layer under the blur. Behind the words, white text went from 2.3:1 to 3.4:1 over a white window, and the background is lighter than 0.4.4's over the desktop picture and over a dark window (see DECISIONS.md, with every variant's numbers in KNOWN_ISSUES.md). The even darkening of 0.4.4 stays only where the filter is missing
- Every test passes and the app builds. Merged pull request #22 into `main` by fast-forward and tagged it v0.4.5

## 2026-11-13 — 0.4.4: OmanAI's own window, the chip that stays chosen, keys held together

- The maintainer ran the window for five minutes in a test build with their own dictations, liked it, and sent screenshots with what to change. They said to release once it was done
- Rows of transcripts no longer jump under the pointer: Copy and the app's icon lie over the row's corner. Drawn with and without the pointer on a row, only that row's pixels differ
- The first tile's line follows the pointer and says what each day, week or month held. Search moved from the toolbar into the heading of the transcripts, and no longer takes the keyboard when the window opens. A stroked capsule drew a stray line at each end of the search field; plain round ends don't (see KNOWN_ISSUES.md)
- The Settings button did nothing in the test window because nothing stood behind it there. In the app it opens Settings, and a test now presses it
- The panel went back to the maintainer's Slack template instead of the chip chosen last. A chip was only remembered once something was written with it, As written was stored as nothing, and a template's shortcut left its template chosen. A click on a chip is now remembered for the app at once, As written included, and a shortcut leaves the chip alone (see DECISIONS.md). Which of the three it was on their Mac couldn't be told from what is stored
- The panel's microphone is a round button now: glass with a ring beside Write, a flat patch at the end of a field
- The panel's Settings button, which they asked to have removed, was already gone on this branch; their screenshot was of 0.4.3
- Opened a copy of the maintainer's database with this version before releasing: 32 transcripts, all counted once, and both apps still on the template they were left on. The copy is deleted and their own file was only read
- They also asked for less of a shadow behind the Floating look's words, with variants to choose from. 0.4.4 has the lighter one this branch already had. The variants wait for a look on their screen
- Every test passes and the app builds. Merged pull request #21 into `main` by fast-forward and tagged it v0.4.4

## 2026-11-12 — OmanAI's own window, keys held together, and a cleaner pill

- The maintainer tried 0.4.2 at home and sent screenshots. They asked for round buttons in the pill, the Settings button gone from the panel, Right ⌘ with Right ⌥ as a dictation shortcut, a cleaner Floating background, and a Lab in place of Settings when OmanAI is opened. They also reported that waiting words didn't go into a field they clicked; the session that built waiting words answered that with Paste, released in 0.4.3. The choices are in DECISIONS.md
- Measured the pill's cancel button in their screenshot at 70 by 68 pixels: the glass's darker sides make it read wide. The round controls now have an even ring
- Found why Settings appeared when OmanAI was opened: macOS brings back the app's kept Settings window. Opening OmanAI now shows the Lab, and the menu bar icon's right-click menu has Open Lab, OmanAI Settings and Quit
- Keys on their own became chords of one or more Control, Option or Command keys, recorded by holding them and letting go. The rules are a small type that tests drive; the event monitor feeds it
- The Lab shows dictations, fixes put back, changes per proofread week by week, money spent, the last two weeks, and the transcripts, which moved there from Settings. Proofreads now note how many places they changed, never the words
- On this branch every test passes and the app builds. The Lab was drawn off the screen and looked at; the pill's new look hasn't been seen on the screen yet
- Merged `main`, with 0.4.3's Paste and its Electron change, into this branch, keeping both sets of entries here and in DECISIONS.md. Paste got the ring like the other round buttons. Every test passes with both
- With the maintainer's yes, a test window built from the same code ran once on their screen, for 24 seconds. It showed the pill in both looks, listening and then holding words with Paste, then the Lab drawn from a copy of their database. Nothing was clicked or typed, nothing took the keyboard, and the copy was deleted afterwards. Their own database was only read, so it stays on the old tables until the release opens it
- Measured in the pictures: every round button's ring is 68 by 68 pixels in both looks, with the glass's own one-pixel dark line just outside it on each side. The Floating background darkens by up to about 9% beside the words and is gone before the window's edges: at its top, left and bottom edges the pixels match the Card look's picture
- The Lab showed the maintainer's 23 transcripts and figures correctly, with two faults, now fixed. The tile whose note wrapped onto a second line stood about 13 points taller than the other three, and a note read "of 1 texts written", as the Spending page's did too. Every note now has room for two lines, and drawn off the screen the four tiles measure the same height
- The maintainer then turned the Lab down as a whole: its name, what it said and how it looked. Two restylings of the same layout, one in Settings' grouped form and one in dark glass, were turned down too, and they asked for research. Looked at Apple's Journal on the Mac, Wispr Flow, Typeless, Paste and Flighty's Passport, and drew three directions as pictures. They chose the grid of bold tiles, then sent another app's home screen and asked for its map of the year, without that app's sidebar. The choices are in DECISIONS.md
- Replaced the Lab with OmanAI's own window: a stretch of time at the top, a first tile with the words spoken and the stretch drawn as OmanAI's wave, the streak, the speed against typing, three tiles chosen by what there is to say, a map of the year with a square for each day, and the transcripts day by day with Copy under the pointer. The menu says Open OmanAI
- Every dictation is now counted without its words, in `dictation_counts` (migration v6), so the numbers stay right when transcripts are deleted or not kept. The table is filled once from the transcripts already kept
- Drew the window off the screen with the maintainer's own dictations and with made-up use, light and dark, in each stretch, at its narrowest and with the pointer on a square and on a transcript, and compared it with the chosen picture. It has not been on the screen
- The maintainer asked why holding Right ⌥, Right ⌘ or both does nothing in 0.4.3. A single key is chosen there from a menu on the Shortcuts page, and both of their menus read None; two keys together come with this branch. Found no fault in the code that watches the keys, which has only been run in tests

## 2026-11-12 — 0.4.3: Paste for words that wait, and Electron apps asked where the cursor is

- At the maintainer's word ("merge it and release so I can try"), merged pull request #20 and released it as 0.4.3. It adds Paste to the waiting pill, and while words wait it switches on the accessibility support of an Electron app in front, so that a click into its field takes them. `main` came to it by fast-forward from c2ac9a3, where #19's test fix had landed. #21 is not in it. 535 tests pass and the app builds
- The screen check that 0.4.2 shipped without has run since: no app named itself in front, Mail, Messages, Notes, Telegram, WhatsApp and Safari name their fields, and Electron apps do once switched on (see KNOWN_ISSUES.md). Paste and the switch inside the app itself have not been tried on the screen; the maintainer is trying them in this release

## 2026-11-12 — Paste for words that wait, and Electron apps asked where the cursor is

- The maintainer tried 0.4.2: words dictated with the Finder in front waited in the pill, and a click into an Electron app's message field didn't take them, so they copied and pasted by hand. The kept transcripts' app names, read without their text, show the dictation made in the Finder and the next one in that app. Electron apps answer that nothing has the cursor even in front, as a Chromium browser did with the Mac in use, so waiting words never went into them by themselves
- Added Paste to the waiting pill, beside × and Copy: click in a field, then Paste. The pill now says "Click in a field, then Paste" (see DECISIONS.md)
- 4 new tests, and the whole suite of 531 passed at that point. The waiting row was drawn off the screen in both looks and fits. The app builds, and its build copy was unregistered and deleted
- With the maintainer's yes, a reader that only notes roles ran for three minutes while they clicked into each app's field. Mail's message being written, its To and Subject, and Telegram's and WhatsApp's message fields take text; a mail being read takes none; Slack and other Electron apps can't be told. Neither Telegram nor WhatsApp named the app itself in front, which had been the worry. Messages was not in the run. The first run noted nothing, because the reader kept the app that was in front when it started; it was fixed and run once more
- The maintainer asked for a click alone to work in those apps too. With their yes, a second run switched on the accessibility support of each app in front that said nothing had focus, and back off at the end, which was checked afterwards. Slack and two other Electron apps, and Arc, then named their message field within about three seconds. Chrome and another Chromium browser refused the switch. Safari, Notes and Messages named their fields without it
- So while words wait, OmanAI now switches that support on in an app in front that can't say what has the cursor, where it reads as off, and back off when the wait ends (see DECISIONS.md). 4 more tests; 535 pass
- Not verified: Paste, and the switch inside the app, on the screen. Not merged or released

## 2026-11-12 — 0.4.2: the redrawn model list, and words that wait for a field

- At the maintainer's word, merged pull requests #17 and #18 and released them as 0.4.2. #17 redraws the model list and Your words. #18 makes dictated words wait in the pill when nothing can take them. #18 went on top of #17. Only DECISIONS.md and SESSION_LOG.md overlapped, and both keep every entry. On the combined code 547 tests pass and the app builds
- #18's check on the screen in Slack, Mail, Messages and WhatsApp hasn't run; the maintainer chose to release before it. Until it runs, an app that says nothing takes text may get its words held in the pill instead of pasted, with Copy one click away (see KNOWN_ISSUES.md)

## 2026-11-12 — 0.4.1 released, and the model list and Your words redrawn

- At the maintainer's word, released the Spending change as 0.4.1 after 0.4.0 had published: brought `main` to it by fast-forward and tagged it. All three release jobs passed. Checked from outside:
  - notarized and signed by the same Developer ID team;
  - version 0.4.1, build 4001, with the update key the app carries;
  - a signed feed whose zip length and signature match;
  - the public feed serves 0.4.1.

  Its website changes, the Spending picture and line, went live with `main`
- The 0.4.0 session-log entry missed `main` because 0.4.1 was tagged first. It now rides on the redesign's pull request
- The maintainer found the model list too plain and the row for their own words poor-looking. They asked for every element of Handy's list in a look of its own. Read Handy's source for its elements and redrew both; the decisions are in DECISIONS.md. 520 tests pass and the app builds; the pages were drawn off the screen only. Draft pull request #17
- Holding dictated words when nothing can take them was built in a session of its own, draft pull request #18. Its on-screen check of Slack, Mail, Messages and WhatsApp waits until the maintainer is home, as they asked
- The website films stay held until the maintainer is back at the Mac
- Removed six stale LaunchServices records of this session's build copies, and the downloaded copy of 0.4.1 used for the check

## 2026-11-12 — Dictated words wait when nothing can take them

- The maintainer asked, in another session, whether OmanAI could notice when a dictation has nowhere to go, offer to copy the words or let them click into a field, and then go. Built on a branch from 0.4.0 (58b37ff), then moved onto 0.4.1 (2f59e3c); the choices are in DECISIONS.md
- Read, without changing anything, what the apps open on this Mac answer when asked what has the cursor. Slack and the other Electron apps answered that nothing had focus, the answer the design had taken to mean that nothing takes text, so that answer now counts as can't be told and is pasted into as before. The Finder's desktop answered with a text range, so a text range alone no longer means a field
- Before a dictation is pasted into another app, OmanAI now asks what has the cursor. Where nothing takes text, the words wait in the pill, which says "Click where these words should go", with × and Copy. They go in as soon as a field gets the cursor, with the space after them and Return as Settings says, and after a minute they are copied
- 27 new tests. The whole suite passes, 522 tests on top of 0.4.1, and the dictation tests passed 12 runs in a row. The pill's new row was drawn off the screen in both looks and fits. The app builds, and its build copy was unregistered and deleted
- Not verified: anything on the screen, above all what apps answer while they are in front (see KNOWN_ISSUES.md). Not merged or released: the maintainer decides when it ships
- After it was merged for 0.4.2: its pull request's test job had failed on GitHub. All 522 tests started at once in one process there, even trivial ones took up to 2.7 seconds, and eleven dictation tests, two of them new, ran out of their 2-second wait for a dictation to start. Neither heavy load nor a single thread for Swift's tasks made it happen on this Mac. The tests' wait now has 10 seconds; it ends as soon as its condition holds, so passing tests are no slower

## 2026-11-12 — Spending: fixes beside the money, by action and by app

- The maintainer asked for every bar on the Spending page to be split in two, the fixes applied to text and the money spent, with details on hover, and for the page to be more advanced. The choices are in DECISIONS.md
- Each text OmanAI writes is now noted in a new `writing_actions` table, with its kind, model and app and whether Replace or Insert put it back; never its text. Claude's requests also note their kind, in a new `kind` column of `api_usage`. Both come with migration v4
- The Spending page has two figures at the top, money spent and fixes put back, then a pair of bars for each hour, day or month with a scale for each, a card with the details of the pair under the pointer, and lists by action, by app and by model
- 514 tests pass, 14 of them new. The app builds, and its build copy was unregistered and deleted. The page and the card were drawn off the screen, light and dark, and the site, the documentation and the README have the new pictures; the old ones are gone. Pointing at the chart in the running app is not yet tried
- The dictation release, 0.4.0, and its website films moved to a session of their own, working from branch `dictation`. This work is on branch `spending`, cut from the release commit 58b37ff, for the release after it
- The maintainer asked whether dictation could notice words that weren't pasted, offer to copy them or wait for a click into a text field, then go. Answered that it could, with how, and proposed it as a task of its own
- Not merged or released: that is the maintainer's call

## 2026-11-12 — Dictation, second round: keys on their own, nine models, ✨ and 0.4.0

- Asked for by the maintainer after trying the signed test copy: Copy last transcript in Compose, more of Handy's settings, Transcripts first, a faint red cancel button, Option or Command on their own for holding and for a long dictation, a model list that doesn't copy Handy's, more models, no speed bars, a button that takes dictated words to Proofread and Rewrite, and a release with the website and documentation. They asked the assistant to decide the rest; the choices are in DECISIONS.md
- Left or Right Option or Command, on its own, holds to dictate or starts a long dictation, chosen apart for each in the Shortcuts tab. macOS's event monitors watch the keys, with the Accessibility permission OmanAI already has. A hold starts 0.15 seconds after the key goes down, and a key pressed with another starts nothing
- Nine models in three groups, Live, Accurate and Small, each described in words: how soon its words show, its languages as a phrase that names the person's own, and its size. New: Parakeet TDT v2, Whisper Large v3, Parakeet Redux and Whisper Small. Each was downloaded and given the sentence spoken by `say`, and each wrote it word for word, Whisper Small with "ANA" for Anna. Redux took 26 seconds to be prepared for the Neural Engine the first time. Canary 1B v2 was tried and left out: its first preparation ran past 15 minutes on an M1 Pro without finishing
- The pill has ✨ between Cancel and Done for a long dictation. It opens the words in the panel, as if selected, and the result goes in at the cursor with Insert. Cancel is the faintest red. Compose has Copy last transcript at its bottom left
- Settings' Dictation page is in five parts, Transcripts first, and takes from Handy: how many transcripts to keep, the microphone, sounds, muting the Mac while listening, a space after, and Return or ⌘Return after the words go in
- A review before release changed three things: keeping fewer transcripts deletes the older ones at once, after asking; Return waits 0.15 seconds after the paste; and the keys are watched again once Accessibility is allowed
- Every Settings page was drawn off the screen and looked at. The field for your own words showed its hint beside it, which is fixed
- Published 0.4.0 from a tag on `main` at 58b37ff, after 481 tests passed and the app built. All three release jobs passed, and the release checks out from the outside: notarized, signed by the same Developer ID team with Sparkle's helpers, version 0.4.0 with build 4000, the microphone entitlement and its usage text, and a signed feed whose length and zip signature match the update key that the installed 0.3.6 carries. The public feed names 0.4.0
- The website and documentation for dictation are written on branch `dictation` (pull request 15), with the docs' table of models and pictures of the Dictation and Shortcuts pages, but are not on `main`: the films and the two pictures of the pill are missing. The first filming ran while the Mac was locked and recorded only the lock screen, and the maintainer, away from home, asked to leave the films for later
- Cleaned up: the signed test copy was quit, unregistered and deleted, the installed OmanAI was opened again, and the test downloads of the models, about 2 GB, were deleted

## 2026-11-12 — Dictation

- Asked for by the maintainer, after the dictation app Handy. The maintainer then asked the assistant to make the remaining choices itself; they are in DECISIONS.md, and the phase is W12 in PLAN.md
- Three models, all on the Mac: Apple's (SpeechAnalyzer, 68 languages on macOS 27), Parakeet Ultra through FluidAudio and Whisper large-v3 turbo through WhisperKit, both pinned to their release commits. Each was checked on a sentence spoken by `say`; all three wrote it word for word. Parakeet's download comes to 632 MB and Whisper's to 629 MB
- Global shortcuts can now be held: Carbon also reports when their keys are let go. Hold to dictate and Start or stop a long dictation are new, empty at first; Escape is taken only while a dictation runs
- A glass pill shows the live words while dictating into another app, under the menu bar icon or at the bottom of the screen; the menu bar icon's wave moves with the voice. In the panel, a microphone beside each field puts the words there as they are said
- Settings has a Dictation tab, and kept transcripts go in a new `dictations` table, text only
- The app asks for the microphone, and release builds carry the audio-input entitlement. The Debug build was checked for both, and Parakeet's unused parts, such as its 87 MB prebuilt text normaliser, are not in it
- 458 tests pass, the temporary harness's included. The app builds, and its build copy was unregistered and deleted
- Nine looks for the pill were drawn as moving mockups. The maintainer chose two, Card with the seconds and Done above the words and Floating with the words on a soft blur, and Settings chooses between them; Card is the default. Done now sits outside the words in both
- With the maintainer's yes, both looks were shown once on the screen, under the menu bar and at the bottom, with scripted words. At the bottom the window's edge cut off the glass's bottom rim, so the pill now has room below it inside its window
- The maintainer tried a signed test copy with the microphone, not installed, with the installed OmanAI quit meanwhile. It worked, but Parakeet Ultra showed its first words about 10 seconds late. Two models that stream were added through FluidAudio, Parakeet Unified for English and Nemotron Unified for 25 European languages, and Parakeet Ultra now reads what was said again every second
- Settings' Dictation page is now in four parts, Model, Look, Words and Transcripts, with a list of the models as in Handy and a drawing of each look; its shortcuts moved to the Shortcuts tab and the microphone to Key & Permissions. New: the person's own words, filler words taken out, unloading a model after a while, and a cancel button beside Done
- The maintainer found the first dictation slow to start. Measured: the first load of a model prepares it for the Neural Engine, 23 seconds for Parakeet Unified, and every load after that takes about 0.2 seconds; the test copy met that first load at a dictation because its models were moved in by hand. Now the chosen model loads a few seconds after launch and when it changes, the microphone listens while a model loads, and the pill shows that it is loading. The words grow to ten lines and each fades in from a slight blur as it arrives
- Not yet done: the fixed bottom position on the screen, the documentation page and pictures

## 2026-11-12 — A sitemap for crawlers

- 9h Agent's crawler marked the site unreachable. Cloudflare's log shows it answered all three of the crawler's requests and blocked nothing: robots.txt and the home page with 200, and `/sitemap.xml` with 404 because there was none. Run locally, the crawler's own code allows every page and reads both pages, so its read failed on 9h's server after the download
- At the maintainer's request, added `site/sitemap.xml` with the home page and the docs, so a crawler finds both without following links. From the site's own container it comes as `text/xml`, a type the crawler accepts, and the crawler's sitemap reader takes both addresses from it

## 2026-11-12 — A chat assistant on the website

- At the maintainer's request, added 9h Digital's chat assistant to both pages, and allowed its address for scripts and connections in the site's response headers (see DECISIONS.md). Read the assistant's script first to see what it loads and where it connects, and changed the footers to say where chats go
- Tried it in the site's own container: both of its scripts load and the headers block nothing. Its server refuses the local test address and accepts the site's own, which was checked by asking it directly

## 2026-11-12 — The website shows 0.3.6: new recordings and Settings pictures

- The session that built the change view filmed the four flows again with 0.3.6, on the maintainer's screen and with their yes, and drew three Settings pages again. Nothing was put on the screen for the work below
- Cut the header's recordings and the ones under Use cases from the new footage, under new file names. Proofread is in the header again, second of four. Checked on single frames that the chat drawn under the panel changes when a recording pastes
- The filming of Proofread stopped early, so that recording ends on its result and shows no paste. The cut suggested for it froze the pointer on its way across the panel, so it ends a fifth of a second earlier, where the pointer rests on Replace (see KNOWN_ISSUES.md)
- New pictures of the General, Writing and Spending pages on the site, in the documentation and in the README. The documentation shows the marks after a proofread in two pictures, and the writing state with its text at the top
- On a phone the four names under the recording share its width. On the narrowest phones the pause button gives way to them, and a click or a tap on the recording pauses it, on any screen
- Tried in the real container before it went out: nothing blocked, the recordings can be sought, and the pages were looked at 1512, 390 and 320 pixels wide
- Not verified: Safari, Firefox and a real phone, as before

## 2026-11-12 — Proofread shows what it changed, and a short answer starts at the top

- The maintainer asked for a way to see what Proofread changed, with ways to choose from. Drew four in the conversation; they chose two and asked for both, with a choice in Settings (see DECISIONS.md)
- Added `TextChanges`, which compares the person's text and the result word by word on the Mac, and the two ways the panel shows it: At once, the default, and When I ask. The choice is in Settings, under General. The documentation and the README describe both
- 30 new tests. The whole suite of 399 tests passes and the app builds
- The maintainer said to merge and release. Brought `main` up to the branch by fast-forward, which closed pull request 14, and published 0.3.6 from a tag on `main`. All three release jobs passed, and the release checks out from the outside: notarized, signed by the same Developer ID team, version 0.3.6 with build 3006, the update key the installed copy carries, and a feed and download whose signatures match it
- With the maintainer's yes, filmed the four flows again on their screen, in one run of about a minute, so the website shows 0.3.6. The recordings show the marks after a proofread, and the text at the top of its box while it is written, on the real panel. Its Proofread recording stopped after 8.2 seconds for a reason not found, and it was not filmed again
- The maintainer noticed, in the app and in the site's recordings, that while Claude writes a short answer sits at the bottom of its box and jumps to the top when it is done. The box keeps the newest words in view, and lined a text shorter than itself up with its bottom. The text now fills the box from the top. Measured off the screen in the scroll view itself: one line used to start 37 points down an 84-point box and now starts at the top, and a text longer than the box still opens at its newest words
- Not verified: the real panel with the marks, on screen (see KNOWN_ISSUES.md)

## 2026-11-12 — 0.3.5 released, and the website rebuilt in light and glass

- The maintainer read the night's report and said to merge and release. Brought `main` up to the branch by fast-forward, which closed pull request 13, and published 0.3.5 from a tag on `main`. All three release jobs passed, and the release checks out from the outside: notarized, signed by the same Developer ID team, version 0.3.5 with build 3005, the update key the installed copy carries, and a feed and download whose signatures match that key. The public feed names 0.3.5
- The maintainer turned down the dark website and its header, and asked for a light page with more glass and a video or animations on the right of the header. Both pages have a new look: light, with colour fixed behind sheets of glass (see DECISIONS.md)
- The header now plays three recordings of the real panel, cut close from the raw footage, with the chat they act on drawn under them. Checked on single frames that the drawn text changes when the recording pastes
- Looked at every section at 1512, 1280, 1040, 768 and 390 pixels wide in a headless browser, and fixed what that showed: a hard edge where the gallery cut off its pictures' shadows, sections of the documentation spaced as widely as the home page's, columns of the speed table touching on a phone, and steps showing through the ring around the How it works picture
- Tried both pages in the real container: its headers block nothing, and the recordings can be sought
- With motion turned off, and without scripts, the header shows a still picture and nothing plays
- Checking the live site showed that every recording came gzipped from the server's proxy, the old ones too, so a request for part of one was answered with the whole file. Safari asks for parts before it plays a video. Turned the proxy's compression off for this app and gave the recordings new addresses; a request for part of one is now answered with that part
- Not verified: Safari, Firefox and a real phone, and how the glass performs on an older Mac. Three pictures still show the app before 0.3.5 (see KNOWN_ISSUES.md)

## 2026-11-12 — A night of checks: prompts measured and rewritten, the site's nginx, the chart labels

Asked for by the maintainer before going to sleep: more tests and improvements, a look at speed, security and stability, and research into competitors and features.

- Built a way to measure prompts: each kind of text asked several times of each model at each quality through the app's own client, every answer graded by checks on its text. The first run of 432 answers found far more wrong than the single run before it: 90 failed a check, and Haiku at Fast, the default, failed 32 of 80
- Tried wordings against it, about 3,800 answers over the night. What was learned: Haiku does not think at Fast, with or without the line that asks for an immediate answer; without thinking it proofreads by copying and then corrects itself in the open ("Wait, I need to correct that"), more often the more rules it is given; and no wording fixed that, only thinking did
- Rewrote the prompts and the request (see DECISIONS.md). The same 17 kinds of text now fail in 4 of 459 answers. On ten kinds never used for tuning, 31 of 80 failed before and 1 of 80 after
- Added `WritingHabits`, which counts a template's casing, full stops and apostrophes, and a language check for Explain, both with tests. Added `LiveWritingTests`, the measurement as a test that only runs with a key
- Fixed the dates under the Spending chart: each is centred under its bar, "29 Nov" is no longer cut off, and the newest month of a long All time view has its label again. Checked by drawing the chart for months of 28 to 31 days and for 6 to 48 months, without a window
- Found the website's container was built on nginx 1.29, a line without updates since April 2026. Moved it to 1.30.6 from the stable line, pinned by digest, tried the container locally, pushed it and saw Coolify deploy it: pages, recordings and headers answer as before
- Stability: the whole suite passes under the thread sanitizer and the address sanitizer with no reports, and 15 runs in a row had no failure. The installed 0.3.4, which had updated itself, sat at 0.0% CPU and 15 MB after an hour and a half
- Speed: a connection to Anthropic takes 0.02 to 0.05 s to set up from here, so opening one ahead of time would gain nothing worth a request nobody asked for. Summing up Spending takes 47 ms for 10,000 requests
- Security: the two cases with orders hidden in the text or the context passed in every run. The dependencies and the workflow actions are pinned to commits. The Keychain item for the API key still lists a debug build from a temporary folder among the apps that may read it; nothing was changed there
- The research report on competitors and features was delivered to the maintainer as a file. It is not in the repository
- Updated the site, the documentation and the README for what Proofread now does
- The test runs of the night cost about $2.50 of the maintainer's API credit
- Requests with a picture attached were asked of the real models for the first time: Explain and Compose both read a drawn conversation, 12 answers of 12
- Not verified: the new prompts with a capture of a real window or with pasted context longer than a line; Proofread on texts longer than 290 words; Settings on macOS 14 and 15; the site in Safari and Firefox

## 2026-11-12 — The models tried through the API, a new website with docs, and a fuller README

- The maintainer entered the Keychain password, and the run of Haiku, Sonnet and Opus at each quality went through: 99 requests through the app's own client, none failed, about $0.20 in all. Haiku gave its first word in 0.6 seconds and a whole answer in 1.0, for about $0.0001 a message. Sonnet took 0.7 and 1.4 seconds, Opus 1.1 and 1.8 at Fast
- The answers showed two faults in prompts: at Balanced, Sonnet once wrote its second thoughts into a proofread ("Wait, I need to apply only…"), and at Fast, Haiku opened an explanation with a sentence about which language it would answer in. They also showed Proofread with a style leaving out apostrophes the style's messages use
- Filmed the real panel over a made-up desktop: four clips (rewrite, proofread, explain, compose) and stills of each screen, plus pictures of every Settings page in both themes. A leftover Keychain dialog and the real pointer were kept out of the pictures by moving the scene
- Built the website twice. The maintainer turned the first design down as dated. The second is dark and typographic, with the recordings, tiles of small demos, a copy of the panel that runs in the browser and a documentation page for every screen and button
- Deployed it to the maintainer's Coolify server at oman-ai.romanbitca.com. The container was built and tried locally first. Live: both pages and the recordings load, plain HTTP redirects, the security headers are there
- Rewrote the README with a recording, pictures, the measured model table and links to the site and docs
- Started research into competitors and features worth building
- Not verified: the site in Safari and Firefox; the page's own request to GitHub from the live site, because this address had used up GitHub's hourly allowance and the page showed its fallback text

## 2026-11-11 — Settings rebuilt in macOS's own design, spending by period, the on-device model tried

- The maintainer chose tabs in the toolbar with native controls, the single-wave icon and the name As written. They also asked for a divider and one scrolling line of templates, a Screen chip without a button of its own, a more advanced Spending page, and a test of the models, the on-device one above all
- Panel: As written, a thin divider, then the templates on one line that scrolls under a fade and opens at the chosen one. The picture under the Screen chip lost its remove button. In the preview that button had shown alone, because the preview's made-up picture couldn't be decoded
- Menu bar icon: one wave as a single stroke
- Settings: rebuilt as a toolbar-tab window of grouped forms. Removed the hand-drawn Settings controls, the glass container, the motion switch and the wrapping layout, which nothing uses now
- Spending: one period control for today, this week, this month, last month and all time, with the total, requests, tokens, the average, a chart by hour, day or month, and a list by model
- Apple's model runs on this Mac. Trying it found that this morning's prompt made it proofread in capitals; fixed before any release. Compared it with Haiku on eleven tasks
- Left a sheet opening and closing on the maintainer's screen for about twenty minutes: the preview script closed a SwiftUI sheet from outside in a loop, and SwiftUI kept reopening it. They ended it by pressing Done. One more run then showed on screen although it was placed off it. After that the test window was kept off every display and drew itself to a file
- Verified: 336 tests pass and the app builds. Every Settings page was captured on screen in light and dark before the Spending page changed, and the style sheet in both themes. The new Spending page was drawn off-screen for Today, Last month and All time
- Not verified: the delete alert by hand; Settings on macOS 14 and 15; the Claude models at each quality through the API; the installed app
- A Settings window low on the display now moves up when a taller page would reach below it. 339 tests pass
- The maintainer asked to publish. Published 0.3.4 from a tag on `main`. All three release jobs passed, and the release checks out from the outside: notarized, signed by the same team, version 0.3.4 with build 3004, a signed feed whose signature and length match the download
- The run of Haiku, Sonnet and Opus through the API was started twice and never began: reading the key from the Keychain needs the maintainer's password, and they were away. The command is ready for them to run

## 2026-11-11 — Panel position, templates and context as choices, proposals for Settings and the icon

- The maintainer liked 0.3.3 and asked for four things: the panel a little lower, templates and context chips that only choose, a better Settings screen in macOS's own style, and a better menu bar icon, with ideas shown before the last two are built
- The panel sat 1.5 points under the menu bar: it hung from the icon's own box, which ends 6 points above the bar's edge. Control Center's first module starts 12 points below the bar. The window now hangs from the bar's edge with that gap inside it, and a capture reads the first tile at the same height as Control Center's module
- Template chips choose and start nothing, with the person's own voice first (named As written later the same day). Proofread now follows the chosen template's habits, Rewrite without a template keeps the writer's voice, and the last template is remembered when used. Screen, Messages and Clipboard are switches; the clipboard's text is shown when it is on
- Left Control Center open on the maintainer's screen for a few minutes: two captures of it failed to save, which left its toggle one press out of step. Closed it, and added a check that says whether it is open
- Built two Settings prototypes with macOS's own controls, a sidebar as in System Settings and tabs in the toolbar as in Safari, captured beside the present design, and drew eight menu bar icon ideas. Nothing of these is in the app yet
- Verified: 329 tests pass and the app builds. Captured the new chips on screen with one template chosen, and with Messages and Clipboard on together
- Not verified: how Proofread with a template reads against the live API; the installed app. Not released

## 2026-11-11 — Lag found and fixed, a fading backdrop, faster screen changes

- The maintainer tried the preview: it looked better, but a click made it lag, the blur began at a visible straight line, and the animation after a click should be very fast and smooth
- The lag in the preview was the preview: its process was stuck in AppKit's Password AutoFill check, which the app switches off and the preview did not. That freeze can now be reproduced on demand, and the app's guard was checked against it for the first time. The preview also never let an answer arrive, so it stayed on the writing screen
- Measuring the panel properly then found two real causes of lag, both older than 0.3.0. The writing glow kept the main thread 99% busy, and screen changes ran at 34 frames a second because of Apple's glass container
- Took the tiles out of the container and matched them between screens instead: 111 to 119 frames a second. Made the content swap faster than the tiles move, after slow-motion captures showed two screens readable at once. Rebuilt the glow as a turning Core Animation layer: 1% of a core
- Rebuilt the backdrop as one window with Core Animation's backdrop layer and a blur that varies in strength, so it fades instead of beginning in steps, and fades in when the panel opens. On a finer checkerboard its fade outside the tiles reads 0.6 and 1.0 points where Control Center's reads 0.5 and 1.0, and 3.0 points behind the tiles
- The panel now arrives with a fade and a short drop from the menu bar, at 120 frames a second. Growing into place ran at 60 and was dropped. Closing is unchanged
- Verified: 318 tests pass and the app builds. In an optimised build on a 120 Hz display: still screens use 1% of the main thread, the writing screen 1%, screen changes hold 111 to 117 frames a second, opening holds 120. Tiles read the same against Control Center as before, on seven fields. The pinned panel and the Light theme look as before
- Not verified: the installed app, since only the preview panel was measured; a display with one pixel per point; macOS 26; how it feels by hand. Each screen change still starts with one stall of 30 to 55 ms while the new screen is built, and the first use of a screen after launch takes between a tenth and a third of a second. Not released
- The preview first stopped by itself on the maintainer's clicks: its waiting loop gave its turn back to the process's outermost run loop, which AppKit stops when an event arrives, so the process exited as if finished. Run from a run-loop block instead, it held through 90 seconds of real clicks
- The maintainer tried that preview, said it looked fine and asked to deploy. Published 0.3.3 from a tag on `main`, with this entry's work and the tile colour and focus changes below, and the release's test step standing in for the pull request's check again. All three release jobs passed. Checked from outside: Gatekeeper accepts it as notarized Developer ID, it is version 0.3.3 (3003), the zip's signature verifies with the update key built into the app, and the public feed serves 0.3.3. The installed copy was still 0.3.2 when this was written

## 2026-11-11 — Tile colour and focus matched to Control Center

- The maintainer liked the measured backdrop, but found the tiles too dark and not glassy enough next to Control Center, and noticed the panel turning darker when it lost focus
- Measured Control Center's tiles on plain colour fields. Brightness follows the law found on grays, and colours come out about 1.25 times more vivid than what is behind the tile. Ours cut colour by a third, because of the gray layer over the glass
- Tried eight ways to shade the glass in a lab window and scored each against Control Center on seven fields. A shade that changes brightness only, plus a saturation boost of 1.25, came closest: 17 levels of error in total over 21 readings, against 88 for that shade alone and 147 for the gray layer used before
- In the real panel the boost did nothing at first, because the tiles share a glass container that draws their glass. Moved it to the whole panel. The app's icon and the screenshot preview undo it. A second way, a dodge blend on each tile, scored 97 or worse
- Glass in a window that isn't key is drawn darker and flat. SwiftUI's environment switches didn't change that. Answering `hasKeyAppearance` from the panel's window did: a capture of the panel after it lost the keyboard reads the same as the focused one, and the Write button keeps its colour
- Verified: 317 tests pass and the app builds. Through a tile the panel is within 4 levels in 100 of Control Center on all seven fields, and reads the same on dark grays. The app icon's colours are unchanged, and the pinned panel and the Light theme look as before. Captured next to Control Center over a colour gradient, a white page, a dark page and the desktop
- Not verified: the installed app, since only the preview panel was captured; the look while text streams in; whether a boost over the whole panel costs anything while it animates; the colour of selected text in a pinned panel that isn't focused. Not released

## 2026-11-11 — Backdrop rebuilt from measurements of Control Center

- The maintainer rejected the blurred card behind the panel as a box that was not really transparent, and a wider band of glass because it blurred everything. Stopped judging by eye: put a checkerboard behind the real Control Center and read its blur and tone square by square
- Found a slight, local effect with no tint: 3 points of blur and 10% darkening, fading within about 40 and 126 points of the modules. Every earlier version blurred several times more and tinted what it blurred
- Rebuilt the backdrop on the window server's blur, in six nested windows plus one for the darkening, and tuned the tiles to Control Center's tone. On the same checkerboard ours reads 2.8 to 3.1 points of blur, 90% white, and 73% and 13% through a tile, against Control Center's 3.0, 90%, 73% and 13%
- Earlier captures were misleading because the preview window was never the key window, and glass in such a window is drawn flat and gray
- Text to read or type stays on frosted glass. Tiles are 12 points apart with rounder corners
- Verified: 315 tests pass, the app builds, and the backdrop keeps its numbers after the panel closes, reopens and changes height. Captured next to Control Center over a white app, a dark app, a colour gradient and the desktop
- Not verified: the real app with the new backdrop, since only the preview panel was captured, and how it looks while text streams in. Not released: using the private call is the maintainer's decision

## 2026-11-11 — Panel matched against Control Center on screen

- The maintainer found 0.3.2 still looked bad next to Control Center and asked for the closest match, compared on several backgrounds
- With the maintainer's permission, built a temporary preview that showed the panel and the real Control Center in the top-right corner over a white app, a dark app, a bright gradient and the desktop, and captured each. Nothing was committed from it
- What the comparison settled: clear glass tiles; the style and context chips grouped in one tile with flat chips, solid white when on; a soft blur built into the panel's window behind and around the tiles, which closes the panel when clicked; disabled buttons dim only their label. The halo's mask had its fade inside the tiles at first, found by its tests and fixed
- Remaining gap: over a dark app in light mode the blur is a light frosted card, because macOS has no public pure blur. Recorded in KNOWN_ISSUES.md
- Verified: 313 tests pass, including where clicks land around the halo, and the app builds. Not verified: the panel in daily use with the halo, such as clicking just beside it

## 2026-11-11 — Backdrop removed

- The maintainer installed 0.3.1 and sent screenshots with the panel open and closed: the backdrop grayed out half the screen without blurring it, and clear glass showed the app's text through the tiles. It looked very bad
- Removed the backdrop window and clear glass. Tiles are frosted glass again; the dark panel with white text, interactive glass buttons and white "on" chips stay
- Verified: 305 tests pass and the app builds. Not verified: how it looks on screen
- Published 0.3.2 from a tag on `main`, with the release's test step standing in for the pull request's check again. All three release jobs passed; the command waiting on them lost its connection to GitHub, which looked like a failure until the run was read. Checked from outside: Gatekeeper accepts it as notarized Developer ID, it is version 0.3.2 (3002), and the zip's and the feed's signatures verify with the update key inside the installed app. The maintainer's Mac had already updated itself to 0.3.2

## 2026-11-11 — Control Center look for the panel

- The maintainer compared the panel with Control Center and asked for the native look, including Apple's glass buttons that flex when pressed
- Added a click-through backdrop window that dims and slightly blurs the side of the screen behind the panel and fades out beyond it, hidden while the panel is pinned. The panel is dark with white text when the theme is Match system, its tiles are clear glass over the backdrop, its buttons use interactive glass, and chosen chips are white instead of purple. Settings is unchanged
- The rules for which glass a shape gets and where the backdrop goes are plain code with tests. 310 tests pass and the app builds without warnings
- Not verified: how any of it looks, because glass and behind-window blur don't render offscreen; that clicks still land on clear glass, which has the 2% fill as a precaution; and how strong the dim and blur feel. The maintainer reviews it on screen
- Published 0.3.1, with this and the Writing Tools fix, from a tag on `main`. The pull request's own check was still running when `main` moved, so the release's test step stood in for it, and all three release jobs passed. Checked from outside: Gatekeeper accepts it as notarized Developer ID, it is version 0.3.1 (3001), the zip's and the feed's signatures verify with the update key inside the installed 0.3.0, and the public feed serves 0.3.1

## 2026-11-11 — Back covered by Apple's Writing Tools

- The maintainer tried 0.3.0: Explain worked against the live API, but Back sometimes did nothing and the app sometimes felt slow
- Read the system log of the installed app instead of driving the screen. No hang or unresponsive report. Apple's Writing Tools set up its floating button and host window inside OmanAI's panel seconds before the failed Back, and it had done so in 0.2.1 too
- Turned Writing Tools off for OmanAI's own text in the panel and Settings. A new test checks that the panel's text views and a one-line field's editor report it off; the field's editor reported "limited" before
- Back now writes the screen it went to in the system log, without any text
- Verified: 302 tests pass and the app builds. Not verified: Back on screen after the change, and the cause of the slowness

## 2026-11-11 — Explain, smaller buttons and spending

- Added Explain to the panel: it reads the selected text as its recipient would and says what they will understand, how it sounds and what could be misread. It uses the conversation's context, has its own short system prompt and an assignable shortcut, and its result can be copied but never pasted
- Proofread, Rewrite and Explain are now one row of 40-point capsule buttons instead of two 80-point cards
- Added a Spending page to Settings with totals for today and this week and bar charts for the last 14 days and 8 weeks. Each Claude request now records its token counts in a new `api_usage` table, priced with Anthropic's list prices from 2026-11-11. No text is stored
- Verified: 301 tests pass, 30 of them new, and the app builds. Token counts are read separately from the stop reason, so a change in how Anthropic reports usage can't make answers look cut off. Offscreen renders checked the button row, the explanation screen and the Spending page in light and dark, with real charts. Glass doesn't render offscreen, so the buttons' shapes were measured instead: the widest label needs 104 of its 115 points
- Not verified: Explain against the live API, which needs a few real requests with the maintainer's key, and the new buttons as glass on screen. The costs are checked against hand-worked figures, not against a real Anthropic bill
- Removed this session's leftover build copies from LaunchServices. Only `/Applications/OmanAI.app` and an older copy in the Trash are still registered
- Published 0.3.0 from a tag on `main`, after CI passed on pull request #7. All three release jobs passed. Checked from outside: Gatekeeper accepts it as notarized Developer ID with the ticket stapled, Sparkle's helpers are signed by the same team, it is version 0.3.0 (3000), the zip's and the feed's signatures both verify with the update key inside the installed 0.2.1, and the public feed address serves 0.3.0. Not checked: the update itself on the maintainer's Mac

## 2026-11-11 — Security review and fixes

- Reviewed what leaves the Mac, the clipboard handling, the API key, prompt injection, the two permissions, Sparkle updates, the release pipeline and the repository's history, then fixed what the review found. The choices made are in DECISIONS.md
- Panel and API: prompt tags that selected or pasted text can't forge, cut-off responses no longer accepted as finished, hidden context no longer sent unseen, an uncropped screenshot preview, requests that wait for the screen capture, results cleaned of hidden characters, the clipboard read only on request, and smaller fixes
- Clipboard and paste: `ClipboardRoute` gives the clipboard back when the app has read the paste and undoes a copy that arrives late. No synthetic ⌘C for terminals, remote desktops and virtual machines. Insert checks where the cursor is, and terminals need a second press
- Releases: the workflow is split into check, build and publish, with secrets in an approved `release` environment. Sparkle now requires a signed feed and checks an update before unpacking it. GRDB, Sparkle and XcodeGen are pinned. docs/RELEASING.md describes the new setup
- Verified: 266 tests pass, and passed 20 runs in a row, half of them with every CPU core busy. The app builds. A throwaway Release build and a throwaway key showed that the feed tool signs the feed once the app asks for it, and both signatures checked out independently. Lazy pasteboard delivery was checked between two processes on a private pasteboard
- Not verified: capture and paste in real apps with the new clipboard code, which needs an on-screen test. The new prompt format against the live API, which needs a few real rewrites. The workflows and `setup-release-secrets.sh`, which have not run since they changed. A real update from 0.2.0
- A second review of the merged changes found ten more points. Fixed: overlapping clipboard operations, a black flag emoji that could hide text, a saved key that macOS won't hand over being reported as missing, a fragile check in the setup script, and two duplicated helpers. `Package.resolved` turned out to be rewritten by Xcode as well as by `swift test`, so it is no longer committed. 271 tests pass
- Added the tag and `main` rulesets on GitHub, and a landing page in `site/` with a demo of the panel that visitors can try. Checked at desktop and phone widths in light and dark. It is not hosted anywhere yet
- Published 0.2.1 from a tag on `main`, with everything above. It was the first run of the reworked release workflow, and all three jobs passed: the tests, a notarized build, and a release with a signed feed. Checked from outside: the feed's signature is valid for the update key inside an installed 0.2.0, the feed's length matches the zip on GitHub, the address the app asks serves that feed, and the build log shows the same update key going into 0.2.1. Not checked: the zip's own signature, which the app checks itself when it updates. The run asked for no approval, see KNOWN_ISSUES.md
- The maintainer updated an installed 0.2.0 to 0.2.1 from inside the app, the first real update through Sparkle. Read from the installed copy afterwards: version 0.2.1 (2001), the same Developer ID team, a valid signature with the notarization ticket stapled, both new update checks on, and the same update key. The app only installs a zip whose signature it has checked, so the zip's signature is settled too
- The maintainer then tried 0.2.1 and reported that everything seems to work, which covers the Accessibility permission carrying over. With that, every acceptance point of W7 is met, and PLAN.md marks it done. W1 to W6 stay in progress until the maintainer signs off on their acceptance lists
- Next for the maintainer: choose where to host the landing page, and run `mac/scripts/setup-release-secrets.sh` so that a release asks for approval (see KNOWN_ISSUES.md)

## 2026-11-10 — Pivot to a menu bar writing tool, native Swift build

- Direction changed: writing tool first, meeting recorder parked. Decisions recorded in DECISIONS.md, phases W1 to W5 added to PLAN.md, CLAUDE.md and README.md updated
- Built in `mac/`: `OmanKit` package (OmanCore contract, ClaudeAPI, OmanStorage, SystemBridge, OmanUI) and the app shell (status item, non-activating panel, Settings window). The four modules were built in parallel by subagents against one shared contract, then reviewed and merged
- Haiku 5.5 is the default model, with Sonnet 5.5 and Opus 5.5 in Settings. Actions are Proofread, Rewrite, styles, free-text instruction and Compose
- Verified: 145 tests pass; the signed app builds and runs at a 28 MB footprint; scripted clicks on the icon open and close the panel under it while the frontmost app stays frontmost; every screen and both Settings tabs were checked in offscreen renders
- Not verified yet, because it needs the user's Accessibility grant and API key: selection capture and paste in real apps, typing in the panel, a live Claude request, real mouse clicks on the icon. W1 to W5 stay [IN PROGRESS] until those pass
- Fixed after the user's first try: Cmd+V did nothing in text fields, because a menu-bar-only app has no Edit menu. Added one for the Settings window, and direct handling of editing shortcuts in the non-activating panel, including non-Latin keyboard layouts
- oman did not appear in the Accessibility list because the build ran from a temporary folder. Installed a signed Release build to `/Applications/oman.app`
- Liquid Glass pass: the panel is now floating glass tiles in a fixed transparent window so shapes can morph, and Settings moved to a sidebar. Minimum OS stays macOS 14 with a material fallback. Layout checked offscreen and 145 tests pass, but real glass rendering has not been seen, because this session has no Screen Recording permission. The user is taking the design to Claude Design
- Signing: no Developer ID certificate on this Mac. The only paid team in Xcode belonged to a different account, and Xcode's login for it was rejected. The user needs to confirm which account signs
- The user likes the panel's look. Fixed a freeze: the main thread spun at 100% inside AppKit's Password AutoFill heuristics, which also made buttons look dead. Could not reproduce it on demand, so the fix (AutoFill heuristics off, confirmed idle afterwards) still needs real use to confirm
- Added assignable shortcuts (global, per style, and for results), redesigned Settings with new options (theme, quality, language, standing rules, default style, panel defaults), a pinned panel as a draggable floating window, and Apple's on-device model. 194 tests pass; the on-device model ran for real on this Mac. Real key presses for global shortcuts, dragging, and the look of the new Settings are not verified by me
- Second design pass from the user's feedback: curved drag grip at the panel's top-right corner, an opaque draggable Settings window, no bouncing motion. Installed the flow icon and menu bar glyph
- Signing: Developer ID works with the personal Apple Developer account (team S72639F3BR). Added `mac/scripts/release.sh` for sign and notarize
- First notarized build: Gatekeeper reports `Notarized Developer ID`, the ticket is stapled, and it is installed in `/Applications`. The signature changed, so Accessibility has to be allowed again. Selection reading and paste have not been re-tested on this build
- The app is now named OmanAI. The bundle ID, Keychain service and database folder did not change, so saved styles and the API key carry over
- Third design pass: the pinned panel's grip is a dark curve with a thin glass border, and Settings has no animation at all, including a hand-drawn switch. The first curved grip could not drag for two reasons, both found with real mouse events: shapes above the drag area took the click, and Liquid Glass in a custom shape counts as clear to the window server. Real drags moved the installed panel from the middle and both ends of the curve. The final build only removed an extra grab area that did not catch clicks
- Accessibility has been refused since the move from the Apple Development build to Developer ID, because the existing grant is tied to the old signature. It needs the user to remove OmanAI from the list and allow it again. Selection reading and paste still need re-testing on the Developer ID build, and the new Settings has been checked offscreen only
- Prepared the project for open source and automatic updates: MIT license, public README and contributor files, GitHub Actions for tests and for signed releases from a tag, Sparkle updates from GitHub Releases, an ad hoc default build, and the meeting recorder moved to an archive branch
- Published the repo and released `v0.2.0` through GitHub Actions. Verified: 200 tests pass locally and on GitHub, an ad hoc build works with no Apple account, the published app passes Gatekeeper as notarized Developer ID with Sparkle's helpers signed, and the feed's signature matches the key built into the app. Not verified: no installed app has updated itself yet, because 0.1.0 has no updater and the first real test needs a later release
- Next: a test and security review, the bug pass, and the landing page

## 2026-04-28 — Project bootstrap

- Repo created at github.com/romanbitca/oman-ai
- Created README.md, CLAUDE.md, PLAN.md, DECISIONS.md, KNOWN_ISSUES.md, SESSION_LOG.md
- Stack and v1 scope locked
- Next: run Phase 1 (Skeleton) with Claude Code

## 2026-04-29 — P2 verified by user

- Confirmed on user's Mac: app launches, `personal.db` auto-created at correct path, workspace switcher works, creating new workspaces produces new `.db` files, all schema tables present, settings seeded correctly, typecheck and lint pass, no console errors
- P2 closed. Next: P3 — Mac audio recording

## 2026-04-28 — P2 SQLite + workspaces implemented

- `better-sqlite3` 11.5 + `@types/better-sqlite3` installed; native module rebuilt for Electron 33's arm64 ABI via `electron-builder install-app-deps` (added as `postinstall` script so future installs stay correct)
- Workspace files at `~/Library/Application Support/oman/workspaces/{slug}.db` (Mac) — uses `app.getPath('userData')`; same code maps to `%APPDATA%/oman/workspaces/{slug}.db` on Windows
- `electron/services/migrations.ts`: schema-V1 SQL block (all 7 tables incl. `meetings_fts` FTS5), `applyMigrations` keyed by `PRAGMA user_version` and wrapped per-step in a transaction; `seedSettings` writes the three seed rows with `INSERT OR IGNORE`
- `electron/services/workspace-manager.ts`: `listWorkspaces`, `getCurrentWorkspace`, `switchWorkspace`, `createWorkspace`, `deleteWorkspace`, `initWorkspaces`, `closeCurrent`. WAL journal mode enabled. `slugify()` normalises display name to filesystem-safe slug
- `electron/ipc.ts`: four `ipcMain.handle` channels (`workspace:list|current|create|switch`); create auto-switches
- `electron/preload.ts`: exposes typed `omanApi.workspaces.{list,current,create,switch}` via `contextBridge`
- `electron/main.ts`: `initWorkspaces()` + `registerIpc()` on `app.whenReady`; `closeCurrent()` on `before-quit`
- `shared/types.ts`: `WorkspaceMeta`, `OmanApi`, and `Window.omanApi` global declaration
- `src/store/workspace-store.ts`: Zustand store with `current`, `workspaces`, `ready`, `load`, `switchTo`, `create`
- `src/components/workspace-switcher.tsx`: top-left dropdown button — shows current slug, lists all workspaces, inline "+ New workspace" form (Enter to submit, Escape to cancel, click-outside to close); displays IPC errors inline
- `src/App.tsx`: header bar with switcher; "oman" remains in main panel
- Verified end-to-end: clean userData dir → `npm run dev` auto-creates `personal.db`; sqlite3 confirms 7 spec tables + FTS5 internals + seeded settings (`transcription_mode=local`, `anthropic_api_key=NULL`, `drive_upload=false`) + `user_version=1`. An env-gated routine in main.ts (added then reverted) exercised create/switch/switch-back; user separately drove the UI to create a `t` workspace, confirming the full renderer→IPC→manager path
- `npm run typecheck`, `npm run lint`, `npm run build`, `npm run dev` all clean
- Next: P3 — Mac audio recording

## 2026-04-28 — P1 Skeleton implemented

- electron-vite + electron-builder wired up; main in `electron/`, preload at `electron/preload.ts`, renderer in `src/`
- TypeScript strict mode, project references (`tsconfig.node.json` for main/preload, `tsconfig.web.json` for renderer)
- Path aliases configured in both tsconfig and electron.vite.config.ts: `@/` → `src/`, `@shared/` → `shared/`, `@electron/` → `electron/`
- Tailwind 3 with `darkMode: 'class'`; `class="dark"` set on `<html>` so dark is the default theme
- shadcn/ui initialized via `components.json` (neutral base, CSS variables); `cn` helper at `src/lib/utils.ts`; full neutral color tokens in `src/globals.css`. No components added yet (none needed for P1)
- Zustand installed but unused yet; reserved for P2
- Scripts: `dev`, `build`, `dist:mac`, `dist:win`, `typecheck`, `lint`, `format`
- `electron-builder.yml`: dmg (arm64+x64) + nsis (x64), GitHub publish target, `mac.identity: null` for unsigned local dist (P12 will revisit)
- System tray with placeholder 22×22 PNG (`resources/tray-icon.png`); macOS template-image flag for menu-bar dark/light auto-invert. Click toggles main window; right-click shows Show/Hide + Quit
- Main window 1200×800, min 900×600, dark backgroundColor, autoHideMenuBar
- Empty React app shows "oman" centered (`src/App.tsx`)
- ESLint 8 + Prettier; rules forbid `any`, ignore underscore-prefixed unused vars
- Verified: `npm run typecheck` passes, `npm run lint` passes, `npm run build` produces `out/{main,preload,renderer}` cleanly, `npm run dev` launches Electron and main window with no console errors
- Gotcha discovered: `sandbox: true` + ESM preload fails silently. Documented in KNOWN_ISSUES.md; using `sandbox: false` for now
- P1 verified working on user's Mac: window opens, tray icon renders and toggles the window, no console errors
- 7 implementation decisions formalized in DECISIONS.md (sandbox flag, app ID, mac identity, tailwind/eslint versions, tray template image, window-close behavior, external link handling)
- Next: P2 — SQLite + workspaces
