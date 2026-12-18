# Plan

Phased roadmap. Mark each phase with status: [TODO], [IN PROGRESS], [DONE date], [BLOCKED reason].

W1 to W15 are marked done with the date their work reached a release: 0.4.6 on 16 November 2026, and W12's model switch, merged on 30 November, in 0.4.8, since 0.4.7 was never published. W16 to W19 and the Mac half of W20 are in 0.4.8 too. What hasn't been tried on screen for each is in KNOWN_ISSUES.md.

---

# Writing tool (current focus)

Native Swift menu bar app in `mac/`. See DECISIONS.md, 2026-11-10.

## W1: Capture and replace [DONE 2026-11-16]

Clicking the menu bar icon reads the selected text from the frontmost app without taking focus. Replace pastes over it and restores the clipboard.

Acceptance:
- Works in Slack, Telegram, Mail and Gmail in Chrome
- The selection survives opening the panel and typing in it
- The clipboard holds its previous contents afterwards
- If the selection changed, nothing is pasted and the panel says so

## W2: Panel, Claude and Compose [DONE 2026-11-16]

Panel laid out like Apple's Writing Tools: Proofread, Rewrite, free-text instruction, Compose. Streaming result with Replace or Insert, Copy, Try again and a typed adjustment. API key and model picker in Settings, with Haiku 5.5 as the default model.

Acceptance:
- A rewrite streams into the panel and Replace puts it in the source app
- With nothing selected the panel opens in Compose, and Insert pastes at the cursor
- API errors appear in the panel and the original text is untouched

## W3: Styles [DONE 2026-11-16]

Settings editor to create styles from pasted messages, with an optional note and a test sentence. Style buttons in the panel. The style chosen last in each app is preselected, As written included.

Acceptance:
- Styles persist across launches
- A second request with the same style shows `cache_read_input_tokens > 0`
- A rewrite sounds like the person who wrote the samples

## W4: Context [DONE 2026-11-16]

Paste box, Use clipboard, Pin, and a screenshot of the window being written in with a thumbnail preview.

Acceptance:
- Context changes the result, and nothing is sent that the panel did not show
- Only the source window is captured
- Screen Recording permission is requested only on first use

## W5: Finish [DONE 2026-11-16]

First-run setup in the panel, launch at login, signed build.

Acceptance:
- A fresh install reaches a working rewrite by following the panel alone
- Accessibility permission survives a rebuild

## W6: Shortcuts, floating panel, on-device model [DONE 2026-11-16]

Assignable global and result shortcuts, a redesigned Settings with more options, a pinned panel that works as a floating window, and Apple's on-device model as an alternative to Claude.

Acceptance:
- A global shortcut runs its action on the selection from any app
- A pinned panel can be dragged, stays on top, and keeps its position
- Rewrite and Compose work on the on-device model with no API key
- The panel does not freeze after focus changes, such as taking a screenshot

## W7: Releases and open source [DONE 2026-11-11]

Signed and notarized builds published from a Git tag by GitHub Actions, automatic updates through Sparkle and GitHub Releases, and the files an open-source project needs.

Acceptance:
- Pushing a tag such as `v0.2.0` publishes a notarized zip and `appcast.xml` on GitHub Releases
- An older installed version finds the new one and installs it, and Accessibility keeps working afterwards
- Someone without an Apple Developer account can clone the repo, build it and run the tests

## W8: Explain and spending [DONE 2026-11-16]

An Explain action that tells the person how a reader will understand their text, smaller action buttons, and a Spending page in Settings with charts per day and per week.

Acceptance:
- Explain on a selection says what a reader will take from it and names anything unclear, in the language of the text
- An explanation can't be pasted, and Try again gives a new reading
- Proofread, Rewrite and Explain fit on one row
- Spending shows today, this week, the last 14 days and the last 8 weeks, and a Claude request appears there straight after it finishes

## W9: Choices in the panel, Settings and the icon [DONE 2026-11-16]

The panel hangs where Control Center does. Templates and context are plain choices that start nothing. Settings and the menu bar icon are redesigned from proposals the maintainer picks.

Acceptance:
- The first tile starts 12 points below the menu bar, as Control Center's first module does
- A template chip only chooses. As written is first and means no template. Proofread, Rewrite and Compose use the chosen one
- The templates stay on one line behind a thin divider and scroll sideways when there are many
- Screen, Messages and Clipboard each turn on and off, in any combination, and only what is on is sent
- Settings is a window with a tab for each page in its toolbar, built from macOS's own controls, and as tall as the page it shows
- A style is edited in a sheet, and deleting it asks first
- Spending can be read for today, this week, this month, last month and all time, with the requests, the tokens and a list by model
- The menu bar icon is the single wave the maintainer chose

---

# Meeting recorder (parked 2026-11-10)

Everything below is parked until the writing tool ships. P1 and P2 produced an Electron skeleton, which is kept on the `archive/meeting-recorder` branch.

---

## W10: Answers that hold up [DONE 2026-11-16]

The prompts are judged by what the real models answer, many times over, and not by one reply. On 12 November 2026 the maintainer said yes to the two changes a person can see, Proofread about a second slower on Haiku and As written keeping lower case, and they ship in 0.3.5.

Acceptance:
- Proofread corrects spelling, grammar and apostrophes and keeps the person's wording and shorthand, on each Claude model at each quality
- With As written, a message typed in lower case stays in lower case, and a missed capital in text that mostly has them is put right
- With a template, capital letters, apostrophes and the final full stop follow the template's messages, in both directions, and nothing is added
- Explain gives only the reading, in the language of the text, and says so when a text reads clearly
- `LiveWritingTests`, run with a key, has no more than 1 answer in 20 failing a check
- Each date under the Spending chart sits under its own bar, and none is cut off
- The website runs on an nginx image that still gets updates

---

## W11: What Proofread changed [DONE 2026-11-16]

After a proofread the panel shows what changed, in one of two ways chosen in Settings.

Acceptance:
- With At once, each changed word is tinted as soon as the result appears, and the count in the header shows the words they replaced, struck through
- With When I ask, the result stays plain until Show changes is clicked
- "No changes" when nothing was corrected, and Show original when most of the words changed
- Replace and Copy deliver the corrected text, whatever is on show
- ⌘O does what the header button does

---

## W12: Dictation [DONE 2026-11-30]

Speak instead of typing, in any app or in the panel, with the words shown live and turned into text on the Mac.

Acceptance:
- Holding Hold to dictate shows the glass pill with the words as they are said, and letting go pastes them at the cursor
- Start or stop a long dictation starts listening on one press and pastes on the next; the pill's check button and the menu bar icon finish it too
- Escape cancels and pastes nothing
- The pill hangs under the menu bar icon, or sits at the bottom of the screen when Settings says so, and never takes the keyboard
- Settings chooses its look: Card, with the seconds and Done above the words in a glass card, or Floating, with the words on a soft blur above them
- In the panel, the microphone buttons and the shortcuts put the words into the field being typed in, live
- Apple's model works on macOS 26 and later with no download from OmanAI; Parakeet and Whisper download from Settings with progress, and can be removed
- The language list follows the model, with Automatic first where the model can work the language out
- With a live model, the first words show within about a second of being said
- Settings lists the models with their languages, speed and size, and downloads, chooses and deletes them
- The person's own words are written their way, filler words go if Settings says so, and a downloaded model is unloaded after the time Settings gives
- Cancel and Done sit beside the words for a long dictation
- Each kept dictation's text is listed in OmanAI's window (W13), with Copy and Delete, and that window says how many to keep; the sound is never kept
- Without the microphone permission, or with a model still to download, the pill says what to do
- Control, Option or Command keys, left or right, one or several held together on their own, hold to dictate or start a long dictation, recorded apart for each in the Shortcuts tab
- The pill's ✨ opens the dictated words in the panel to proofread or rewrite them, and Insert puts the result at the cursor
- Compose's Copy last transcript copies the last dictation
- Settings chooses the microphone, sounds, muting the Mac while listening, a space after the words and Return or ⌘Return after them
- The model list groups nine models as Live, Accurate and Small and says in words how soon each one's words show, which of the person's languages it knows and how big it is
- With more than one model downloaded, a chip after the pill's seconds shows the model listening and switches to another, keeping the words heard so far; Settings can turn it off
- Where nothing that takes text has the cursor, the words wait in the pill until a field gets it and they go in there, or until Paste, Copy, × or a minute

---

## W13: OmanAI's own window [DONE 2026-11-16]

What OmanAI did for the person, in a window that opens when OmanAI is opened again or from the menu bar icon's menu.

Acceptance:
- Opening OmanAI while it runs shows the window, called OmanAI, and not Settings; a right-click on the menu bar icon offers Open OmanAI, OmanAI Settings and Quit
- This week, This month or All time is chosen at the top and sets every tile
- The first tile says the words spoken in the stretch and draws it as OmanAI's wave, which follows the pointer and says what each day, week or month held
- Beside it are the streak, with this week's days as dots, and the speed in words a minute against typing
- Three more tiles are chosen by what there is to say: fixes by kind, how many corrections a proofread needs, where the person dictates, the time saved, or an invitation to proofread
- A map of the year has a square for each day, darker for more, for words or for fixes, and pointing at a square says what the day held
- The transcripts are listed day by day with search, Copy under the pointer, the whole text on a click and Delete on a right-click; the heading says how many are kept and chooses how many to keep
- The numbers are counted without the words, so they stay right when transcripts are deleted or not kept
- Someone new is told how to start, and someone who only writes sees fixes where the words would be
- The window has a light and a dark form

---

## W14: Quick fix [DONE 2026-11-16]

An option on Proofread's global shortcut that corrects the selection and puts it back without opening the panel. See DECISIONS.md, 2026-11-13.

Acceptance:
- With Quick fix on, Proofread's shortcut corrects the selected text in any app and pastes it over the selection, and no panel opens
- ⌘Z in the app brings back what was there
- The menu bar icon's wave rocks while it works, a check mark shows when it is done, and an exclamation mark when nothing was pasted
- Nothing is pasted when nothing is selected, the selection changed, another app is in front, nothing needed correcting, or most of the words changed
- A click on the icon's mark, or Show Last Quick Fix in its menu, shows the last quick fix in the panel with its changes marked
- Nothing appears in or near the text field

---

## W15: The person's own actions [DONE 2026-11-16]

Instructions written once in Settings, such as "Make it shorter" or "Turn into bullet points", run on the selection from the panel or from a shortcut, as saved versions of Describe your change.

Acceptance:
- Settings has an Actions tab where an action is added, edited in a sheet with its name, instruction, result and shortcut, and deleted after a question
- An action's result is either pasted with Replace or Insert, as Rewrite's is, or only read, as Explain's is
- The panel shows the actions on one line under Proofread, Rewrite and Explain, which keep their size and place
- An action whose result is pasted sends what typing its instruction into Describe your change sends, with the chosen template and context
- An action whose answer is only read uses the context but not the template, and its answer is never pasted
- An action's shortcut runs it on the selection from any app
- Actions and their shortcuts are still there after OmanAI restarts, and a database from 0.4.5 opens with them
- An action that asks for a length or a form, such as five words or one sentence, gets it, on dictated words too

---

## W16: Say a change [DONE 2026-12-15]

A shortcut held over selected text listens for an edit, runs it, and shows the result in the pill before it goes in. With nothing selected the words become a Compose request at the cursor. Details in `reports/OmanAI next five features.md`, build 1.

Acceptance:
- Holding the Say a change keys over a selection in any app shows the pill listening for a change, and letting go writes the change in the style remembered for that app
- Words naming Proofread, Rewrite, Explain or one of the person's actions run that action
- The result shows in the pill with its changes marked; Replace or a tap of the key puts it in, Esc keeps the original, holding the key again changes the result further
- Nothing is pasted if the selection changed; ⌘Z in the app brings back what was there
- Show Last Change opens the last change in the panel

## W17: Tidy what I say [DONE 2026-12-15]

Each dictation is proofread for speech in the style remembered for its app before it goes in, with the words as said one click back. On by default (DECISIONS.md, 2026-12-15).

## W18: The language beside the model [DONE 2026-12-15]

The pill's chip names and switches the language as well as the model; extra dictation keys each have a language and a model; Automatic can be limited to the person's languages; a key can write in another language.

## W19: Your words that learn [DONE 2026-12-15]

Spellings learned from the fixes the person makes, kept in Your words and used by dictation and the writing tools.

## W21: OmanAI's window redesign [IN PROGRESS]

Step 1 of the meetings build (see DECISIONS.md, 2026-12-15): Home in the quiet tiles look, a Dictations page, and a sidebar or tabs layout chosen in Settings with a picture of each.

Acceptance:
- Home and Dictations are in the sidebar by default, and in the toolbar's tabs with Tabs chosen; switching in Settings changes an open window at once
- Home keeps the last few transcripts with Show More; Dictations lists them all and searches all
- Nothing jumps when a row shows Copy, and search stays in the list's heading

## W22: Meeting recording, folders and copy [IN PROGRESS]

Step 2 of the meetings build (see DECISIONS.md, 2026-12-15): OmanAI notices a call, offers to record it from a small window in a corner of the screen, records the microphone and the call's sound, and once the call ends writes the transcript with Parakeet on the Mac. Only the text is kept. Meetings sit in folders, and a transcript copies in one click.

Acceptance:
- A call in Google Meet or Teams in a browser, or in Zoom, Teams, Slack, FaceTime or Webex, shows the corner window within a few seconds, as Settings › Meetings says: Ask Me, Record Right Away or Do Nothing, at the bottom right or under the menu bar
- Record also works from the window's toolbar, the panel and the menu bar icon's menu, with no call, recording everything the Mac plays
- While recording, the menu bar icon is a red clock, and the Meetings page shows both sides' levels, or the words as they come with Live on
- When the call ends, the recording stops by itself, the transcript is written with You and Others, the sound is deleted, and the corner window offers Open and Copy
- A transcript that can't be written keeps its sound and has Try Again; a recording cut short by a quit is written at the next launch
- Meetings are listed by day, searched by name, app or words, and kept in folders made in the sidebar or the tabs' chips; deleting a folder keeps its meetings
- Copy Transcript copies the title, the date and each turn with its time; Without Times and Text Only too; each turn copies alone
- Select on a meeting's page picks several turns, with Shift for every turn between, and Delete removes them, with the screen pictures under them, after asking
- On macOS older than 14.4 nothing records, and the page and Settings say why

## W23: Chat per meeting [IN PROGRESS]

Step 3 of the meetings build (see DECISIONS.md, 2026-12-15): an Ask bar under a meeting's transcript. Claude answers from that meeting's transcript only, and each time an answer cites jumps to its turn.

Acceptance:
- A meeting with a transcript has the Ask bar at the bottom of its page; a question opens the chat, and the answer streams in with Stop
- Times in an answer, such as 01:22, are links: clicking one scrolls the transcript to that turn and lights it
- Chats are kept with the meeting: New Chat starts another, the history menu opens or deletes earlier ones, and deleting the meeting deletes them
- The model is Haiku 5.5 by default, chosen in the Ask bar or in Settings › Meetings; Apple's on-device model is never offered
- Without an API key, or when Claude fails, the chat says why and Try Again asks the same question again
- What a chat costs shows on the Spending page as Meeting chat
- The microphone in the Ask bar dictates the question on the Mac, and Ask sends it with the last words (2026-12-16)

## W24: Export, backup and sync of meetings [IN PROGRESS]

Step 6 of the meetings build (see DECISIONS.md, 2026-12-15). First part: transcripts written as Markdown files into a folder chosen in Settings. Second part: the backup file, Export Data… and Import Data… in Settings › General › Data. Third part: meetings, folders and chats in iCloud sync. Fourth part: dictations in iCloud sync, and screen pictures in the backup file (DECISIONS.md, 2026-12-16).

Acceptance (first part):
- With Export transcripts on, each ready meeting has a Markdown file in the chosen folder, in a subfolder for its OmanAI folder; Chosen Folders writes only those folders' meetings
- Renaming or moving a meeting moves its file; deleting it leaves the file
- With the folder missing, nothing is lost: the files are written once it's back

Acceptance (second part):
- Export Data… writes one .omanai file with the parts ticked: settings, styles, actions, dictations, meetings and folders, chats, spending. The API key is never in it
- Import Data… shows what the file holds and how much is new; importing adds only that, deletes nothing, and settings replace this Mac's only when ticked

Acceptance (third part):
- With Sync with iCloud on two Macs, a meeting recorded on one appears on the other with its transcript, folder and chats
- Renaming, moving or deleting a meeting, a folder or a chat on one Mac does the same on the other

Acceptance (fourth part):
- With Sync with iCloud on, a dictation kept on one device shows on the other, unless that device keeps none; deleting it on one deletes it on the other, and each keeps no more than its own limit
- Export Data… has a Screen pictures part, unticked by default; a file with it brings the pictures back on a Mac that has their meetings

## W25: Screen pictures and Claude Code access [IN PROGRESS]

Step 7 of the meetings build (see DECISIONS.md, 2026-12-15). First part: Claude Code reads the meetings through a read-only MCP helper inside OmanAI.app. Second part: pictures of the call's window and their text. Third part: the browser extension's share signal, and the person's own shared window or tab (DECISIONS.md, 2026-12-16).

Acceptance (first part):
- With Settings › Meetings › Claude Code access on, the line Settings shows (`claude mcp add --scope user omanai -- <path>`) gives Claude Code list_folders, list_meetings, search_meetings and get_transcript
- With it off, each tool says so; the helper never changes the database

Acceptance (second part):
- During a recorded call with slides, each slide is kept once as a picture with its text; a grid of faces isn't kept
- The meeting page shows a mark with each picture's time; chat answers from the slides' text and cites its times
- Pictures older than Keep pictures are deleted and their text stays; with Screen pictures off, nothing is taken

Acceptance (third part):
- In a Meet call with the extension, nothing is pictured while nobody shares, and slides are kept while someone else shares
- While the person shares a window, a tab or the whole screen in Meet or Teams on the web, pictures of it are kept (the whole screen since 2026-12-17)

## W26: Speakers and talk time [IN PROGRESS]

Step 5 of the meetings build (see DECISIONS.md, 2026-12-15). First part: talk time per side on the meeting page and in the export file. Second part: Speaker 1, 2, 3 within the call's sound. Third part: the Chrome extension that brings names from Google Meet. Fourth part: renaming a speaker, and Teams on the web (DECISIONS.md, 2026-12-16).

Acceptance (first part):
- A ready meeting shows "Talk time" with each side's minutes and share, and a bar split by share, between its heading and the transcript
- The export file's header has a "Talk time" line; shares add up to 100

Acceptance (second part):
- In a call with two other people, the transcript shows You, Speaker 1 and Speaker 2, numbered in the order they first spoke, and talk time lists each
- Without the split's models, as offline, the meeting is still written, with the others as "Others"

Acceptance (third part):
- With the extension loaded, Settings › Meetings › Chrome extension says when it was last heard from
- In a recorded Meet call with two other people, the transcript names both with the names Meet shows; a voice no name matches keeps its number
- In a recorded Meet call whose tab is in the background, or whose call is in Meet's picture-in-picture window, part of the time, the others' lines from then are named too

Acceptance (fourth part):
- Clicking a speaker's name on a meeting's page renames them in every turn, in talk time and in the exported file; another voice's name makes the two one
- In a recorded Teams call in the browser with two other people, the transcript names both with the names Teams shows

## W27: Calendar names [IN PROGRESS]

Step 4 of the meetings build (see DECISIONS.md, 2026-12-16): Google Calendar, read only, through a Google sign-in inside OmanAI.

Acceptance:
- Settings › Meetings › Names signs in on Google's page, then shows the account with Sign Out and a choice of calendars
- A recording takes the overlapping event's name, unless the person named it, and keeps who was invited; both show on the meeting's page and in the export file
- Coming Up over All Meetings lists the next calls with a link, and a click joins one
- The sign-in stays in the Keychain, never in a backup or iCloud
- Signing in with a real Google account works (tried 2026-12-16)

## W28: The next meeting in the menu bar [IN PROGRESS]

A second item in the menu bar, beside OmanAI's icon, for meetings: when the next call today starts, how long a recording has run, and a menu with today's calls and Record. See DECISIONS.md, 2026-12-16.

Acceptance:
- With Google Calendar signed in, the item says the next call today and when it starts, such as "Design sync in 25 min" or "Design sync at 16:00", or its calendar symbol alone when no call is left today (2026-12-17; "No meetings" before), and changes as the minute turns
- Settings › Meetings › Menu Bar chooses Title and Time, Time Only or Off, and the item changes at once
- While a meeting is recorded, the item shows the time in red, ticking each second, and the wave stays the wave
- A click lists today's calls with their times and apps, and clicking one joins it; Record Meeting, Stop Recording, Open Meetings and Meeting Settings… work from the same menu
- Without a sign-in, the item is the calendar symbol alone, and its menu offers Sign In to Google Calendar…

## W29: A faster window and clearer Settings [DONE 2026-12-17]

The maintainer asked for a plan to make the app faster and Settings better, without over-engineering, then for all of it to be built (2026-12-17). See DECISIONS.md, 2026-12-17.

Acceptance:
- A choice made elsewhere while Settings is open, such as the model in the dictation pill, stays after the next change in Settings
- Opening OmanAI's window reads nothing when nothing changed, and never reads every kept row on the main thread
- Moving the pointer over the Dictations list, and typing in a search, doesn't stall the window with thousands of dictations kept
- Settings › Meetings is in three parts, Dictation has a Tidy part, and the panel's switches are in Writing; each part of Meetings fits the window, and so does each part of Dictation but Model, whose list of speech models scrolls
- Each Settings row has a title and at most one line under it
- A meeting's page and the recording page redraw only what changed
- A long dictation with Parakeet Ultra, TDT v2 or Redux reads only the end that is still changing, and the transcript of an hour-long call is written as fast as before or faster

Checked on the maintainer's Mac with tests, timings and Settings drawn off the screen, in 0.4.18. The window hasn't been tried on screen with thousands of dictations.

## W30: Dictation and meetings together [DONE 2026-12-17]

The maintainer asked for the app to show how dictation and meetings work together, with a place to proofread and explain a text, a better meetings list and folders, and a folder proposed for each meeting (2026-12-17). They approved the drawings and picked the recommended option of each choice. Built in six steps; steps 1 and 2 were released one by one, steps 3 to 6 together. See DECISIONS.md, 2026-12-17.

Steps:
1. Home shows both: a Dictation card and a Meetings card, You Spoke and Top Folder, Meetings on the year map; the Dictations page is the Dictation page, with Time Saved, Fixes, Your English and Where You Dictate
2. Recent on Home is one list of dictations and meetings, with All, Dictations and Meetings, and no search
3. Write: a page opened from the toolbar, with Proofread, Rewrite, Explain and the person's actions in its title row; Open in Write from a dictation and from selected turns
4. The meetings list: people under each name, Unfiled, Select for several meetings, selected rows that touch drawn as one block, meetings dragged onto a folder, folders dragged into order
5. A suggested folder for a meeting, from its calendar series, its people or its name, only ever suggested; Settings › Meetings can turn it off
6. Your words correct meeting transcripts as they correct dictations

Step 1 is in 0.4.19, step 2 in 0.4.20, steps 3 to 6 in 0.4.25.

Acceptance (step 1):
- Home shows the stretch's words and time in meetings side by side, with the next call from Google Calendar
- You Spoke and Top Folder follow the meetings of the stretch; a meeting counts once it ends
- The year map counts minutes in meetings
- The Dictation page shows its four tiles for the stretch chosen, over every transcript

Acceptance (step 2):
- Home's Recent lists dictations and meetings together, newest first, or only one of them
- A meeting's row says how long it ran and who was there, and shows its folder; a click opens it
- Copy shows in the same place on every row, and nothing moves when it does
- Home has no search

Acceptance (step 3):
- Write opens from the toolbar over the page it was opened from, and goes back to it
- Proofread, Rewrite, Explain and the person's actions run as soon as one is picked, and not while typing
- The result can be copied, made the text, tried again, or changed by a description, typed or said
- A dictation's row and a meeting's selected turns open in Write with their words

Acceptance (step 4):
- A meeting's row in the Meetings list names who was there under its name, with its folder and length on the right
- Unfiled lists the meetings in no folder, under All Meetings and as a chip with tabs
- Several meetings can be selected and moved, copied or deleted together; selected rows that touch are one block, there and among a meeting's turns
- A meeting dragged onto a folder or Unfiled goes there, and folders are dragged into order
- A search in the Meetings list shows the words found under each meeting

Acceptance (step 5):
- A meeting in no folder shows "Move to" the folder its calendar series, people, company or name points to, with why; one click moves it
- Unfiled shows each meeting's reason, a folder pop-up and Move, and File N Suggested moves them all
- Nothing moves by itself, and Settings can turn suggestions off

Acceptance (step 6):
- A meeting's transcript writes Your words the person's way, as a dictation does: what a model heard for one before, and a close spelling
- In everyone's turns, when the transcript is written; earlier transcripts and live text stay as they were

## W31: Calls noticed sooner, which meeting records, talk time colors, new folders [DONE 2026-12-18]

After a day of calls, the maintainer asked for calls in the browser to be noticed sooner and their end too, for the menu bar to say which meeting it records, for talk time colors that tell people apart, for new folders where none fits, and for a call cancelled in Google Calendar to go sooner (2026-12-18). See DECISIONS.md, 2026-12-18. To ship in 0.4.28.

Acceptance:
- A Meet call in a browser whose windows can't be read is noticed from the extension's Meet page or the calendar event when it starts, and offered after 15 seconds of microphone without either
- A recording started by hand in such a call stops when the call ends
- Clicking the recording sign in the menu bar shows which meeting is recording, its app and since when, and opens it
- Each person in talk time keeps a color of their own; pointing at a part of the bar or a name brings it forward
- A meeting no folder fits shows a new folder with a name, from a repeating calendar event, a shared name, a project or a company; one click makes it with its meetings
- A call cancelled in Google Calendar leaves Coming Up and the menu bar within a minute

Checked on the maintainer's Mac with tests and pictures drawn off screen. Not tried in a real call yet.

## W20: Shortcuts, Control Center and the Action button [IN PROGRESS]

OmanAI's actions and dictation run from Shortcuts, a Control Center control and the Action button, on the Mac and the iPhone. The Mac half, six actions in the Shortcuts app, is in 0.4.8 (DECISIONS.md, 2026-12-15). The iPhone half is in 0.4.16 (DECISIONS.md, 2026-12-16).

Acceptance (iPhone):
- Proofread, Rewrite, Run Action, Explain and Get Last Transcript run from Shortcuts on the iPhone, as on the Mac
- Open OmanAI opens Dictate, Write or Meetings
- The Dictate control, added to Control Center, the Lock Screen or the Action button, opens OmanAI listening

---

## W16: The iPhone app [IN PROGRESS]

OmanAI on the iPhone, with what the Mac app does and the same look, built from the same package. See DECISIONS.md, 2026-11-14, and docs/IPHONE.md.

Acceptance:
- The app has five tabs: Write, Dictate, Meetings, Home and Settings
- Meetings lists the meetings that came through iCloud, searchable, and copies a transcript as the Mac does (2026-12-16)
- Write takes pasted, typed or dictated text and runs Proofread, Rewrite, Explain, Compose and the person's actions on it, with their styles and context, through Claude or Apple's on-device model; Use puts a result back in the box and Copy copies it
- Dictate shows the words as they are said with every dictation model the Mac has, copies them at the end, and hands them to Proofread or Rewrite
- Home shows the Mac window's counts, map and transcripts
- Settings has the Mac's choices, except those only a Mac has: shortcuts, the pill, Accessibility, the screen, opening at login, updates and remembering the style in each app
- The app has the Mac's icon and its glass look, in light and dark
- It runs in the simulator without signing, and on a phone with the person's own team from a file git ignores

---

## W17: Syncing through iCloud [IN PROGRESS]

The person's styles, actions and writing settings, the same on each of their devices through their own iCloud, when they turn it on. See DECISIONS.md, 2026-11-14, and docs/ICLOUD.md.

Acceptance:
- Settings has a Sync with iCloud switch, off by default, in builds signed for OmanAI's iCloud container, and nowhere else
- A style, an action or a shared setting changed on one device shows on the other, and a deletion on one deletes on the other
- When both changed, the newer change wins: a style or an action whole, settings one at a time
- Turning syncing on for the first time keeps the settings the person changed over the ones still at their defaults, whichever device is first
- What the person wrote is in CloudKit's encrypted fields
- The API key, dictation models and the device's own settings stay on each device; dictations sync since 2026-12-16, each device keeping as many as its own setting says
- Signing out of iCloud, or deleting OmanAI's data from it, keeps everything on the device

---

## P1: Skeleton [DONE 2026-04-28]

Set up Electron app: electron-vite, TypeScript, React 18, Tailwind, shadcn/ui, Zustand, ESLint, Prettier.

Requirements:
- electron-vite for build, electron-builder for packaging
- React renderer in src/, Electron main in electron/, preload in electron/preload.ts
- Path aliases: @/ for src/, @shared/ for shared/, @electron/ for electron/
- Tailwind configured with dark mode default
- shadcn/ui initialized with neutral base color
- Scripts: dev, build, dist:mac, dist:win, typecheck, lint
- electron-builder.yml configured for mac (dmg) and win (nsis), GitHub publish target
- System tray icon (placeholder PNG) toggles main window visibility
- Main window: 1200x800, minWidth 900, minHeight 600
- Empty React app showing "oman" centered, dark theme

Acceptance:
- `npm run dev` opens the app on Mac
- Tray icon appears, click toggles main window
- `npm run typecheck` and `npm run lint` pass
- No errors in dev console

---

## P2: SQLite and workspaces [DONE 2026-04-28]

Add better-sqlite3 with multi-workspace support.

Requirements:
- Workspaces stored at `~/Library/Application Support/oman/workspaces/{slug}.db` on Mac, `%APPDATA%/oman/workspaces/{slug}.db` on Windows
- Each workspace is its own SQLite file
- Schema (see below) with simple version-based migrations
- Service `electron/services/workspace-manager.ts`: list, create, switch, delete
- IPC handlers in `electron/ipc.ts`
- Top-left workspace switcher in UI: shows current workspace, click to switch or create new
- On first launch: auto-create workspace `personal`
- Settings table seeded: `transcription_mode=local`, `anthropic_api_key=null`, `drive_upload=false`
- Zustand store for current workspace; reload meetings on switch

Schema:
```sql
CREATE TABLE meetings (
  id TEXT PRIMARY KEY,
  title TEXT,
  started_at INTEGER,
  ended_at INTEGER,
  source TEXT,
  calendar_event_id TEXT,
  audio_path TEXT,
  transcript TEXT,
  speaker_timeline TEXT,
  participants TEXT,
  folder_id TEXT,
  drive_file_id TEXT,
  drive_uploaded_at INTEGER
);

CREATE TABLE folders (
  id TEXT PRIMARY KEY,
  name TEXT,
  parent_id TEXT
);

CREATE TABLE tags (
  id TEXT PRIMARY KEY,
  name TEXT
);

CREATE TABLE meeting_tags (
  meeting_id TEXT,
  tag_id TEXT,
  PRIMARY KEY(meeting_id, tag_id)
);

CREATE TABLE screenshots (
  id TEXT PRIMARY KEY,
  meeting_id TEXT,
  taken_at INTEGER,
  file_path TEXT,
  ocr_text TEXT
);

CREATE TABLE settings (
  key TEXT PRIMARY KEY,
  value TEXT
);

CREATE VIRTUAL TABLE meetings_fts USING fts5(
  title, transcript, content=meetings, content_rowid=rowid
);
```

Acceptance:
- App launches and creates `personal.db` automatically
- Workspace switcher works, switching loads different DB
- Creating a new workspace adds a new .db file
- All schema tables exist after first run

---

## P3a: Mac audio binary (standalone) [BLOCKED parked 2026-11-10, writing tool comes first]

Native Swift binary that captures system audio + microphone to chunked Opus files. Runs and verifies independently of Electron.

Requirements:
- Swift Package at `native/mac/AudioCapture/` builds CLI binary `oman-audio-mac`
- Output binary path: `native/mac/AudioCapture/.build/release/oman-audio-mac`
- Captures system audio via ScreenCaptureKit (SCStream + SCContentFilter for "all audio, no video")
- Captures microphone via AVAudioEngine
- Mixes system + mic into a single stereo Opus file (or two separate channels — Claude decides, log to DECISIONS.md)
- Encodes to .opus using libopus (install via `brew install opus opusfile`)
- If libopus integration is too painful, fallback to .wav and log in KNOWN_ISSUES.md as P3b-blocker
- Output: 30-second chunks named `{unix_timestamp}_{chunk_index}.opus` in `--output-dir`
- Reads JSON commands from stdin, one per line:
  - `{"cmd":"start","output_dir":"/abs/path"}` — begin recording
  - `{"cmd":"stop"}` — flush current chunk, write manifest, exit
- Writes `manifest.json` on stop with `{ chunks: [{filename, start_ms, end_ms, duration_ms}], started_at, stopped_at }`
- Handles SIGTERM by flushing current chunk and writing manifest before exit
- Logs to stderr; stdout reserved for status JSON: `{"status":"recording"}`, `{"status":"chunk_written","file":"..."}`, `{"status":"stopped"}`

Required Info.plist / entitlements (research and document):
- `NSMicrophoneUsageDescription` — "oman records meeting audio for transcription"
- ScreenCaptureKit needs Screen Recording permission granted via System Settings on first run
- TCC will prompt on first launch; binary must handle "denied" gracefully and exit with status code 2

Acceptance:
- Build: `cd native/mac/AudioCapture && swift build -c release` succeeds
- Run from terminal:
```
  mkdir -p /tmp/oman-test
  echo '{"cmd":"start","output_dir":"/tmp/oman-test"}' | ./.build/release/oman-audio-mac
  # talk for 60 seconds while playing music in another app
  # in another terminal: echo '{"cmd":"stop"}' > the binary's stdin (use a fifo or run interactively)
```
- Result: 2 chunks (`*.opus` files) + `manifest.json` in `/tmp/oman-test`
- Each chunk plays in QuickTime or `ffplay` and contains BOTH the user's voice AND the system audio (music)
- Total duration ≈ 60 seconds across all chunks
- Killing binary mid-recording with SIGTERM: chunk + manifest still present, last chunk shorter than 30s

Out of scope for P3a: Electron integration, IPC, UI, DB writes, ffmpeg merging.

---

## P3b: Electron integration of audio binary [TODO]

Wire the P3a binary into Electron with manual record button.

Requirements:
- `electron/services/audio-recorder.ts` spawns `oman-audio-mac` as child_process
- Detects binary path: `path.join(app.isPackaged ? process.resourcesPath : __dirname, '../../native/mac/AudioCapture/.build/release/oman-audio-mac')` — adjust for actual layout
- IPC channels: `recording:start` (creates meeting row, returns meeting_id), `recording:stop` (returns audio dir path), `recording:status`
- Audio output dir: `~/Library/Application Support/oman/audio/{workspace_slug}/{meeting_id}/`
- On `recording:start`: insert meetings row with `started_at = now`, generate UUID for `id`, source = "manual"
- Add `getDb()` export to workspace-manager.ts (handoff note from P2)
- Renderer:
  - Big record button on main view (red when recording, grey when idle)
  - Shows elapsed time during recording
  - Disables workspace switcher while recording (greyed out + tooltip)
- Zustand: `recording-store.ts` with `{ isRecording, meetingId, startedAt }`

Acceptance:
- Click Record. Talk + play music for 30s. Click Stop.
- Audio dir contains 1+ chunks + manifest.json
- DB row exists in current workspace's `meetings` table with started_at, ended_at, audio_path = chunk dir
- Workspace switcher visibly disabled during recording
- typecheck + lint pass
- No console errors

Out of scope: chunk merging, transcription, screen capture.

---

## P3c: Chunk merge + audio_path finalization [TODO]

Merge chunks into single file post-recording.

Requirements:
- After `recording:stop`, run `ffmpeg` to concatenate chunks in manifest order into `recording.opus` in the same dir
- Bundle ffmpeg binary in `resources/ffmpeg/mac/ffmpeg` (download arm64 static build from evermeet.cx, document source in DECISIONS.md)
- Update meetings row: `audio_path` = full path to `recording.opus`, `ended_at` = manifest.stopped_at
- Optional: delete chunks after successful merge (keep manifest.json for forensics)
- If merge fails: log error, keep chunks, set audio_path to chunk dir, log to KNOWN_ISSUES.md

Acceptance:
- After stopping a 60s recording, `recording.opus` exists, plays cleanly, duration ≈ 60s
- DB row's audio_path points at `recording.opus`
- Workspace dir contains: `recording.opus`, `manifest.json`, (optionally chunks deleted)

Out of scope: transcription (P5).

---

## P4: Meeting detection [TODO]

(spec TBD before starting)

---

## P5: Local Whisper transcription [TODO]

(spec TBD before starting)

---

## P6: Speaker tracking via AX tree (Mac) [TODO]

(spec TBD before starting)

---

## P7: Screen capture every 5 seconds [TODO]

(spec TBD before starting)

---

## P8: UI build (Granola-style two-pane) [TODO]

(spec TBD before starting)

---

## P9: Google integrations (OAuth, Calendar, Drive) [TODO]

(spec TBD before starting)

---

## P10: Cloud transcription option (Deepgram) [TODO]

(spec TBD before starting)

---

## P11: Windows port [TODO]

(spec TBD before starting)

---

## P12: Distribution (GitHub releases, auto-update, signing) [TODO]

(spec TBD before starting)
