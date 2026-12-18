# Known Issues

Active bugs, gotchas, and workarounds. Append entries with date.

---

## 2026-12-18 — Settings › Meetings › Recording scrolls

- Drawn off screen on the maintainer's Mac, the Recording part is 741 points tall, over the 620 points a page may take before it scrolls, so it scrolls. It fitted at 612 points in 0.4.18; While recording's four pictures and Stop when the call ends came since. Not changed yet

---

## 2026-12-18 — Calls in a browser whose windows can't be read (fixed in 0.4.28)

- The maintainer's browser, Ardia, lists no windows to Accessibility and calls its main and focused windows "Ardia", so OmanAI never found a call in it by a window's title. A call there was only ever recorded by hand, and such a recording, with no call found, didn't stop by itself
- Since 0.4.28 a call there is found from the extension's Meet page or a calendar event with a call link, else offered after the browser used the microphone for 15 seconds, as "Ardia call". Other Chromium browsers put the tab's title in the window's, which still works
- The extension is in only one of their Ardia profiles. A Meet call in another profile, or a Teams call on the web, is found only from the calendar, else offered after 15 seconds
- A browser that uses the microphone for something else for 15 seconds, such as a voice message in a web page, is offered as a call too. It is never recorded without a click
- Tried with fakes in tests only, not yet in a real call

---

## 2026-12-17 — A long meeting's transcript scrolled with a lag (fixed in 0.4.27)

- The maintainer found scrolling laggy in the transcript of a 20-minute Meet call: 101 turns and 36 screen pictures, a page about 9,300 points tall. The transcript lies on one white card, `meetingSheet()`, which was clipped to its rounded corners and cast a shadow from everything on it
- To clip it, AppKit put each text view and picture on the card in a layer of its own as tall as the card: 36 layers taller than 2,000 points, against 4 without the card, and the card's shadow was an 852 × 9,312 point layer with no path. With the shadow but no clip, 83 layers got a shadow of their own. Core Animation draws layers that clip to rounded corners, and shadows without a path, off screen first, in WindowServer, again in each frame of a scroll
- Fix: the card's shape alone casts the shadow, behind what lies on it, and nothing is clipped. What lies on each card keeps clear of its corners, so it looks the same. 4 tall layers and 3 shadows are left. Don't clip or shadow a view that holds a long list again
- How it was found: a temporary test on the maintainer's Mac scrolled a copy of the call's shape (with invented words) in a window off screen at 1,500 points a second, in 21 runs with one part of the page switched off at a time: the card, its clip, its shadow, text selection, pictures, hover, tooltips, menus, the chat panel. OmanAI's main thread did the same work in all of them (p50 about 2 ms a step, p90 about 6 ms); only a VStack in place of the LazyVStack made it much worse. In a release build, one run with the fix had no late steps, against 7 and 17 in two runs without it
- Not measured on screen: how busy the GPU and WindowServer are while it scrolls
- The Dictation page's list (HomeTranscripts.swift) and Recent (HomeRecent.swift) clip long content and cast a shadow over it too; not changed

---

## 2026-12-17 — The window showed no meetings after OmanAI started (0.4.18 to 0.4.25, fixed in 0.4.26)

- Since 0.4.18 the window reads off the main thread with `HomeViewModel.refresh()`, which reads the transcripts and Home's numbers but left the meetings list to `meetingsChanged()`, which only a change to the meetings starts. After OmanAI started, the Meetings page showed "0 meetings" and no folders, and Recent no meetings, until a meeting was recorded or changed. The maintainer saw it after updating to 0.4.25; their 6 meetings, turns and folder were in the database all along
- The tests missed it because they build the window's model with `reload()`, which reads the list too. `WindowReadingTests.theFirstReadListsTheMeetingsKept` now reads the way the window does. A test of what the window shows should read with `refresh()` as well
- Before 0.4.26, New Folder in the sidebar makes the list read them

---

## 2026-12-17 — Pictures drawn off screen show some controls as in an inactive window

- The temporary picture tests draw the window off screen in a borderless window that is never key. There, prominent buttons such as File N Suggested and switches that are on are grey, a selected sidebar row is a solid black bar, and glass isn't drawn. A thin vertical line also shows just outside each end of a meeting's Ask field, not yet looked for on screen. Look at these on screen before taking them for bugs

---

## 2026-12-17 — A test waiting for Home's read can be cut short by another test

- A `HomeViewModel` made without an `activity` center of its own listens on `NotificationCenter.default`, where every database in the tests running alongside says it changed. Such a notice starts a new read and cancels the one a test was waiting for, which then shows nothing: on GitHub's Mac, with all 1,116 tests starting at once, `homeCountsTheMeetingsAndReadsThemAgainWhenOneMoves` saw no top folder. `readingSettled()` now waits for the read that replaced it too

---

## 2026-12-17 — What a real six-person Meet call showed about names and pictures

Read from the call's notes on the maintainer's Mac (OmanAI 0.4.19 in a Chromium browser). The browser still ran extension 1.0.0: an extension loaded from a folder changes only when it is reloaded, and it never was after 0.4.16 brought 1.1.0.

- **Meet moved the call into its picture-in-picture window.** From minute 4 to minute 12, while the maintainer was mostly in another tab, the notes have no speech at all, and a picture from minute 4 shows the tab's placeholder: "Your Meet call is in another window". Meet opens that window by itself when the person switches tabs, and in newer Meet when a share starts; the tab then has no tiles to read, even while it is in front. Each return made Meet redraw every tile at once for 0.5 to 1.5 s, which reads as everyone speaking. Extension 1.2.0 hears who speaks from the call's sound streams while the tab is hidden, the call is in that window or the tab shows no tiles (DECISIONS.md, 2026-12-17); not yet seen working in a real call
- **Meet no longer marks the person's own tile** (`data-self-name`): their name came with `self: false`, and their "(Your presentation)" tile counted as a speaker
- **The tiles show speech about half a second after it is said**
- **The voice split placed few of the others' words** in a six-person call: most stayed "Others", and one voice took a name. Unchanged; the names now come from Meet word by word
- **A browser keeps the extension and the helper it started.** Besides extension 1.0.0, which says nothing about shares, it ran a helper from a deleted test build for a day, too old for share messages. So nothing was noted about shares: the call's window was pictured by its text, the people's tiles included, and the maintainer's own share never (while they shared, the pictures show Meet's own "You are presenting" page). A helper now ends once its file is replaced or deleted. On the maintainer's Mac, one reload of the extension after 0.4.25, from Terminal with the browser's own command line tool, brought 1.2.0 and ended that helper
- **An open Meet or Teams page holds back the extension's own reload.** Every such page, a Meet start page too, tells the extension each minute that it is open, so while one stays open an update waits for a browser restart or a reload by hand. A page opened before a reload keeps the old scripts, with no way to reach OmanAI, until it is reloaded itself
- **An extension loaded from a folder is in one browser profile only.** The maintainer's browser had it in one of its four profiles; a call in another profile gets no names until the extension is loaded there too
- **In Teams the extension still can't say that nobody shares,** so a Teams call's window is pictured whenever it shows 20 words or more, as without the extension

---

## 2026-12-17 — Reading a pasteboard promise off the main thread stalls every test

- `PasteboardSnapshotTests` weren't on the main actor, so reading text written as a promise (`writeTransientString`) asked AppKit to hand it over at once from a background thread. The log says "NSPasteboard: synchronous promise fulfillment requested from a background thread", and the whole test process stops for about 10 seconds: on GitHub's Mac, 80 dictation tests that wait up to 15 s failed in one run. The suite runs on the main actor now. The stall that failed 0.4.19's release check (below) was most likely the same
- When tests that wait fail in a bunch, look for that line in the log first

---

## 2026-12-17 — A release's tests can fail on a stalled GitHub Mac

- 0.4.19's release check failed once in three `ClipboardRouteTests` (`eventually { app.pastes == 1 }`), then passed when run again with no change. The test process had stalled for about 7 seconds: dozens of tests that take milliseconds took 9.4 s, so a wait limited to 5 s ran out before the paste began. The limit is 15 s now; it only has to not run out
- Twice before that, GitHub had no macOS arm64 runner for the check job, which is cancelled after 15 minutes with nothing built. Running the failed jobs again (`gh api -X POST repos/romanbitca/oman-ai/actions/runs/<id>/rerun-failed-jobs`) is the fix for both

---

## 2026-12-17 — Home with dictation and meetings (W30 step 1): what the Mac check found

Drawn off screen on the maintainer's Mac (macOS 27.3) with invented data, at 900 and 700 points, light and dark.

- **A test that waits for the window's toolbar must let the main actor run.** The toolbar follows the page from a task on the main actor; `RunLoop.main.run(until:)` inside a main-actor test spins without running it, so the toolbar never changed. Wait with `try await Task.sleep(for:)` instead
- **The stretch's dates and a tile's date can read differently** on an English Mac whose region writes the day first: the title said "December 14 – 20" while the Streak tile said "since 13 Dec". The interval comes from Foundation's interval format, the tile's date from a plain date format, and the two follow different patterns for such a region. Not changed: both are the system's own formats
- **A chart's note covers the chart beside the pointer:** the line's note hides a few days of the line, and the year map's note about 18 squares. As before step 1
- **At 700 points some words take shorter forms** chosen in the code: "a minute" without "words", "Apps" for Where You Dictate, the next call without its app. Nothing ends in "…" at 900

---

## 2026-12-17 — Parakeet's word times leave no gap between words

- Parakeet Ultra, through FluidAudio, times each word to start where the one before it ended, so two words' times show no gap even across a pause. In a 44-second take spoken by macOS's `say`, read on the maintainer's Mac, the pause after a sentence lay inside the last word's time ("Thursday." 4.88 to 5.60 s, silent from about 5.5 s) or the next word's ("I" 1.28 to 1.44 s, silent around 1.37 s). A rule on gaps between word times never finds a pause, so `Rereading` looks for it in the sound (DECISIONS.md, 2026-12-17)
- The last seconds of a reading can still move: the same take read to 20 s and read whole agreed on every word up to about 4.5 s before the shorter reading's end, then its word times moved by up to 0.24 s
- A titled SwiftUI `Section("…")` takes no `footer:`; a section with a footer takes its title as `header:`. OmanUI doesn't build on Linux, so a cloud session can't catch it

---

## 2026-12-17 — Trying 0.4.16 in the real app on the maintainer's Mac: what was found

Tried on the maintainer's Mac (macOS 27.3) at their request while they were away, in the installed app, updated from 0.4.10 to 0.4.15 and then to 0.4.16 through its own updater, which worked both times. With invented content: a recorded two-person meeting; selecting and deleting turns with real clicks (Shift-click selects a range, ⌘⌫ asks "Delete 3 turns?", Cancel and Delete work, the turns left keep their times and talk time is counted again); renaming both speakers and the meeting; a question to the meeting chat (Haiku 5.5: a right answer whose times jump to their turns); the Ask bar's microphone turning red and back. A solo Zoom call: the call line offered Record, showed "Recording 00:01" with Stop, hid itself, and after the call said "Transcript ready" with Copy; the window's toolbar showed Stop with the time. Export Data listed what it would save (Settings, 2 styles, 1 action, 276 dictations, 5 meetings in 1 folder, 1 chat, 3 screen pictures unticked, spending) and wrote a backup that Import Data opened again, saying 0 new for each, and was cancelled.

Found and fixed in 0.4.17 (DECISIONS.md, 2026-12-17): Zoom's home window in screen pictures, the recording's time hidden behind the notch, and More drawn empty.

Found and not fixed:
- **macOS 27 kept the meeting item hidden behind "«"** for the rest of the session once Zoom's item had pushed it there, also after Zoom quit, with room beside the notch that looked free. A probe's items of 27 and 35 points were hidden too, so macOS decides by more than width. 0.4.17 moves a recording's time to OmanAI's icon then; the next call's time stays behind "«", where a click on it shows it. Whether the item shows is read from Accessibility, matched by middle and width; that a shown meeting item is matched was reasoned from OmanAI's icon (listed at 1168 to 1192 points) and a probe's button frames, as macOS kept the item hidden while this was tried
- **Zoom's own controls count toward the 20 words** that make a look at a call app's window worth keeping. The meeting window of the solo call read 25 words (Audio, Video, Participants, Chat, React, Share, Host tools, More and End, with "Upgrade to Pro" and "Not hearing anything? Turn up volume") and was kept with nothing shared. More people add their names, so Zoom calls will keep a few pictures of faces. A fix could leave the window's top and bottom bars out of the count; it needs a call in which someone shares, to tune
- **Some controls have no name for Accessibility:** the meeting list's rows, Select, Stop, the turns' circles, and the call line's buttons, which SwiftUI labels yet System Events lists as "button" without a name. Not checked with VoiceOver
- **Open Meetings, chosen through Accessibility** in the meeting item's menu, opens OmanAI's window behind the app in front. A real click on the menu wasn't tried, so this may only be how Accessibility actions activate apps
- **The first click on OmanAI's window while another app is in front only brings it forward,** as macOS does for most windows, so a turn takes a second click
- **A browser keeps the helper it started.** Ardia was still talking to an omanai-chrome started hours before from a test build in a temporary folder, though every browser's manifest names /Applications/OmanAI.app. Reloading the extension, or restarting the browser, starts the installed one

Gotchas for driving the app:
- `Text(Image(systemName:))` in a menu's label drew nothing on macOS 27 in an app built with the macOS 26.5 SDK. A character such as "⋯" draws
- A click posted with `CGEvent` and `.maskShift` from the HID state left Shift down for every later event, so plain clicks extended the selection. Post a Shift-up `flagsChanged` after it
- Zoom stopped answering Accessibility for minutes after a query of its meeting window's `entire contents`, and System Events was relaunched. Clicks at points first checked with an Accessibility hit test still worked
- On macOS 27 a status item is no window of its app in `CGWindowListCopyWindowInfo`. Its button's `window.frame` says where the menu bar placed it, but not whether it shows: a hidden item's frame may lie right of the notch, where "«" is drawn, or off every screen at y −33. The app's `AXExtrasMenuBar` lists only the items macOS shows, and has no value when it shows none. The menu bar adds 8 points on each side of the button's intrinsic width, and keeps an item's right edge when its width changes
- When Zoom's meeting window is minimized or the call has ended, `CGWindowListCopyWindowInfo` lists Zoom's home window, "Zoom Workplace", as its largest on screen

---

## 2026-12-16 — The rest of the meetings build, Teams on the web first: what has been tried

Tried on the maintainer's Mac (macOS 27.3) with `swift test`: 1,035 tests pass, among them renaming a speaker, the people invited in sync, chat and Claude Code, the share log and its pictures, dictations in iCloud, screen pictures in the backup file, the Ask bar's microphone with a made-up dictation, the iPhone's Meetings list and Teams' window titles. The browser extension's 13 tests pass, and teams.js ran in a made-up Teams page under jsdom: names from a name tag, a label and plain text, and the person's own share with its pictures. The live meeting-chat test passed, 8 answers of 8. The Mac and iPhone apps build, with the iPhone's controls extension inside. A meeting page with a renamed speaker, and the chat's Ask bar with the microphone idle and listening, were drawn off screen, light and dark, and look as intended.

Not yet tried:
- Teams on the web in a real call. Who speaks and the names rely on what other open-source projects found in Teams' page: a ring with `data-tid="voice-level-stream-outline"` and a `participant-info-nametag`. Teams may differ for some accounts, or change. With `localStorage.omanaiDebug = "1"` on the Teams page, the console shows what the extension finds. Labels that say someone else "is presenting" in Teams are a guess; without one, the others' slides are kept by their text, as before
- Google Meet's presentation labels, and pictures of the person's own shared window or tab, in a real call. A shared tab in the background may give no picture until it is shown; the extension then tries ImageCapture for 3 seconds
- After OmanAI updates the extension's folder, the browser keeps running the old extension until it is reloaded on the Extensions page or the browser restarts
- The rename dialog, and the underline under the pointer on a speaker's name: neither draws off screen
- The Ask bar's microphone while a dictation from the shortcut also runs
- Screen pictures imported from a backup and older than Keep pictures are deleted at the next clean-up, as pictures taken then would be
- A backup with screen pictures is built in memory, as Base64, so hundreds of megabytes of pictures need that much memory while it is written or read
- The iPhone's Dictate control, Open OmanAI and the writing actions in Shortcuts on a phone: only the simulator build was made
- Dictations and the people invited in iCloud: release builds still aren't signed for iCloud (see docs/ICLOUD.md), so they sync only in a build signed for OmanAI's container
- Teams' desktop app still gives no names; that needs a test call with a second person

---

## 2026-12-16 — Deleting several turns, and Record apart from Settings: what has been tried

Tried on the maintainer's Mac (macOS 27) with `swift test`: selecting with Shift and with a search on, deleting turns with the screen pictures under them, a transcript changed meanwhile, the question's wording, picture rows and files deleted, and the toolbar's order with the space. The meeting page was drawn off screen with an invented call, light and dark, as it is, while selecting and after a delete: the circles, the tinted rows, the count with Delete and Done, and the turns left keeping their times show as intended. The Mac and iPhone apps build.

Not yet tried:
- Record and Settings on macOS 26, and on screen in the tabs layout or in light. On macOS 27.3, in the sidebar layout and dark, the space gives them two pieces of glass (seen on screen, below). No glass draws off screen
- Clicks on screen while selecting: on a turn's words, on a picture, Shift-click, ⌘⌫ and Esc, and the question in the real app

A gotcha for temporary drawing tests: with the macOS 27 SDK, `RunLoop.main.run(until:)` doesn't compile inside an async function. Call it from a plain function.

Later on 16 Dec, for 0.4.15, a temporary test showed the real window on the maintainer's Mac (macOS 27.3) with an invented meeting, to take its pictures and click in it with events made in the test. At first the screen was locked and the display asleep. Once it was unlocked, a picture of the window in the sidebar layout, dark, showed Record and Settings as two pieces of glass 8 points apart. The clicks never ran: the test process ended early each time. What the runs taught:
- `screencapture -l` writes nothing while the screen is locked ("could not create image from window"), even with Screen Recording allowed. The window can still draw itself, without glass
- A block that stands in for a getter such as `hasKeyAppearance` must take only `self`. With a second parameter it retains whatever that register holds, and the test crashed in `swift_unknownObjectRetain`. The window was an `NSKVONotifying_NSWindow`, so swapping its class isn't safe either; replace the method on its class
- Searching the window through Accessibility from inside the test found the turns' words, the title, Copy Transcript, More, the model menu, Settings and the sidebar button, but not Select, the search field, Record or the sidebar's rows
- The test process ended with exit(0), no crash report and no test summary, soon after macOS started text input for the test's window: once about 35 ms after a click on a turn's words, and twice just after a window was shown and made key. The stack at exit shows `exit` called from `swift_task_asyncMainDrainQueue`: `swift test` runs tests from an async main whose `CFRunLoopRun` ends the process when the main run loop is stopped, and something outside OmanKit stopped it (nothing in OmanKit or its packages calls `CFRunLoopStop` or `NSApp.stop`). A test running as a main-actor job can't keep that loop out, because run loops nested in it don't run main-queue work, so it has to hand time back. The app runs in `NSApplication`'s own loop, which carries on after such a stop, so this is about the test, not the app
- The next try runs the looks and clicks from `CFRunLoopPerformBlock` instead: run loops nested in a block do run main-queue work, and a stop only ends one of them early. It builds; it hasn't run yet

---

## 2026-12-16 — The next meeting in the menu bar: what has been tried

Tried with `swift test`: the item's words (in 25 min, at 16:00, Now, No meetings), today's calls up to midnight, a long name cut at 120 points, the symbol alone until the calendar is read, Off, a recording's time, the menu's rows, and the choice kept in Settings. The Mac and iPhone apps build.

Not yet tried, as nothing was shown on screen: the item beside the wave and its width, the red capsule while recording, the menu with real calls, joining a call from it, Record and Stop from it, the minute ticks, the read after the Mac wakes, and VoiceOver. On macOS 14.0 to 14.3 a call's times sit on the same line as its name, since menu subtitles need 14.4; not seen there either. A full menu bar, most of all on a MacBook with a notch, hides the items that don't fit, and a long name makes that likelier; Time Only is the short choice.

---

## 2026-12-16 — Echo removal and the Firefox extension: what has been tried

Tried with `swift test` only: the echo of a sentence heard a little late and written slightly differently is left out, while two shared words and the same words at another time stay; the Firefox manifest and its folder. Not yet tried: a call on the Mac's speakers, the Firefox extension in Firefox, and the newly added browsers in a call.

---

## 2026-12-16 — The Chrome extension for names from Google Meet: what has been tried

Tried with `swift test` and `node --test mac/ChromeExtension/speaking.test.js`: matching names to voices, the helper's messages and files, the manifests for each browser and the extension's id from its key. The built helper answered a hello and kept a stretch, run with a scratch home folder. The app builds.

Tried on the maintainer's screen the same day, with a build signed like a release and their data put back after: loaded by hand in Ardia (Settings › Extensions › Load Unpacked), the extension reached the helper at once, and during a real Meet call it reported both people by name with who spoke when. The recording's Speaker 1 became "Olga Nistreanu" in the transcript and talk time. Found:
- Ardia, Dia and Chromium weren't call browsers, so no call was noticed, the line didn't offer to record and no screen pictures were taken (they need the noticed call's window). Fixed on the branch by adding them; not yet tried in a call
- The maintainer's own tile wasn't marked as theirs (no `data-self-name` on it), so their stretches went in as someone else's. Matching was still right, since their voice isn't in the call's sound
- The other person's words were also under You: the Mac's microphone heard the call from the speakers. Known: the spec leaves out echo removal and expects headphones

Before that, not yet tried: loading the extension in a browser (Google Chrome no longer loads an extension from the command line, so even a headless check needs Chromium or Chrome for Testing), and a real Meet call. Whether a tile's speaking indicator changes often enough to be seen, and whether the names are read from the right text, are guesses about Meet's page until then; `localStorage.omanaiDebug = "1"` on the Meet page shows what it finds. Arc, Dia and Ardia reading their manifest folder hasn't been checked either.

---

## 2026-12-16 — Calendar names: what has been tried

- **A real sign-in works.** Tried on the maintainer's Mac at their yes, with a build signed like a release and their own data copied first and put back after. macOS opened Google's page in a Safari window rather than a sheet, and Google took the return to the app (`com.googleusercontent.apps.…:/oauth2redirect`), after its unverified-app warning. About 30 seconds later Settings showed the account and its calendar, and Coming Up listed the next day's three Google Meet calls from it
- **Not tried yet:** naming a real recording after its event and keeping its guests, choosing among several calendars, and Sign Out
- **The Google project is unverified:** everyone sees "Google hasn't verified this app" and goes on through Advanced, and at most 100 accounts can ever sign in
- **The people invited aren't in iCloud sync, the Claude Code helper or the chat's prompt yet.** They are in the export file and a backup
- **A name found in the call's window after the recording started** is checked against the calendar only when the recording stops
- **Through Accessibility, a button in a Settings row takes the row's name.** Sign In with Google… reads as "Google Calendar", as Remove, Sync Now, Export… and the other buttons in Settings rows do. Not checked with VoiceOver

---

## 2026-12-16 — The writing and dictation settings on the iPhone and in iCloud: what has been tried

Tried with `swift test`: the six new settings written as fields, read back on another device and applied, and the tidy picked per app left out. The Mac and iPhone apps build.

Not yet tried:
- The iPhone's Settings on screen: the Tidy section, Automatic listens for, and the switch on the Your Words page.
- Two devices on one iCloud account. A Mac on an older version keeps its own value for these six, and never sends them.
- Words and their notes sync as two fields, so a word deleted on one device while another learns a spelling for it can leave a spelling without its word, which still corrects what a model writes.

---

## 2026-12-16 — Screen pictures on the meeting page and in the export: what has been tried

Tried with `swift test`: which turn each picture goes with, the export's quotes, and a file rewritten when a picture's text arrives later. The Mac and iPhone apps build.

Not yet tried: the small pictures and their popover on screen, and how a turn with many pictures looks.

---

## 2026-12-16 — An old Xcode build of FluidAudio lacks the speaker split

- A Debug build in a DerivedData folder that had built FluidAudio before its Diarizer trait was turned on failed with "cannot find 'OfflineDiarizerManager' in scope": Xcode kept its old FluidAudio build when Package.swift added the trait. `xcodebuild … clean build` fixed it. `swift test` isn't affected, nor `mac/scripts/release.sh`, which starts from an empty folder

---

## 2026-12-16 — The one-line call window: what has been checked

- Checked off screen: the height of every state, the widths against the design board measured in a browser (363, 261 and 274 points for a call starting, recording and Transcript ready, against the board's 362.9, 259.5 and 273.3), a long name cut short, and the timings in tests
- Checked on the maintainer's screen with a solo Zoom call, in light mode at the bottom right, with a build signed like a release and their own data put back after: the line offered to record "Zoom call" (240 points wide with that short name); Record turned it into the time with the level bars and Stop, gone after 6 seconds; Transcript ready with Copy and × came about 30 seconds after the call ended, and a click on its words opened the meeting. The window took each new width in place, 12 points from the screen's edges, and the capsule's ends are clean
- Not tried yet: dark mode, the line under the menu bar, the line for a failed recording, and Copy, which would have put text on the maintainer's clipboard
- Drawn off screen, what sits inside glass comes out in the wrong colours. With `cacheDisplay` and no window server, shapes and symbols inside `glassEffect` came out white and an orange symbol black, while text came out black, in light and dark mode alike. `ImageRenderer` drew nothing inside glass at all. A 0.5-point stroke around a capsule also came out with a short upright bar beyond each end, which a 2-point stroke showed as a block, though no shape has one; on screen the ends are clean. Such pictures show sizes and spacing only; check colours and edges on screen. The panel's light theme shows dark text and symbols on regular glass on screen

---

## 2026-12-16 — Screen pictures (W25, second part): what has been tried

Tried on the Mac with `swift test`: which looks are kept, the keeping times, the call window chosen in Chrome, Safari and Zoom, pictures saved and their files deleted when old with their text kept, a recording that keeps two of four looks, pictures off and Screen Recording missing, the chat prompt's screen section, and screen text in the sync record (16 new tests). The meeting chat's live test passes 6 of 6 on Haiku with the new prompt. The Mac and iPhone apps build.

Not yet tried:
- A real call with slides: Vision's speed every 2 seconds, and whether the 20-word floor skips a gallery with live captions on (captions could be kept as slides).
- The Settings section, the Allow… button and the marks with their popovers on screen.
- A Meet call in a tab that isn't the window's front tab: its window title isn't the meeting's, so no pictures are taken.

---

## 2026-12-16 — Speaker 1, 2, 3 (W26, second part): what has been tried

Tried on the Mac with `swift test`: words given to voices by overlap and by nearness, numbering by first speech, a failed split leaving "Others", and a recording written with three turns of two speakers (7 new tests). The meeting chat's live test passes 6 of 6 on Haiku with the new prompt.

Not yet tried:
- The real speaker split on a real call: its model download, its speed on an hour of sound, and how often it gives a turn to the wrong voice (FluidAudio reports about a tenth of talk time on its meeting test set).
- FluidAudio skips some of its own steps on macOS versions where Apple's BNNS crashes; what that does to the split there.

---

## 2026-12-16 — Meetings in iCloud sync (W24, third part): what has been tried

Tried on the Mac with `swift test`: a meeting, folder and chat written to a record and read back, a 2,000-turn transcript packed under 200 KB, chats merged by message, and which changes are noted to send (5 new tests).

Not yet tried:
- Two real devices on one iCloud account: no test reaches CloudKit. The records follow the templates' code path, which works.
- A meeting longer than about 10 hours could pass CloudKit's 1 MB a record; it would then stay on its Mac with "Something is too large for iCloud".
- Two Macs that both export transcripts into the same Google Drive folder each write the same file, which Drive may keep twice.

---

## 2026-12-16 — PR 42 (steps 3 to 7 of the meetings build) tested on the maintainer's Mac

Tested with a build signed like a release, on the maintainer's own data, copied first and put back after, through Accessibility only.

Worked:
- The chat: an answer streams with Stop, a time in brackets links to its turn, New Chat, the history newest first, opening an earlier chat, Delete This Chat, Hide Chat and Show Chat, Stop keeping what was written, the model menu on Haiku and Sonnet, and the cost on the Spending page as Meeting chat. Talk time shows on the meeting page
- Export Data… with its counts, the save panel and the file, without the API key. Import Data… of the same file renamed .json, with what is new ticked, and the meeting and chat it added
- Transcript export: All Meetings wrote one file per meeting and the ledger; a meeting moved into a folder and then renamed took its file along, and the old ones were removed
- The Claude Code helper, driven with JSON-RPC lines: initialize, the tool list, each of the four tools with folder and date filters, on a copy and on the real database, and the error while the switch is off

Found and fixed on `claude/project-thread-lmnw4j`:
- Import Data… greyed out the .omanai files Export Data… writes. The panel allowed a type for the extension said to conform to JSON, while the Mac gives a file whose extension no app declares a type that is only data
- With a chat longer than its box, the end of an answer was out of sight once it was written: its Copy button came after the last scroll
- The chat model chosen in Settings › Meetings didn't show in the open meeting's chat until the meeting was opened again. While Settings was open, a model chosen in the chat was put back by the next change in Settings
- The helper read a day such as 16-12-2026 as the year 16 and 2026-02-30 as 2 March, so a wrong filter answered with every meeting
- The setup line used Claude Code's default scope, which keeps the helper for the folder the line is run in
- Copy beside the setup line kept saying Copied

Not tried:
- Clicking a time in an answer to jump to its turn: Accessibility gives the link no action, and a real click would take the maintainer's mouse
- The Copy buttons, which would have put text on the maintainer's clipboard, and adding the helper with `claude mcp add`
- The scrolling and Copied fixes on screen

Seen, not changed:
- Times an answer writes without brackets aren't links; the prompt asks for brackets
- Delete This Chat asks nothing first
- Export Data… shows meetings as "3 in 1 folder" when only one of the three is in that folder
- Choosing Chosen Folders leaves the files already written for the other meetings, as deleting a meeting does
- Fixed 2026-12-17 (W29): Settings kept its own copy of the settings and saved it whole, so a choice made elsewhere while Settings was open, such as the model or language in the dictation pill or how many dictations are kept on the Dictations page, was put back by the next change in Settings. Every part now changes one shared copy a field at a time

---

## 2026-12-16 — 0.4.10 tested on the maintainer's Mac: what was found

Tested by hand on the installed 0.4.10 (macOS 27), with real clicks, a recording from Record, and a solo Zoom call.

Found and fixed on `claude/project-thread-lmnw4j`:
- The sidebar took no click and highlighted no row, so a meeting couldn't be reached once the window showed an empty folder. Its rows were tagged with optionals while the list chose plain items. A test selects rows in the real sidebar.
- The toolbar's Stop, while recording, was white on white: macOS draws a prominent button in the toolbar as glass and drops its red. Stop is now drawn by hand. Not yet seen on screen, since recording needs the signed build.
- The "…" button on a meeting's page was a thin pill beside Copy Transcript.
- A meeting's row in the list couldn't be opened by VoiceOver or Accessibility.
- Settings › Key & Permissions had no row for System Audio Recording, and Microphone said it was only for dictation.

Worked: the Dictations page, the Tabs layout and switching back, a meeting's page with Copy and the folder menu, Record from the toolbar with both sides' levels, the call's sound through the process tap (a `say` voice came out as Others), the transcript a few seconds after Stop, the call window for Zoom at the bottom right, Record from it, and the recording stopping on its own once the Zoom call ended.

Seen, not changed:
- A window behind another app takes its first click to come forward, so a click on a sidebar row then does nothing; that is how macOS treats a window in the background.
- With the Mac's speakers, the mic hears the call too. In the Zoom test the call's sound wasn't in the tap (only Zoom's own sound is), so it came out as You.

---

## 2026-12-15 — Backup file (W24, second part): what has been tried

Tried, in a Linux container with Swift 6.2: a file with every part and no API key, counting what is new, importing into an empty database and again into the same one (nothing doubled), only the ticked parts, chats whose meeting isn't there skipped, and other or newer files refused. All 4 tests pass.

Not yet tried:
- The Data section, both sheets, and the open and save panels, which were written without compiling SwiftUI.
- Imported styles, actions and settings reaching iCloud: they go through the same stores as an edit, so they should.
- Imported settings that act on the Mac, such as Open at login or the theme, may only take effect once OmanAI restarts. The export folder chosen on the other Mac comes along too.
- A big file: it is read whole into memory, and meetings are matched row by row.

---

## 2026-12-15 — Talk time (W26): what has been tried

Tried, in a Linux container with Swift 6.2: the sums and shares, and the export line. Not yet tried: the Talk time row on the meeting page, which was written without compiling SwiftUI. Until speakers are split, the call's sound is one side, "Others".

---

## 2026-12-15 — Claude Code access (W25): what has been tried

Tried, in a Linux container with Swift 6.2: initialize, notifications, tools/list, unknown methods and broken JSON; each tool on a database on disk opened read-only; the switch off; a write refused by the read-only database. All 4 tests pass. The helper also ran end to end there, reading messages from a pipe.

Not yet tried:
- The XcodeGen changes: the `omanai-mcp` tool target and its copy into Contents/MacOS were written without running xcodegen. Then that the release's export signs the helper and notarization accepts it.
- With Claude Code itself, and while OmanAI writes the database at the same moment.

---

## 2026-12-15 — Meeting export to a folder (W24): what has been tried

Tried, in a Linux container with Swift 6.2: the file's name and text, meetings written once, subfolders, Chosen Folders, a rename and a move moving the file, a deleted meeting leaving it, a file changed by hand left alone, two meetings with one name, and a missing folder. All 8 tests pass.

Not yet tried:
- The Settings section and its folder chooser on a Mac, and the runs from MeetingsController and the window, which weren't compiled.
- Google Drive for desktop's folder: that Drive uploads files written there, and how its folder behaves while Drive starts.

---

## 2026-12-15 — Chat per meeting (W23): what has been tried

Tried, in a Linux container with Swift 6.2 (no AppKit or SwiftUI there):
- The storage tests, with the new chats table: a chat in order, named by its first question, listed newest first per meeting, an answer saved twice, and messages deleted with their chat and with their meeting. All 69 storage tests pass.
- What a question sends: the transcript in the system prompt with a 5-minute cache mark, the chat so far as turns, a stopped question left out, Sonnet when chosen, and the times found in an answer with the turn each points to.
- `MeetingChatModel` compiles there.

Not yet tried:
- Building the app and the rest of the tests on a Mac: the chat panel, the window's changes, `ClaudeClient`'s chat, and the chat tests in OmanUITests were written without a compiler.
- The panel on screen, light and dark: its height as it grows, the links in an answer, the lit turn and the scroll to it, the history menu, and Return in the Ask bar.
- A real question to Claude: whether Haiku keeps to the transcript and cites the times as asked, and what a question about an hour-long meeting costs. A live test belongs in LiveWritingTests.
- Whether the 5-minute cache is written for a short meeting. Haiku caches nothing under its minimum prompt length, which only makes the next question cost the same as the first.

---

## 2026-12-15 — The sidebar measures 192 points on macOS 26

The Release run for 0.4.9 stopped in its tests on GitHub's macOS 26 machines: in a window made and never shown, the sidebar's own view measured 192 points, not 200, while the page kept its width. On the maintainer's Mac (macOS 27) it measures 200. The test now checks the window's and the page's widths instead. Not seen on screen on macOS 26: whether the 8 points show as a gap or are the sidebar's inset.

---

## 2026-12-15 — Meeting recording (W22): what has been tried

Tried:
- Unit tests with fakes for the recorder, the call watcher and the transcriber: a call offered, recorded and written; Record Right Away stopping with the call; a call that comes back within the 30-second wait; Do Nothing; a name found after the recording started; a transcript that fails, keeps its sound and works on Try Again; meetings left by a quit; live text; a recording that can't start; a Mac older than 14.4. In the window: folders, search in names, apps and words, the three copy formats and a turn's Copy, renaming and deleting with the sound, Record from the window opening the recording, and Record in the toolbar. Storage: the tables, the order, search with % and _, folders, and turns deleted with their meeting. Sound files: the WAV header, the repair after a crash, silence lining up a side, and live text's cut.
- On the maintainer's Mac (macOS 27), off screen: all 849 tests pass, and the Mac and iPhone apps build. The new code added no warnings.

Not yet tried:
- Any of it with a real call. That Core Audio lists Chrome's helper processes as using the microphone during a Meet call, and that the process tap hears the call, is taken from Apple's documentation for macOS 14.4 (process objects, `CATapDescription`), not run.
- The System Audio Recording question: when macOS asks it, and what happens after a refusal. The tap should fail to start and the recording page should say the call's sound isn't being recorded.
- The window titles of Meet and Teams in Chrome, Arc, Edge and Safari: the patterns are what those pages are known to show, not read from a real window. Firefox and Safari may name the window differently.
- How long Parakeet takes to write an hour of talk. FluidAudio reads a file longer than 30 seconds from disk in pieces, so memory should stay small; not measured.
- The call window, the red menu bar clock, the Meetings page and Settings › Meetings on screen, light and dark; the call window on a second display and over a full-screen call.
- Live text during a call: its CPU use, and how its turns read.
- Teams' own app may use the microphone outside calls, for example in a preview before joining, which counts as a call.

Known limits:
- The call's side records the whole call app, so its own sounds (a Slack notification during a Slack call, another tab playing in the browser during a Meet call) are in it.
- Reading a browser's window titles runs on the main thread, with a 0.25-second limit per app, only while a browser uses the microphone.

---

## 2026-12-15 — The window redesign (W21): what has been tried

Tried:
- Unit tests: the Dictations page lists every matching transcript, a page starts without a search, and the layout is saved, defaults to Sidebar and is read while the window is open.
- The real window, placed off every display and drawn with `cacheDisplay`, light and dark, in both layouts and switched live both ways. The sidebar reaches under the traffic lights, the period control is centred in the toolbar on Home and leaves on Dictations, the pages start clear of the toolbar, and Copy shows "Copied" in the row without moving any row.
- Found that way: the split view gave the sidebar its minimum, 170 points, so the page was 30 points wider than in Tabs. The sidebar is now placed at 200 once the window is sized, and the split view no longer remembers a dragged width, so the page is 780 points wide in both layouts. A unit test checks it.

Not yet tried:
- Any of it on screen. Drawn off screen, the sidebar's rows and the selected toolbar segment's title don't draw, so the sidebar's highlight and whether the selected segment's title reads can only be checked there. The window was never key off screen.
- The Settings pictures inside the real Settings window; drawn alone, both pictures show and the ring is on the chosen one.
- The toolbar's controls on macOS 26, where they should be glass, and on macOS 14.

---

## 2026-12-15 — The window shows the last few transcripts: what has been tried

The maintainer reported that the window lagged with 229 transcripts kept. Every row was laid out at once, in a plain stack inside the page's scroll view.

Tried:
- Unit tests: the first 5 are drawn, Show More adds 5 at a time, a search looks through all and starts again from 5, reopening the window starts again, a count chosen in Settings is picked up while the window is open, and settings from an older version or with an odd count fall back to 5.

Not yet tried:
- The window with 229 transcripts on screen, to feel that the lag is gone, and the Show More button and the new Settings row on screen.

---

## 2026-12-15 — OmanAI in the Shortcuts app: what has been tried, and what hasn't

Tried:
- 7 tests with fakes for the runner: Proofread with a style, the spellings, the key and the icon; Apple's model without a key; Rewrite with an instruction; Run Action and Explain; unknown styles and actions and empty text; a failure going back with the icon's mark; Dictate handing the words back, with its own model and language, and Cancel; the last transcript from the store.
- The app builds, and the metadata Xcode extracts lists the six actions, the Style and Action choices and both model lists.

Not yet tried:
- Running any of the actions from the Shortcuts app. Whether macOS starts OmanAI in the background for an action when it isn't running, and how long the action waits for it (up to two seconds here), is untested.
- Whether a running shortcut keeps the pill's ✓ and × clickable, and Esc working, while Shortcuts is in front.
- The style and action lists in Shortcuts' editor.

Known limits:
- The iPhone half of the plan is not built; see DECISIONS.md.

---

## 2026-12-15 — Words that learn: what has been tried, and what hasn't

Tried:
- 17 tests with fakes for the field and the dictionary: what counts as a fix and what doesn't, finding the words in the field, learning and Undo, a pasted list, older settings, the offer when the field loses the cursor, at the minute and after the next take, Cancel, Without asking with Undo, two fixes in one offer, Off and an unreadable field, a known word, and the spellings going with a tidy. One more test for what Claude and Apple's model are told.
- Live on Haiku at Fast: Proofread, Tidy and Rewrite each keeping Toni, Priyah, kubectl or OmanAI, asked six times: 18 answers, none failed. The first wording, "keep them exactly as written here", let one tidy leave "omanAI" as dictated; the wording now says to write them as given wherever they are, in whatever case.
- macOS's spelling dictionary, run once: venue, their, fine, review and tony are known words; kubectl, toni, omanai and priya are not.

Not yet tried:
- Watching a real field: reading it through Accessibility, whether the cursor check notices leaving it in every app, and how often apps refuse the read. Nothing was run on screen.
- Apps that change the text around a paste themselves, such as Notes turning a line into a list or Mail adding a signature, may stop a fix from being found.
- What VoiceOver says for the offer.

Known limits:
- Fixes in Slack and other Electron apps aren't seen.
- A fix made after the field has lost the cursor, or after the minute, is not offered.

---

## 2026-12-15 — The language beside the model: what has been tried, and what hasn't

Tried:
- 21 tests with fakes: the chip's words, Automatic naming the language heard, the list's order, no chip with one language and one model, switching the language mid-take with the words kept, Apple's greyed language, the limit on Automatic, a key's own model and language, tap and hold on a key and on its keys alone, a switch in a key's take not kept, keys in Settings, saving, Write it in, Write it in with no model, hearing again in place and after Return, the minute, nothing kept with one model, and a model that fails.
- Hearing a kept take again on the real models downloaded on this Mac, from a sentence spoken by `say`: Apple, Parakeet Unified, Nemotron Unified and Parakeet Ultra each wrote it back word for word, in under a second once the model was ready (about 25 seconds the first time a model is prepared from a new folder).
- Write it in on Haiku at Fast: three cases, Romanian into English, English kept, and Romanian into English in a lower-case style, asked 6 times: 18 answers, none failed. With the other tidy cases, 72 answers over three runs, one failed a check.

Not yet tried:
- Whisper's limited Automatic: no Whisper model is downloaded here, so the detection among the person's languages has only a test that runs once one is (`OMAN_LIVE_SPEECH=1 OMAN_LIVE_ONLY=hearAgain`).
- Write it in on Apple's model.
- Anything on screen: the chip with the language, the capsules, Other…, the greyed language, Hear again and its menu, the menu bar item, and the new Settings rows. Whether a SwiftUI menu opens properly from the pill, a panel that never takes the keyboard, is the first thing to check.
- Taking the words back in real apps, as for As said: Electron apps and some browsers may only copy.
- What VoiceOver says.

Known limits:
- A take finished in the first moment, before OmanAI has asked which models are ready, keeps no sound to hear again.
- A Whisper take limited to the person's languages keeps the first language it settles on; switching language in the middle needs the chip.
- Holding the pointer on the line keeps it; a menu opened from it may let the line go once the pointer leaves the pill.

---

## 2026-12-15 — Tidy what I say: what has been tried, and what hasn't

Tried:
- 23 tests with fakes: the defaults and older settings, which model tidies, the panel's style per app, a choice in the pill kept for the app, terminals, three words or fewer, Tidy off, nothing to tidy with, Claude when Apple can't, the panel's fields and ✨, each guard, Esc while tidying, As said put back, copied when the field moved and after Return, and the tidy waiting for Put in. Also the prompt for Claude and for Apple's model, and the new column with an upgrade from an older database. All 729 tests pass and the app builds.
- Six live cases on Haiku at Fast, each asked three times: a correction in a lower-case style, "new paragraph" in an email, a spoken list, wording kept, a question not answered, and an instruction inside the words kept as text. 18 answers, none failed; half within 1.7 seconds. The whole suite then failed 2 answers in 96, both actions this change doesn't touch.

Not yet tried:
- Apple's on-device model on a tidy: its answers, its speed (1 to 2.5 seconds, more after a pause) and the languages it refuses. The tests ask only Claude.
- Anything on screen: the tag, its list, "Tidying in…", the line with As said, and the review card.
- As said in real apps. Selecting the pasted words through Accessibility needs a field that reports its text and cursor; Electron apps and some browsers may not, and then the words are copied instead.
- What VoiceOver says.

Known limits:
- A tidy adds about two seconds before the words go in.
- Long dictations are sent whole. A very long one may miss the four-second limit and go in as said.

---

## 2026-12-15 — Say a change: what has been tried, and what hasn't

Tried:
- 33 tests with fakes for the app being written in, the microphone and the model: matching action names and instructions, the request sent for a selection, for the cursor and for a further change, the chord and the shortcut held, tapped and let go, Replace, Keep mine, Esc, Try again, Open in panel, the switch to go straight in, terminals, an app that moved to the front, a missing key, a failed request, the icon's states, Show Last Change, and Hold to dictate turning into a change. Every test passes and the app builds.
- Four live cases on Haiku at Fast, each asked twice: "change 5 to 6", a name spelled out, "shorter", and a further change on a result. 8 answers, none failed a check.

Not yet tried, because it needs the app on the maintainer's screen:
- The pill's chip, result and buttons, which can't be drawn off the screen (see the 2026-11-16 entry).
- The keys held on their own: OmanAI copies the selection with ⌘C while they are down, and that ⌘C is ignored by the key watcher only once the change has started. Held keys that include ⌘ may still need a try in real apps.
- Replace in real apps, ⌘Z afterwards, and inserting at the cursor in a browser field.
- What VoiceOver says.

Known limits:
- The chip naming the selection shows once the selection has been read, a moment after the pill opens; the pill listens from the start.
- Saying an action's name with other words after it is an instruction, not that action.

---

## 2026-11-16 — Instructions first, and the pill's model switch: what has been tried

Tried:
- `LiveWritingTests` on Haiku at Fast, each case asked four or six times. Before the change, the maintainer's action ("I need to make this in five words short") failed six times in six, giving back the whole recap; "Make it one short sentence" failed four in four; "much shorter" one in four. With the new wording alone, answers came down to seven to twelve words. With thinking first as well, the five action cases failed once in thirty. The whole suite, asked twice, then failed 4 answers in 76: one Explain and one Proofread, which this change doesn't touch, and two read-only summaries more than half the recap's length, which failed the same way without thinking first, so that check now allows two-thirds.
- Unit tests: the rewrite's wording with and without an instruction, the effort for every task and model, and the pill's ✨ handing dictated words to the panel, where the maintainer's own action is sent with them. Ten tests of the model switch with fakes: which models it offers, one model ready or the setting off, no switch while the dictation still starts, switching while listening with the words kept and the choice stored, Done and Cancel during a switch, a model that isn't ready, and settings from an older version.

Not yet tried:
- The chip and the list on screen. The pill's glass can't be drawn off the screen: `screencapture -l` and ScreenCaptureKit return nothing for a window outside every display, and drawing its views loses the glass and the words inside it. A picture needs the pill on the maintainer's screen, with their yes.
- Switching with the real models: how long the old one takes to settle its last words and the new one to start, and whether a word said in that moment is lost. A model that has to load shows the pill's spinner meanwhile.
- The new wording on Sonnet and Opus.

Known limits:
- A rewrite with an instruction, or an action, now takes about a second longer on Haiku and Sonnet.
- A dictation whose model was switched is kept under the last model's name.

---

## 2026-11-14 — The iPhone app and syncing through iCloud: what has been tried, and what hasn't

Tried:
- The iPhone app builds for the simulator, an iPhone 17 Pro with iOS 26.3, and runs in it. Each tab was drawn there, headless, in light: Write, Dictate, Home and Settings, and the icon on the home screen. Home was drawn empty, and with made-up dictations and proofreads put into the simulator's own database.
- What that showed, and is fixed: Home ran wider than the phone once transcripts were kept, because the search sat beside the title and the menu; the Speed tile's chip and the Fixes tile's legend were cut off at half width; tiles scrolled up ran into the clock; the English tile alone in its row was cut off; nothing closed the keyboard in Write; Apple's model showed the framework's own error text; and messages about the microphone, Apple's models, a small download and the transcripts kept said Mac or System Settings on the phone.
- Settings was checked against the Mac's pages, and gained what it lacked: how long Claude thinks, the language to write in, the rules, the default style, Try it in a style, and the Spending page, whose five periods are a menu on the phone. Each was drawn there. Write, Dictate and Home were drawn in dark as well.
- Text typed into Write went to Proofread with Apple's model, and came back with the error below.
- The Mac app builds and every test of the package passes, so the Mac's Home is unchanged apart from the Speed chip, which now drops "typing" only where it doesn't fit.
- Syncing: 27 tests of `OmanSync`, without CloudKit's servers. They cover which version wins for a style, an action and each setting, a deletion against a change, the first sync from a Mac whose settings were changed and a new iPhone, records written and read back with their encrypted fields, the ledger's file, and the stores noting each change and nothing else. A build without a container never reaches CloudKit.
- On 2026-11-17 a Debug build, signed with the maintainer's team and without iCloud, was installed on their iPhone 14 Pro with iOS 27.2.1 and opened; it was still running four seconds later. Nothing in it was tapped. That phone has no Apple Intelligence, so Apple's on-device model can't be tried on it.
- Installing over Wi-Fi needs the phone unlocked. While it is locked, `xcodebuild` with the phone as its destination waits, then stops with "needs to be unlocked to enable development services" before compiling anything, and `devicectl device install app` times out connecting to it. What worked: compile with `-destination 'generic/platform=iOS' -allowProvisioningUpdates`, which signs with the team's wildcard profile, already listing the phone, then `xcrun devicectl device install app --device <UDID> <path to OmanAI.app>` once it was unlocked.

Not yet tried:
- Any tab on a real iPhone, and dictation, which would have recorded the Mac's microphone through the simulator.
- Apple's on-device model on a phone. In the iOS 26.3 simulator on macOS 27 the model reports itself available, but its host fails with `promptTemplateNotFound` for the safety model, so every request ends with an error. The error comes back as a plain `NSError` in the framework's domain, code -1, which no case of `GenerationError` matches, so OmanAI now says "Apple's on-device model couldn't write this. Try again, or choose Claude in Settings." and logs the error under `apple-model`. The Mac's own model is unaffected.
- Claude from the phone, which needs an API key typed into it.
- Syncing end to end: it needs a build signed for the container, an iCloud account on two devices, and, for a Mac release, a Developer ID profile with iCloud (see docs/ICLOUD.md).

Known limits:
- iOS lets no app read or change another app's text, so text comes into Write by pasting, typing or dictating, and goes out with Copy.
- With a free Apple Account the app runs for seven days, and can't use iCloud.
- Builds run from Xcode use CloudKit's development environment and release builds its production one, which keep separate data. A Mac release and an iPhone build from Xcode only see each other's changes when the iPhone's entitlements ask for production.
- Changes from another device arrive when OmanAI starts, comes to the front or every five minutes. A push from iCloud can bring them sooner on the iPhone, which hasn't been tried.
- Two edits to the same style on two devices before either syncs keep only the newer one.
- A setting whose value an older version can't read, such as a choice added later, keeps that version's own value on its device.
- Added 2026-12-15, after rebasing onto `main`: the settings that came with Say a change, Tidy, the language beside the model, words that learn and Shortcuts were neither shown in the iPhone's Settings nor synced through iCloud. Fixed 2026-12-16 for those that apply on both devices; see DECISIONS.md. On the iPhone, words that learn never watch a field, since no other app's field can be read, and a spoken change has no pill to show in.

---

## 2026-11-14 — The app icon: a direction macOS ignores, and drawing it without a window

- An Icon Composer file's background gradient is always drawn from top to bottom. Its `orientation` in `icon.json` changes nothing: across, corner to corner and upside down all came out the same, in Icon Composer's `ictool`, in the `.icns` that `actool` makes for macOS 14 and 15, and in macOS 27's own drawing. A gradient on a layer does follow its direction. So `AppIcon.icon` asks for the top left to the bottom right and shows top to bottom
- `NSWorkspace.shared.icon(forFile:)` gives the plain document icon for an app anywhere under `/private/tmp`, the assistant's scratch folders included, registered or not. The same app under the home folder gives its own icon. To look at the icon, build into the repository's ignored `build/` folder, then unregister the build and delete it
- Asking `NSWorkspace` for an app's icon registers that app with LaunchServices, so a copy made only to draw its icon has to be unregistered too
- `ictool`, in `Icon Composer.app/Contents/Executables` inside Xcode, draws an `.icon` file to a PNG for macOS or iOS in each look (Default, Dark, ClearLight, ClearDark, TintedLight, TintedDark), with no window and no build. It draws the whole square, without the margin and shadow macOS puts around an app's icon

---

## 2026-11-13 — Quick fix: what has been tried, and what hasn't

Tried: 34 tests, with fakes for the app being written in and for the model. They cover the shortcut that is a quick fix and the one that isn't, the request it sends, the template it follows, the paste, each case in which nothing is pasted, the icon's states and how long each lasts, a second press, a click while it works, the panel opening, Settings' switch, and the panel showing each kind of last quick fix. Every test of the package passes, and the app builds.

Not yet tried, because it needs the app on the maintainer's screen:
- The shortcut in real apps, such as Slack, Mail, Notes and a page in a browser, and ⌘Z in each afterwards.
- The icon's rocking wave, check mark and exclamation mark in the menu bar, and Show Last Quick Fix in its menu.
- What VoiceOver says.
- Settings' new switch, and the panel showing the last quick fix.

Known limits:
- The paste is plain text, as Replace's is, so formatting such as bold or a link inside the selection is lost when something is corrected. Nothing is pasted when nothing was corrected.
- ⌘Z is the app's own. Mac apps take a paste back in one step; a web editor may not, and that hasn't been tried.
- In Electron apps the selection is read with ⌘C twice, once at the start and once just before the paste, as Replace reads it. A clipboard history app may note those brief copies.
- A correction of spacing alone counts as nothing to correct, as in the panel's count of changes, so it isn't pasted.
- A text shorter than 16 words is pasted even when most of its words changed, because the panel's measure starts at 16 words.
- The last quick fix lives in memory, so quitting OmanAI loses it.
- Reading the selection also notes where the cursor is, as opening the panel does. With a pinned panel open on another app, its Insert then can't tell that the cursor moved there, and doesn't ask for its second press.
- On Haiku a short proofread takes about 1.7 seconds and a long email about 5 while the wave rocks. Apple's model takes 5 to 9 seconds for its first request after a pause.

---

## 2026-11-13 — The person's own actions: what has been tried, and what hasn't

Tried:
- Tests for keeping actions: their order, a change keeping an action's place, deleting, a result kind from a newer version, a database as 0.4.5 left it and one from the first version.
- Tests for the shortcut: its key, recording it, a combination moving from one action to another, and an action's deletion taking its shortcut with it.
- Tests for running an action from the panel and from a shortcut: the request each kind sends, compared with the rewrite typed into Describe your change; Replace, Make a change and Try again; an answer to read never pasted; no selection, no instruction, a deleted action; what Spending and OmanAI's window count.
- Drawn off the screen, light and dark: the Actions tab, its sheet for each kind of result and for a new action, and the Shortcuts tab. All eight tabs fit the toolbar.
- The panel's home screen drawn off the screen with and without actions, for its layout: the line sits under Proofread, Rewrite and Explain, lines up with the template chips and fades at its right end. Glass isn't drawn off the screen, and the colour of text on it there is not what the screen shows, so drawn in identical tiles the action chips were compared with the template chips: they came out the same.

Not yet tried:
- The real models' answers to an action whose answer is only read. Its rules are new; `LiveWritingTests` has four cases for actions, which run only with a key.
- The panel with actions on the screen: the glass of the new tile, pressing a chip, and the instruction shown under the pointer.
- The sheet by hand: recording a shortcut in it, and the alert that asks before an action is deleted.

Known limits:
- Actions stay in the order they were made; there is no way to move one.
- With nothing selected the panel opens in Compose, which has no actions.
- An answer to read is shown as plain text, so Markdown that a model writes anyway shows as typed.
- Spending counts every action together, as Your actions, not one by one.
- An action uses the model chosen in Settings; a model for each action is item 5 of the research report.

---

## 2026-11-12 — Words that wait for a field: what has been tried, and what hasn't

Tried: tests for each answer, a paste when a field gets the cursor with the space after and Return, Copy, ×, the minute, and opening the panel or starting a dictation meanwhile; and the rules for each role. What apps answer was read, without changing anything, from the apps open on this Mac while it was locked, so every one answered as an app in the background: Slack and the other Electron apps said nothing had focus, and so did Mail; Notes, Telegram, WhatsApp and Messages named the app itself, and the Finder named its desktop, a group with the subrole AXDesktop and a text range. Messages didn't answer within the 0.25 seconds the first time it was asked, which counts as can't be told. The app's own reader, built on its own, sorted them as the rules say: the Electron apps can't be told, the desktop takes no text. Asking an app took 20 to 130 milliseconds.

In 0.4.2 the maintainer met the first limit below: words dictated with the Finder in front waited, and a click into an Electron app's message field didn't take them. With the Mac in use, a Chromium browser in front also answered that nothing had focus. Paste in the pill came from that.

Then, with the maintainer clicking into each app's field and a reader built from the app's own code noting only roles, what apps answer while they are in front: a mail being written in Mail is a page whose value can be set, and its To and Subject are text fields, so they take text; a mail being read is a page that can't be set, so it takes none; the message fields of Telegram and WhatsApp are text areas, so they take text; Slack and other Electron apps said nothing had focus, so they can't be told. Neither Telegram nor WhatsApp named the app itself in front. WhatsApp's window with no field in focus named a group of its own (subrole iOSContentGroup), which can't be told, and right after each switch WhatsApp and Telegram didn't answer for a moment, which can't be told either.

A second run switched on the accessibility support of each app in front that said nothing had focus, and back off at the end. Slack and two other Electron apps then named their message field, a text area, within about three seconds, and Arc did too. Chrome and another Chromium browser refused the switch, so fields inside their pages still can't be told; Chrome's own address bar is a text field either way. Safari, Notes and Messages named their fields without it, so Messages doesn't name the app itself in front either. That run led to switching it on while words wait.

Not yet tried:

- Paste on the screen. Its click shouldn't move the keyboard, as Done's doesn't, but that has only been reasoned, not seen
- The switch inside the app itself: the runs above used a separate reader, built from the app's code
- A Finder window in icon view, and a page in Safari with no field in focus
- macOS before 27, where the desktop may answer differently

Known limits:

- An Electron app takes up to about three seconds after its support is switched on to name the field clicked, and may run a little slower until the wait ends
- Chrome and other Chromium browsers refuse the switch, and Arc's can't be read, so OmanAI leaves it alone: in their pages waiting words don't go in by themselves when a field is clicked, and Paste puts them there
- If OmanAI quits while words wait, an app it switched on keeps its accessibility support on until that app quits
- A dictation made in an app that can't say goes in as before, so where nothing there takes text it is still pasted into nowhere and kept only in Transcripts and Copy last transcript
- Something with a role OmanAI doesn't know counts as can't be told, and is pasted into as before. A Finder window in icon view may be one
- Escape stays taken while words wait, for up to a minute, so it doesn't reach the app in front meanwhile. Its first press throws the words away; their transcript stays
- Waiting words go into whatever field gets the cursor next, even one clicked for something else, such as a search field

---

## 2026-11-13 — The website's recordings and pictures for 0.4.5

With the maintainer's yes, one filming run on their screen, 167 seconds in all, filmed every recording again with 0.4.5: Rewrite, Proofread, Explain and Compose, and three dictations. Settings showed on the screen for ten of those seconds, for its Dictation and Shortcuts pages. Nothing outside the test's own windows was clicked or typed. Before it, the clicks each film makes were checked off every display: the Work chip, Rewrite, Insert and the pill's ✨ each did what the film needs.

- Proofread now ends with its paste, which the 0.3.6 recording never reached, so its header clip changes the chat at 12.60 seconds like the others
- Each film ends where its test ends. The explanation and the dictation are held at their last picture for a few seconds, so they can be read
- OmanAI's window is drawn off the screen, with four months of made-up use and in UK English, so numbers read 1,033 and times 9:40. It is never filled from the maintainer's own transcripts
- The panel pictures in the docs come from the same run, and show the panel without its old gear

What is still not as it should be:

- The pictures of Styles, the style editor, Writing, General, Spending and Key & Permissions are from 0.3.4 to 0.3.6. Those pages have not changed since
- `og.png`, the picture shown when the site is shared, is older still
- On a phone 390 points wide the page is 2 points wider than the screen, because of the glow behind the header's recordings. That was so before this update
- Checked in Chromium only, at 1440 and 390 points wide

---

## 2026-11-14 — The disk image: what has been tried

Tried:
- A disk image made by `scripts/make-dmg.sh` from a copy of the installed app: OmanAI, the link to Applications, the volume's icon, the picture at 1x and 2x and the window's layout are all on it, at 9.2 MB.
- Opened once in Finder on the maintainer's screen, with their yes, light mode, macOS 27: the window shows the picture, and both icons sit at the ends of its arrow. Their Finder shows its path and status bars in every window, which covered the bottom 60 points of the picture. The line of text that was there has been removed.
- Signing the image ad hoc, and finding the Developer ID certificate for the team the way `release.sh` does.

Not yet tried:
- Signing with Developer ID and notarizing the image. That first runs in the next release.
- Dark mode. Finder may write the labels under the icons in white, which would be hard to read on the light picture.
- Opening the image on macOS 14 to 26.

---

## 2026-11-13 — Transcript times wrap with a 12-hour clock

In OmanAI's window each transcript's time sat in a column 44 points wide (`HomeTranscripts.swift`). With a 24-hour clock "9:40" fits. With a 12-hour clock, as in US English, "9:12 AM" broke onto two lines. Seen in a picture of the window drawn with US English.

Fixed after 0.4.5: the column is as wide as the longest time the clock writes in the Mac's region, such as "12:58 PM", measured in the label's own font, and never under 44 points. Drawn again in US English, every time fits on one line and the transcripts start in one column. Worked out once for each region and hour cycle, so a clock changed while OmanAI runs gets its width too.

---

## 2026-11-13 — The Floating look's background: what has been tried

The maintainer found the darkening behind the Floating look's words too easy to notice, asked for variants, and then left the choice to the assistant. White words need something dark behind them only where the screen is bright. The even darkening of 0.4.4 showed as a dark cloud over a mid-toned desktop picture, where it isn't needed, and was still too faint over a white window.

Tried:
- Five variants drawn as simulated pictures in a headless browser, over the maintainer's desktop picture, a white window of text and a dark one. The browser's blur and curve only stood in for Core Animation's.
- With the maintainer's yes, while they were away and the Mac was unlocked: five short runs of a test window on their screen, 84 seconds in all. Four showed the Floating look's words over a sheet of white text, a sheet of dark text and the desktop, beside the same background with no words, and saved a picture of each; two measured the filters on grey bars from black to white. Nothing was clicked or typed, and nothing was left on the screen. The first run's pictures of the bare desktop held the windows open on it, so they were deleted and the later runs showed a copy of the desktop picture instead.
- On the grey bars, `luminanceCurveMap` and `curves` both draw a cubic Bézier through the four values they are given: with 0, ⅓, ⅔ and w, a brightness of x comes out as x − (1 − w)x³. The values first guessed darkened mid-greys about as much as white.
- `luminanceCurveMap` works on brightness alone, so over the desktop picture it left a grey patch where there had been colour. `curves` takes the same values for each colour and keeps them.
- As a second filter on the blur's own layer, the curve needed that layer faded as a whole, and the blur then faded twice as fast. In a layer of its own under the blur, the blur takes in what the curve darkened.
- Every variant measured behind the words: the average brightness from 0 to 1, and the contrast of white words against it. Contrast of the average leaves out the letters' own shadow, which adds to it.

| Behind the words | Desktop picture | White window | Dark window |
| --- | --- | --- | --- |
| Nothing | 0.635, 2.5:1 | 0.838, 1.5:1 | 0.269, 9.7:1 |
| 0.4.4: everything darkened by 0.24 | 0.482, 4.2:1 | 0.673, 2.3:1 | 0.169, 14.2:1 |
| Half that | not measured | 0.776, 1.7:1 | 0.196, 12.8:1 |
| Everything darkened by 0.16, with more shadow on the letters | 0.531, 3.6:1 | 0.744, 1.9:1 | 0.188, 13.2:1 |
| Brightness alone, white to 0.55, under the blur | 0.530, 3.6:1 | 0.547, 3.4:1 | 0.196, 12.8:1 |
| Brightness alone, white to 0.45, under the blur | 0.509, 3.9:1 | 0.473, 4.4:1 | 0.188, 13.2:1 |
| Each colour, white to 0.55, on the blur's own layer, wider | 0.519, 3.7:1 | 0.573, 3.1:1 | 0.220, 11.7:1 |
| **0.4.5: each colour, white to 0.55, under the blur** | **0.532, 3.6:1** | **0.547, 3.4:1** | **0.196, 12.8:1** |

Not yet tried:
- The look in the app itself, rather than in a test window built from the same code.
- macOS before 27.

Known limits:
- `curves` is a private Core Animation filter, as the blur is. Where a macOS doesn't have it, the even darkening of 0.4.4 stands in, and either could go in a later macOS.
- Over a white window 0.4.5 is darker behind the words than 0.4.4 was, on purpose: white words there went from 2.3:1 to 3.4:1.
- Light greys come out a little lighter than white, since the curve bends back: 0.86 comes out as 0.57 and white as 0.55. The blur hides it.

## 2026-11-12 — OmanAI's window, keys held together and the pill's new look: what has been tried

Tried:
- Tests for the chord tracker: one key, two keys in either order, a chord growing into another, other keys, Shift and Fn, and keys that can't make a chord.
- Tests for recording and saving chords, single keys saved by 0.4.2 still loading, and dictating with two keys held.
- Tests for the window's numbers: each stretch, speed, pages and time saved, the line's steps, the streak, fixes by kind, how the writing goes, the apps, the year map and its shades, and which tiles show for someone new, someone who only dictates, only writes, or does both.
- Tests for counting a dictation without its words, with transcripts kept and not kept, for deleting transcripts leaving the counts, and for a database from 0.4.3 being counted once.
- The window drawn off the screen, light and dark: with the maintainer's own dictations, with four months of made-up use, and with nothing; in each stretch; at its narrowest; with the pointer on a square of the map and on a transcript; and whole, toolbar included, kept off every display.
- By the maintainer, for five minutes on their screen, in a test window built from the same code with their own dictations: the page, pointing at the year map, search and Copy. They liked it and found that rows jumped when Copy showed, which is fixed: drawn with and without the pointer on a row, no other row's pixels change.
- Tests for what a step of the first tile's line says, for the toolbar holding Settings alone, and for the template the panel opens on: a chip chosen and nothing written, As written beside a default, a template's shortcut, no app, an app without a bundle identifier.
- A copy of the maintainer's database, as 0.4.3 left it, opened with this version: every transcript was counted once, and both apps kept the template they were on. The copy was deleted.
- The line's note drawn at the first, middle and last steps of a week, a month and all time, and the search field drawn empty and with words.
- With the maintainer's yes, once on their screen in a test window built from the same code: the pill in both looks, listening and then holding words with Paste. Every round button's ring measured 68 by 68 pixels, and the Floating background faded out before the window's edges. The Lab was in that look too and has since been replaced.

Not yet tried:
- On the screen: the note that follows the pointer along the first tile's line, the search field where it is now, over the transcripts, and the menu of how many to keep. The line's note uses the same hover as the year map's, which the maintainer saw working.
- The panel's microphone as a round button. Its glass can't be drawn off the screen, only its shape.
- The template staying chosen, in the app itself.
- Holding keys together on a real keyboard. A single key on its own, in 0.4.2 and 0.4.3, has only been run in tests too.
- The pill and the window inside the app itself, rather than in a test window.
- The menu bar icon's new menu, and opening OmanAI again.

Known limits:
- The numbers start with the transcripts that were kept when this version first ran. What was dictated before with transcripts off, or deleted, was never counted.
- Pages, "times typing" and time saved are worked out, not measured: 275 words a page, and typing at 40 words a minute, which nobody can change yet.
- Speed is words over the whole time a dictation ran, pauses included, so it reads lower than the person speaks.
- Your English counts from this version on, so earlier weeks show nothing.
- An app's icon is found by its name. An app that was renamed, removed or lives outside the usual folders gets its first letter instead.
- The year map always shows 53 weeks, and its shades are set by the busiest day shown, so one very long day makes the others pale.
- Deleting every transcript leaves the numbers, and nothing in the window resets them.
- The chip chosen is kept for each app. An app nothing was chosen in yet starts on the default from Settings, not on the chip chosen last anywhere else.
- A template's shortcut rewrites once and leaves the chosen chip as it was. Someone who only ever uses the shortcut sees the default chip in the panel.
- The glass draws its own one-pixel dark line on each side of a round button, just outside the ring. Counting those lines, a button is 70 by 68 pixels; the ring itself is round.

## 2026-11-12 — Spending's fixes: what has been tried, and what hasn't

Tried: tests for noting each text written and marking it when it is put back, a change counting as the action it changes, a failed request noting nothing, a store that fails leaving the result alone, the bars, the actions, the apps, the earlier requests without a kind, the scales and the words of the details card. The page and the details card were drawn off the screen, light and dark, and looked at.

Not yet tried: pointing at the chart in the running app. The card follows the pointer through SwiftUI's hover, which can't be drawn off the screen.

Known limits:

- Only texts written from the release that brings this are counted, so earlier days show money but no fixes
- A text counts as put back when Replace or Insert pasted it. If the app ignored the paste, or the person pressed ⌘Z afterwards, it still counts
- Apple's on-device model costs nothing, so its texts add fixes but no money

---

## 2026-11-12 — Dictation's keys, models and buttons: what has been tried, and what hasn't

Tried: tests for Option and Command on their own (holding, tapping, one key for both, a key used in a shortcut), ✨ opening the panel with the words and Insert putting the result at the cursor, Copy last transcript, how many transcripts are kept, sounds, muting, the chosen microphone, a space after and Return. The new models were downloaded and given the sentence spoken by `say`: Parakeet TDT v2, Parakeet Redux and Whisper Small wrote it word for word, Whisper Small with "ANA" for Anna. Every Settings page was drawn off the screen and looked at.

Not yet tried:

- Option and Command on a real keyboard, and the microphone, sounds and muting on real devices. The keys are watched through macOS's event monitors, which only run in the app
- The ✨ button and Copy last transcript by hand
- The pill's look in the website's films: the filming ran while the Mac was locked and recorded the lock screen

Known limits:

- With a key on its own for Hold to dictate, a dictation starts 0.15 seconds after the key goes down. Someone who holds Option while typing an accent, as the Romanian keyboard does for ș and ț, can start one for a moment before the letter cancels it. A Command key avoids that
- Mute the Mac uses the output device's own mute. A device without one, such as some displays' speakers, stays as it is. If OmanAI quits during a dictation, the Mac stays muted
- Return is pressed 0.15 seconds after the paste. An app that pastes later than that could send before the words are in
- Canary 1B v2 was tried and left out: its first preparation for the Neural Engine ran past 15 minutes on an M1 Pro. Parakeet Redux took 26 seconds for the same step, about as long as Parakeet Unified

---

## 2026-11-12 — Dictation: what has been tried, and what hasn't

Tried: the maintainer dictated with the microphone in a signed test copy, with Parakeet Ultra. It worked, but its first words came about 10 seconds late, which led to the models that stream. Each model was then given a sentence spoken by macOS's `say`, a tenth of a second at a time as a microphone would give it. Apple's model, Parakeet Unified, Nemotron Unified, Parakeet Ultra and Whisper each wrote "Please send the report to Anna before Friday. Thank you." word for word. Parakeet Unified showed its first words 1.7 seconds after the sentence began, Nemotron 2.0 seconds and Parakeet Ultra 3.0 seconds, each growing word by word after that. Whisper wrote nothing for three seconds of silence. The pill was shown on the screen once in both looks and both places.

Not yet tried:

- The models that stream with a real microphone, and the new Settings: the list of models, the Look pictures, Words and Transcripts
- The cancel button, the moving menu bar icon and the panel's microphone buttons by hand
- The pill at the bottom of the screen since its room below was added
- The person's own words with real speech. They are checked against what a model writes, and Apple's model and Whisper are told to expect them; a word a model mishears badly is not caught
- A real speaker of another language. The downloaded models garbled a French sentence read by the Mac's French voice, which says more about that voice than about them
- Bluetooth headsets, which drop to call quality while their microphone is open

Known limits:

- Parakeet Ultra and Nemotron set to Automatic can't be told the language. Spoken in a language outside their 25, they write something wrong rather than nothing
- Whisper reads the words not yet settled again every second, so its live words trail by a second or two and a long dictation keeps the Neural Engine busy
- Nemotron takes its language when it loads, so changing the language loads it again
- The first time a downloaded model loads, Core ML prepares it for the Neural Engine: 23 seconds for Parakeet Unified. That happens at the end of its download, and later loads take about 0.2 seconds. If macOS clears OmanAI's cache, the next load prepares it again; the model is loaded a few seconds after launch for that reason, and the pill shows it loading while the microphone already listens. Each download here took about 2 to 5 minutes
- The Floating look blurs what is behind it with the same undocumented Core Animation layer as the panel's backdrop. If a macOS drops it, the words keep only the darkening and their shadow, which may be hard to read over a bright window

---

## 2026-11-12 — The marks after a proofread have only been seen over dark glass

Tests cover what is marked and how it is counted, and the marked text was drawn on its own, selectable and not, where it looks as intended. The marks were then filmed on the real panel, in the harness that makes the website's recordings. Over dark glass the tint on the new words and the red, struck-through old words read well, both at once and after a click on the count. The two pictures are in the documentation, under The result. Over light glass they have not been seen.

The whole result panel cannot be drawn off the screen. ImageRenderer leaves out what AppKit draws, which is the scrolling text and the field to make a change, and drops the glass at random. A window placed off every display draws only its AppKit parts. So seeing the panel means putting it on the screen.

---

## 2026-11-12 — The website's recordings and pictures: what 0.3.6 replaced, and what it did not

All four recordings were filmed again with 0.3.6, for the header and for Use cases, and the pictures of the General, Writing and Spending pages are new. Proofread is in the header again: it keeps the lower case, says "4 changes" and tints the words it changed. A short answer starts at the top of its box while it is written.

What is still not as it should be:

- The Proofread recording ends on its result. The filming stopped by itself at 8.2 seconds, before the count and Replace were pressed, and why is not known. It is cut at 7.7 seconds, where the pointer rests on Replace, and that picture is held. It never shows the paste
- The three new Settings pictures are each put together from two: the toolbar from the picture taken on the screen the night before, and the page under it drawn off the screen. A toolbar drawn off the screen has a box around every tab, where on the screen only the chosen one has one, so the toolbar could not be drawn that way
- The pictures of Styles, the style editor, Shortcuts and Key & Permissions, and of the panel's first screen, a rewrite's result, Explain and Compose, are from 0.3.4. Those screens have not changed since

Each recording in the header that ends with a paste carries `data-at` in `site/index.html`, the second at which it pastes, and the chat drawn under the panel changes then. A recording that is cut again needs that number measured again.

The recordings under Use cases show a whole desktop, so on a phone their text is too small to read.

The new look was checked in Chromium only, at five widths. Safari, Firefox and a real phone were not tried.

---

## 2026-11-12 — Proofread is slower than the other actions on Haiku

Proofread makes Haiku think before it writes, because without thinking it got about one proofread in four wrong. A short proofread takes about 1.7 seconds on Haiku (nine in ten under 2.7), where a rewrite takes about 0.9. It costs about $0.0002, and about $0.0004 for a message of ninety words. The quality setting does not change this. On Sonnet a proofread takes about 1.2 seconds, as before.

A long text waits longer before anything shows. An email of 290 words took about 5 seconds on Haiku and on Sonnet, three times each, and for the first 3 to 4 of them the panel only showed that it was working. Every one of its fourteen mistakes was corrected and its line breaks were kept. It cost about $0.0008 on Haiku and $0.01 on Sonnet.

The speeds on the website and in the README are from the run of eleven tasks made with 0.3.4. Each now carries a sentence about Proofread. The table itself has not been measured again.

---

## 2026-11-12 — What the checks on real answers do and don't show

The numbers in DECISIONS.md come from checks on the text of each answer: a word is there or not, the line breaks are kept, the answer is not longer than its text. They catch a wrong letter case, a missing apostrophe, a second version or a comment on the first, an added greeting, the wrong language. They do not judge whether a rewrite sounds like the person, or whether an explanation is a good reading.

There are 29 kinds of text, almost all English and short. Seventeen were looked at while the wording was tuned, so the ten that were not are the fairer measure: 1 answer in 80 failed there. Two more send a picture of a made-up conversation, drawn by the test, the way the Screen switch sends a screenshot: all 12 answers used it. A capture of a real window was not tried.

What still goes wrong, about once in a hundred answers: "its" left where "it's" is meant, and an explanation of a grudging message that gives its warning inside the first paragraph instead of a second one.

A proofread that failed under the first new wordings is worth knowing about, though it no longer happens: the model wrote the text out with mistakes still in it, then "Wait, I need to correct that" and a second version. Should an answer like that ever come back, it is all in the panel before anything is pasted. Nothing in the app catches it.

Every run that asks the models costs money: the runs of this night cost about $2.50 in all.

---

## 2026-11-12 — The count of writing habits is simple on purpose

`WritingHabits` counts sentence starts and, in English text, the word "i". A tie counts as formal writing, so a two-sentence text with one capital start gets its capitals corrected. A sentence that starts after "e.g." or "etc." is counted like any other. Text in a script without capital letters says nothing, and the text being proofread then decides.

Whether a message ends without a full stop is taken from one-line samples only, because an email ends with a name.

Apostrophes left out are recognised from a list of English contractions. In another language a template that leaves apostrophes out is not noticed, and Proofread adds them.

Proofread with As written always adds missing apostrophes, even for someone who leaves them out on purpose. A template whose samples leave them out keeps them out.

---

## 2026-11-12 — The website's nginx image has to be moved on by hand

`site/Dockerfile` names one exact image. Nothing reminds anyone when nginx publishes a newer one. To move it on: `docker buildx imagetools inspect nginx:stable-alpine`, put the version and digest in the Dockerfile, build and try it locally, push.

Cloudflare on this domain keeps a copy of a file only when its address has no question mark in it. So `styles.css?v=3` and `app.js?v=3` always come from the server itself, which is what a redesign needs, and a recording or picture that changes must change its file name, not get a number after a question mark.

Cloudflare adds its Web Analytics script to pages on this domain. The site's response headers stop it from loading, which shows as one blocked-script line in the browser's console. Turning it off for this hostname is a Cloudflare setting and was left to the maintainer.

---

## 2026-11-11 — Apple's on-device model: what it does well and badly

Run through the app's own client on a Mac with macOS 27. It is available and runs locally. The first request after a pause takes 5 to 9 seconds; after that the first word comes in 0.6 to 1 second and the whole answer in 1 to 2.5.

Plain proofreading in English is good. Beyond that it is weak: asked to rewrite a formal note in a casual style it returned the note almost unchanged, "make it polite but still firm" only swapped words, a reply was signed with the other person's name, "Fine. Do whatever you think is best, I guess." was read as casual permission, and Romanian came back wrong once and as a guardrail error once.

Claude was then run through the API on the same eleven tasks and on many more. See the entries of 2026-11-12 below.

---

## 2026-11-11 — Settings has only been tried on macOS 27

The window follows the height of each page, which a grouped form reports when it is told to take its own size. That is seen working on macOS 27 only. Should macOS 14 or 15 report next to nothing, the page scrolls at full height instead (`SettingsForm`), and that path is untried too.

The alert that asks before a style is deleted has not been tried by hand. SwiftUI's own confirmation did not appear after a click made inside the test process, so the sheet uses `NSAlert`, which was not opened in a test: it would have needed a click on the maintainer's screen.

---

## 2026-11-11 — Spending reads every stored request

All time needs every request ever recorded, so the page reads them all each time Settings opens. That is fine for tens of thousands of rows. If it ever gets slow, the sums can be made by SQLite instead.

Timed on 2026-11-12 in a debug build: summing up 1,000 requests takes 6 ms, 10,000 takes 47 ms, 50,000 takes 0.23 s and 200,000 takes 0.9 s, on the main thread when the page opens. At a hundred requests a day that is years away from being felt.

---

## 2026-11-11 — Trying Settings without showing a window

- A window with a title bar placed outside every display is pulled back onto one when it is shown. Replacing `constrainFrameRect(_:to:)` for the test process keeps it where it is put
- `screencapture -l` writes nothing for a window that is on no display. The window's frame view can draw itself with `cacheDisplay(in:to:)` instead. Drawn that way the toolbar gets a border round every tab, which the real window doesn't have
- Never close a SwiftUI sheet from outside. `endSheet` left SwiftUI's own state set, the sheet came straight back, and a loop that waited for it to go ran for about twenty minutes on the maintainer's screen, until they pressed Done
- `Charts` centres an axis label between marks, or starts it at its mark. With a label for only some bars, neither is under the bar it names. `AxisMarks(preset: .aligned)` on the middle of each bar is. An `anchor` on the label changed nothing
- The Spending chart alone can be drawn to a picture with `ImageRenderer`, with no window at all. That is how its labels were checked for every length of month

---

## 2026-11-11 — The backdrop depends on Core Animation classes outside the public headers

The slight blur behind the panel is a `CABackdropLayer` with a `CAFilter` of type `variableBlur`, neither of which Apple documents. `BackdropBlur` looks them up at run time. If a future macOS removes them, `PanelBackdrop.isAvailable` turns false and the panel shows frosted glass with no backdrop, as 0.3.2 did. If only `variableBlur` goes, it falls back to one even blur shown through a fading mask, which also has no line but blurs less just outside the tiles. If they stay but behave differently, the backdrop could look wrong: measure it again with the checkerboard method under Tooling gotchas.

The filter's numbers were found on macOS 27 on a display with two pixels per point: a radius of 1.5 blurs by 3 points. Not checked: a display with one pixel per point, and macOS 26.

---

## 2026-11-11 — The panel's steady look relies on an AppKit method outside the public headers

macOS draws glass darker and flat in a window that isn't key, and a tinted button turns gray. A pinned panel is rarely key, so `FloatingPanel` answers `hasKeyAppearance` with yes and its glass stays as it is when focused. AppKit declares that method only privately. If a future macOS stops asking it, the panel goes back to dimming when it loses focus and nothing else breaks. To check, show the panel, make another window key and compare captures: the glass should not change.

Not checked: what else in the panel reads the same answer, such as the colour of selected text in a pinned panel that isn't focused.

---

## 2026-11-11 — Back sometimes did nothing, and the panel can feel slow

Up to 0.3.0, Apple's Writing Tools ran inside OmanAI's panel. After text in the panel was clicked or selected, macOS set up its floating Writing Tools button and a host window over the panel, which could sit on Back and take the click. The system log shows this as `CampoLightweightUI` events in OmanAI's process. Writing Tools is now off for OmanAI's own text, but Back has not been re-checked on screen. If it misses again, `/usr/bin/log show --last 1h --predicate 'subsystem == "com.romanbitca.oman"'` shows whether the press arrived.

The lag had two causes, both in the panel since before 0.3.0 and both fixed after 0.3.2. While Claude was writing, the glow around the tile was drawn again for every frame and kept the main thread 99% busy. And every screen change ran at about 34 frames a second on a 120 Hz display, because the tiles sat in Apple's glass container. macOS recorded no hang because the app never stopped answering. To measure again, count how many of the display's refreshes the main thread answers on time while a screen changes; `sample` on the running app shows where the time goes, though attaching it adds stalls of its own.

---

## 2026-11-11 — Spending is an estimate

The Spending page prices the token counts Anthropic reports with list prices built into the app, so it can drift from the real bill. A request stopped before it finished counts only the output reported so far, which is usually just the first token. When Sonnet or Opus declines and a fallback model answers, only the answer is counted. Requests made with the same key outside OmanAI, or from another Mac, are not included. Requests from before this version were never recorded. The Anthropic Console has the actual bill.

---

## 2026-11-11 — A release needs no approval until the setup script has run

The release workflow and docs/RELEASING.md expect the six release secrets in a `release` environment that asks the maintainer for approval. On this repository the environment has no rules and the secrets are still stored on the repository itself, because `mac/scripts/setup-release-secrets.sh` has not run since it changed. GitHub created the environment empty when 0.2.1 was released, which is what it does with a missing one. Until the script runs, the build and publish jobs start without approval, and a workflow on any branch can read the secrets. Only someone who can push to the repository can add such a workflow, and only admins can push a `v*` tag. Fix: run the script once, as step 5 of docs/RELEASING.md describes.

---

## 2026-11-11 — A copy made within a second of a failed capture can be undone

When ⌘C brings nothing back in time, OmanAI watches the clipboard for one more second and undoes a text copy that arrives, because it is almost always the app's late answer. A copy you make yourself in that second, for example with ⌘C inside the panel, is undone too. The panel's Copy button is not affected.

---

## 2026-11-11 — Editors that copy a whole line when nothing is selected

VS Code and some other editors copy the current line when ⌘C is pressed with no selection. In an Electron editor, OmanAI reads the selection with ⌘C, so that line shows up as the selected text, and Replace would paste at the cursor instead of over the line. Select the text first. Detecting this copy needs the editor's own clipboard format and is not done yet.

---

## 2026-11-11 — No selection in terminals, remote desktops and virtual machines

OmanAI doesn't send its synthetic ⌘C to these apps, because there it can do more than copy: in a remote desktop or virtual machine it can arrive as Ctrl+C. A selection is still read where the app exposes it through Accessibility, as Terminal does. Otherwise the panel opens in Compose. The list of apps is in `SensitiveApps.swift`.

---

## 2026-11-11 — Insert can ask for a second press

Insert compares the focused element with the one from when the panel opened, and asks again if it differs. An app that hands out a new Accessibility element for the same field would cause one extra press. Pasting into a terminal always asks twice, because pasted text can run as a command.

---

## 2026-11-11 — The screenshot can still be a large popup

Invisible windows and windows smaller than 50 points are skipped, but a large popup in front of the document window, such as an emoji picker, is still what gets captured. The preview shows the whole picture, so check it before sending.

---

## 2026-11-10 — Freeze in AppKit's Password AutoFill check

The main thread spun at 100% in `NSAutoFillHeuristicController`, walking SwiftUI's key views (`FocusNavigationSequence.next`), and buttons then looked broken. Worked around in `OmanMain.swift` with the `NSAutoFillHeuristicsEnabled` default.

Since 2026-11-11 it can be reproduced on demand, in a window that hosts the panel without that default: click the instruction field on the home screen, then press Compose. The main thread never comes back. With the default set, the same clicks run through with no stall, which is the first check that the workaround holds. Anything that hosts the panel outside the app, such as a preview, must set the default too. If the app freezes anyway, run `sample $(pgrep -x OmanAI) 2` to see where it is stuck.

---

## 2026-11-10 — Apple's on-device model has hard limits

Its context is 4,096 tokens, so only about 4,000 characters of style samples are used, and it is much weaker at matching a voice than Claude. It ignores screenshots and quality settings.

---

## 2026-11-10 — Compose: Insert where text can't go loses the draft

Insert sends Cmd+V and closes the panel. If nothing editable has focus, the paste does nothing, and macOS gives no way to detect that, so the draft is gone and has to be regenerated.

---

## 2026-11-10 — Cmd+C and Cmd+V use the physical C and V keys

`KeyEvents` posts key codes 8 and 9. QWERTY-based layouts and Cyrillic work. Dvorak-style layouts would send the wrong shortcut. Fix with a layout lookup if it ever matters.

---

## 2026-11-10 — Electron apps use the clipboard route

Slack and other Electron apps don't expose selected text through Accessibility unless accessibility mode is forced on, which we avoid. The selection is read with a synthetic Cmd+C and the clipboard is restored straight after, but a clipboard history app can still record that brief copy. The paste itself is marked transient, so those apps skip it.

---

## 2026-11-10 — A build in a temporary folder never appears in privacy settings

macOS records the permission request, but the lookup by bundle ID fails (`kLSApplicationNotFoundErr` in the `tccd` log), so System Settings has nothing to list. Test permissions from a copy in `/Applications`.

---

## 2026-11-10 — Changing the signature breaks privacy grants

Accessibility is tied to the code signature. Going between an Apple Development build and a Developer ID build can leave OmanAI switched on in System Settings but not trusted, and pressing Allow then does nothing. The `tccd` log shows `Failed to match existing code requirement`. Remove it from the list with the minus button and allow it again, and do the same for Screen Recording. The saved API key may also ask for Keychain access once. Only install builds from `mac/scripts/release.sh`, which all share one signature requirement.

---

## 2026-11-10 — Xcode can refuse to create a Developer ID certificate

On an Individual team, Xcode's Manage Certificates failed with "This operation can only be performed by the Account Holder", even for the account holder. Creating the same certificate on developer.apple.com from a certificate request worked. Importing a certificate while iCloud is selected in Keychain Access fails with error -25294, so import into the login keychain.

---

## 2026-11-10 — Tooling gotchas for this repo

- Subagents launched with `isolation: "worktree"` start from `origin/main`, not the current branch. Have them run `git switch -c <branch> <commit>` first.
- `swift test` builds every test target, so concurrent module work needs separate worktrees or one module's half-written code breaks the others.
- On GitHub's runner `swift test` runs every test target in one process, much slower than on this Mac, and the main actor can be busy for seconds at the start. A test that waits for something must allow for that: `eventually` in the UI tests waits up to 10 seconds. At 2 seconds, eleven dictation tests failed there on 2026-11-12 and none here.
- A SwiftUI shape drawn above a `WindowDragArea` takes the click and does nothing with it, so mark it `.allowsHitTesting(false)`.
- Fully clear pixels in the panel pass clicks to the app behind. Liquid Glass in a custom `Shape` counts as clear, unlike glass in a capsule or rounded rectangle, and so did a dark bar drawn on it. A 2% white fill in the same shape, behind the drag area, makes it clickable. Unit tests can't see this: check with real mouse events.
- `log` is a zsh builtin, so reading the system log needs `/usr/bin/log`.
- Glass can be checked on screen, with the maintainer's OK: host the panel in a borderless panel under the menu bar, make it the key window, let it draw for about a second, and capture that area with `screencapture -R`. Glass in a window that isn't key is drawn flat and gray, which made several captures misleading. Control Center opens through Accessibility by pressing the "Control Center" item that `MenuBarAgent` owns in the menu bar (System Events can't see it); wait about three seconds before capturing it.
- To compare with Control Center by numbers, put a window with a black and white checkerboard of 32-point squares behind both, at level `.floating`. Per square, read the white level, the black level, and the width of the edge to the next square: the 10% to 90% width divided by 2.563 is the blur's sigma. The backdrop's numbers were found this way.
- The window server's blur (`CGSSetWindowBackgroundBlurRadius`) only shows where the window's own pixels have an alpha of at least 2/255. It is all or nothing there, so a soft edge needs stacked windows, and every step between them shows as a line on text. The app used it until `CABackdropLayer` replaced it.
- To compare a tile's colour with Control Center, put a plain colour behind both and read the colour through a tile and in the gap beside it. The gap gives what the tile sees. Control Center's tile turns 0/0/0 into 13/13/13, 45/45/45 into 43/43/43, 90/90/90 into 73/73/73, 81/27/18 into 89/24/11, 85/54/18 into 84/46/0, 18/36/81 into 15/37/91 and 18/63/27 into 0/60/15 (percent, macOS 27).
- Inside a `GlassEffectContainer` the container draws the glass for every view in it. A filter such as `.saturation` on one of those views changes its content and not its glass, so it has to go on the container. A blend mode on a layer drawn over the glass does work on a single view.
- A filter on the content of a glass view cuts that content off from the glass. With `.saturation` on a tile's content, a text field's placeholder turned from light to dark gray.
- Glass in a window that isn't key can't be kept active from SwiftUI: setting `appearsActive` or `controlActiveState` in the environment changes nothing. It follows the window's `hasKeyAppearance`.
- A `GlassEffectContainer` makes every animated frame expensive: the panel's screen changes ran at 34 frames a second inside one and at 119 without, measured in an optimised build. Its spacing and glass identities made no difference.
- Glass is drawn again for every size it takes, so a `scaleEffect` on glass runs at about half the display's rate. Moving glass with `offset` or matched geometry is cheap.
- A SwiftUI animation that draws, such as an `AngularGradient` whose angle changes in a `TimelineView`, is rasterized on the main thread for every frame. A `CAGradientLayer` with a `CABasicAnimation` costs the app nothing while it runs.
- To measure smoothness, add a display link to the hosting view and count the gaps between its callbacks: a gap of two refreshes is a frame the main thread missed. Read the main thread's own processor time alongside it. Use an optimised build (`swift test -c release -Xswiftc -enable-testing`), and don't force `CATransaction.flush()` in the loop, which makes SwiftUI draw more often than the display refreshes.
- A test that shows the panel and waits in a loop holds the main actor, so the panel's own tasks, such as an answer arriving, never run. Call `await Task.yield()` in the loop.
- Clicks can be tested without moving the pointer: make `NSEvent.mouseEvent` values for the panel's window and hand them to `NSApp.postEvent`.
- `NSVisualEffectView.maskImage` ignores an image with only an alpha channel. Give it black pixels with the fade in their alpha.
- `gh` on this Mac has more than one account, and the active one may be a work account that can only read this repository. Then pushes and `gh variable get` fail with 403. Run them with the maintainer's account for that command only, `GH_TOKEN="$(gh auth token --user romanbitca)"`, rather than switching the active account.
- Don't check permissions by reading the panel's text through System Events: most of it isn't exposed. Read the `AUTHREQ_RESULT` lines in the `tccd` log instead.
- Liquid Glass can't be checked offscreen: `cacheDisplay` draws no glass, and any tinted glass blanks the whole bitmap. Real rendering needs a person looking at it, or Screen Recording permission.
- A backdrop made from `NSVisualEffectView` or from glass always shows a tint: a gray veil or card over a white app, a light one over a dark app. The maintainer rejected three such versions. A `CABackdropLayer` with only a blur filter on it has no tint, and fading its window fades the blur.
- A stroked `Capsule()` can draw a short stray line at each end: its corners are continuous by default, and they don't fit a shape that is all corner. `Capsule(style: .circular)` strokes cleanly. Filling is fine either way.
- A window's first text field takes the keyboard when the window is first shown, and SwiftUI then draws its focus. `makeFirstResponder(nil)` after showing gives the keyboard back to the window.
- `ImageRenderer` can't draw a `TextField` and shows a yellow box with a no-entry sign in its place. `cacheDisplay` on a hosting view draws it.
- The computer-use tools can't see OmanAI because it is menu-bar-only. Drive it with System Events (`click menu bar item 1 of menu bar 1` of process "OmanAI"), and allow for scripted clicks lagging under heavy CPU load.

---

## 2026-04-28 — Renderer `sandbox: false` (ESM preload constraint)

The preload script is emitted as ESM (`out/preload/index.mjs`) because `package.json` has `"type": "module"`. Electron 33's renderer sandbox does not load ESM preload scripts — combining `sandbox: true` with an `.mjs` preload makes the renderer fail to start (Electron exits silently shortly after window creation).

Workaround: `sandbox: false` in `webPreferences`. `contextIsolation: true` and `nodeIntegration: false` are still on, so the renderer cannot directly touch Node APIs.

To re-enable `sandbox: true` later, either: (a) emit preload as CommonJS (`.cjs`) by overriding electron-vite's preload output, or (b) drop `"type": "module"` from `package.json` and let everything default to CJS in main/preload. Revisit during P12 (distribution) when hardening.

---

## 2026-04-28 — better-sqlite3 ABI rebuild required after every install

`better-sqlite3` ships prebuilt binaries for Node, not Electron. With Electron 33 (different `NODE_MODULE_VERSION`), a fresh `npm install` followed by `npm run dev` would otherwise fail with a native-binding mismatch the first time the main process imports the module.

Workaround: `"postinstall": "electron-builder install-app-deps"` in `package.json`. This invokes `@electron/rebuild` against the configured Electron version automatically after every `npm install`.

If a fresh clone ever errors with "was compiled against a different Node.js version" / `NODE_MODULE_VERSION`, the postinstall didn't run (e.g. `--ignore-scripts`); fix with `npx electron-builder install-app-deps`. Will need re-running whenever Electron's major version is bumped.

