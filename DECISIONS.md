# Decisions

Append-only log of architectural choices. Never delete entries; supersede with new ones if needed.

---

## 2026-04-28 — Stack

- Electron over Tauri: Claude Code is stronger in JS/TS than Rust
- better-sqlite3 over Prisma or Drizzle: lightweight, sync API, fits Electron main process
- Whisper.cpp for local transcription, Deepgram for cloud option (later phase)
- Native Swift binary for Mac audio (ScreenCaptureKit), called via child_process
- Native C# binary for Windows audio (later phase, P11)
- React 18 + Tailwind + shadcn/ui for renderer
- Zustand for renderer state, IPC for renderer-to-main

## 2026-04-28 — Scope of v1

- Manual record button AND auto-detect, both supported
- No real-time transcription; post-meeting only
- No AI summary in v1; just transcript
- Multi-workspace; one SQLite file per workspace
- Google OAuth scopes limited to Calendar (read) and Drive (write)
- Audio stored locally; transcripts also pushed to Drive on user action
- Transcript can be pasted into Claude project chat or read via Google Drive MCP
- App name: oman
- Distribution: direct download from GitHub releases
- No encryption at rest in v1

## 2026-04-28 — Anti-decisions (explicitly out of scope for v1)

- No SOC 2, HIPAA, or audit logs
- No mobile companion app
- No team sharing or collaboration
- No web app
- No Linux build
- No real-time transcript
- No AI summary or chat with meeting

## 2026-04-28 — P1 implementation decisions

- `sandbox: false` in renderer webPreferences: preload is emitted as ESM (`.mjs`) and Electron 33's sandbox does not load ESM preloads (combo fails silently). `contextIsolation: true` and `nodeIntegration: false` remain on. Revisit during P12 hardening; tracked in KNOWN_ISSUES.md
- App ID `com.romanbitca.oman`: required by electron-builder; uses owner.appname reverse-DNS convention
- Mac `identity: null` in electron-builder.yml: skip code signing so unsigned local `dist:mac` builds work without a paid Apple Developer cert. P12 will wire real signing
- Tailwind v3 (not v4) and ESLint v8 with classic `.eslintrc.cjs` (not flat config): well-tested pairing with shadcn/ui CLI today; migrate when shadcn templates default to v4/v9
- Tray icon is a macOS template image (`image.setTemplateImage(true)` on darwin): black + alpha PNG auto-inverts to match the menu bar in dark/light mode
- App keeps running when the main window is closed (empty `window-all-closed` handler): the tray is the persistent UI; quitting only happens via tray menu or Cmd+Q
- External links from the renderer open in the system browser (`shell.openExternal` from a `setWindowOpenHandler` that returns `{ action: 'deny' }`): keeps the Electron window scoped to the app's own UI

## 2026-04-28 — P2 implementation decisions

- Workspace dir = `app.getPath('userData') + '/workspaces'`: Electron's `userData` already maps to `~/Library/Application Support/oman` on Mac and `%APPDATA%/oman` on Windows (driven by `package.json` `name`), so this matches the spec paths without hardcoding per-OS branches
- Migration strategy = `PRAGMA user_version` + an array of `(db) => void` callbacks, each step wrapped in a transaction. No `_migrations` table. Bumps are append-only — never edit a past entry, add a new one
- Workspace display name = the slug itself: schema has no separate workspace-name field and the spec doesn't ask for one. UI shows `personal`, `work-test`, etc. User-entered names are slugified (lowercase, alnum, dash-separated) before save
- `createWorkspace` auto-switches in the IPC handler: creating from the dropdown is a "make and use" action; a non-switching create would be a dead branch in v1
- Active workspace is **not** persisted across launches: every launch opens the oldest-by-creation workspace (i.e. `personal` unless deleted). Spec only mandates auto-create on first launch; persistence can be added later if it becomes friction
- WAL journal mode (`PRAGMA journal_mode = WAL`) on each workspace DB: better concurrency, standard for desktop SQLite. Adds `*-shm` / `*-wal` sidecar files; already covered by `*.db-shm` / `*.db-wal` in `.gitignore`
- `postinstall: electron-builder install-app-deps`: better-sqlite3 ships native bindings for Node, but Electron 33 has a different ABI. install-app-deps invokes @electron/rebuild against the configured Electron version. Without it, `import 'better-sqlite3'` throws `NODE_MODULE_VERSION` mismatch at runtime
- IPC surface lives at `electron/ipc.ts` with a single `registerIpc()` entry point; renderer-facing types (`OmanApi`, `WorkspaceMeta`) live in `shared/types.ts` so both sides import the same shape. `Window.omanApi` is declared globally in shared/types.ts

## 2026-11-10 — Pivot to a menu bar writing tool in native Swift

Supersedes the 2026-04-28 Stack and Scope entries for active work. The Electron meeting recorder is parked, not deleted.

- Product: macOS menu bar writing tool modelled on Apple's Writing Tools. All UI opens from the menu bar icon as a drop-down panel, plus a Settings window. Nothing appears in or near the text field being edited
- Stack: native Swift and SwiftUI, with AppKit for the status item and the non-activating panel. Chosen over Electron plus a Swift helper and over Tauri because reading and replacing text, the focus-safe panel and window capture are all Apple APIs. Mac-only for now; a Windows version would be a separate app
- Provider: Anthropic API key only. No Apple on-device model and no local models for now
- Model: Haiku 5.5 by default, selectable in Settings (Haiku 5.5, Sonnet 5.5, Opus 5.5). All requests use effort `low` for latency
- API: direct HTTPS streaming with URLSession, because Anthropic has no official Swift SDK. `anthropic-version: 2026-10-21`. Sonnet and Opus requests opt into server-side refusal fallback (`fallbacks: "default"`, beta `server-side-fallback-2026-07-01`); Haiku 5.5 has no server-side fallback
- Actions in v1: Proofread, Rewrite, user styles, free-text instruction, Compose. Summary, Key Points, List and Table are left out
- Refinements are stateless single-turn requests that carry the previous draft in the prompt, so no thinking blocks need replaying
- Style samples sit in a system block with a 1-hour prompt cache breakpoint, after the static rules and before anything that changes per request
- Storage: SQLite through GRDB at `~/Library/Application Support/oman/writing.sqlite`, one database with no workspaces. API key in Keychain, not in SQLite
- Layout: `mac/OmanKit` Swift package (OmanCore, ClaudeAPI, OmanStorage, SystemBridge, OmanUI) plus the app target in `mac/App`, generated with XcodeGen from `mac/project.yml`. The generated `.xcodeproj` is not committed
- Swift files use PascalCase per Swift convention. The kebab-case rule stays for the parked TypeScript code
- Signing: Apple Development certificate, so Accessibility and Keychain grants survive rebuilds. Developer ID and notarization only if the app is ever distributed
- Reading the selection: Accessibility API first, then a synthetic Cmd+C with the clipboard snapshotted and restored. Accessibility mode is not forced on in Electron apps, to avoid slowing them down; they use the clipboard route
- Replacing text: always a synthetic Cmd+V, because setting text through Accessibility silently fails in many apps and a paste keeps Cmd+Z working. The selection is re-checked first and nothing is pasted if it changed
- Screen context: only the window being written in, off by default, with a thumbnail of what will be sent. Downscaled to at most 1568 px on the long edge
- Privacy: storage stays local, but every request sends the selected text, the chosen style's samples and any context to Anthropic

## 2026-11-10 — Shortcuts, settings and Apple's on-device model

- Apple's on-device model is now an option next to Claude. This reverses "Anthropic only" from earlier the same day, at the user's request. It is free and local, takes text only, and has a 4,096-token context, so style samples are cut to about 4,000 characters. It gets its own plain-sentence prompt, because the tagged Claude prompt came back unchanged
- `ClaudeModel` is renamed `WritingModel`, since it now includes a non-Claude model
- Global shortcuts use Carbon `RegisterEventHotKey`, with no new dependency. None are set by default, so oman never takes a combination another app uses. Result shortcuts inside the panel have defaults
- Preferences are one JSON value in the `settings` table. Decoding tolerates missing keys, so older saved settings keep loading
- Settings use the same floating glass tiles as the panel, in a transparent window
- A pinned panel is a floating window: it can be dragged, stays where it is dropped, and the menu bar icon loads the current selection into it instead of closing it
- Password AutoFill heuristics are turned off for the whole app with `NSAutoFillHeuristicsEnabled`, because they froze the main thread walking SwiftUI's key views
- App icon: the `flow` concept, a rough line that becomes one smooth wave through a lens. Sources are in `design/icon/`
- Motion is smooth with no overshoot. Custom buttons replace the system glass button styles, which flex when pressed
- Settings is an ordinary opaque window so it can be dragged anywhere. Only the panel floats as bare glass tiles
- Distribution signing: Developer ID under the personal Apple Developer account, team S72639F3BR, using Xcode's cloud-managed certificate. `mac/scripts/release.sh` signs and notarizes through the account signed in to Xcode

## 2026-11-10 — Name, corner grip and a still Settings screen

- The app is named OmanAI everywhere a person can see it, including the app bundle. The bundle ID `com.romanbitca.oman`, the Keychain service, the `oman` database folder and the Swift module names stay, so permissions, the API key and saved styles carry over
- The pinned panel's drag grip is a dark curve with a thin glass border, wrapped around the top-right corner and concentric with the tile. The window's side margin grew from 18 to 30 points to hold it and its shadow
- Settings has no animation at all: no page fade, no sliding highlights, no press or hover fades, no window-open animation and no spinner. A hand-drawn switch replaces the system one, which animates its knob. The panel keeps its short fades

## 2026-11-10 — Open source, releases and automatic updates

Supersedes the earlier 2026-11-10 entries on how release builds are signed.

- OmanAI is open source under the MIT license
- Automatic updates use Sparkle 2, a new dependency. The feed and the zip are assets on GitHub Releases, so no server is needed. Updates download in the background and install when the app quits, with a toggle in Settings
- Only builds given a public key check for updates, so local builds and forks never update themselves
- Releases are built by GitHub Actions when a tag like `v1.2.3` is pushed. Signing uses a Developer ID certificate stored as a secret and notarizing uses an App Store Connect API key, so releases don't depend on an account signed in to Xcode
- The build number comes from the version, so 0.2.0 becomes 2000, because Sparkle compares it and it has to grow
- The Xcode project signs ad hoc by default, so anyone can build without an Apple account
- The Electron meeting recorder moved to the `archive/meeting-recorder` branch. It is still parked, and the plan to return to it is unchanged
- Every commit in the published history is attributed to the `romanbitca` GitHub account through its private no-reply address

## 2026-11-11 — Security review fixes

These follow a security review of the whole app and its release pipeline.

- Prompt tags carry a code that is new for every request, given on the first line of the message, so text being worked on can't close a tag or forge one. A writing style's tags carry a code taken from the style's ID instead, which never changes, so the cached system prompt stays identical between requests. Chosen over escaping `<`, which would change the text the model sees, including a `<3` in someone's messages
- A response is finished only when its stop reason is `end_turn` or `stop_sequence`. Anything else, including a stream that ends without one, is reported as cut off and never offered for Replace
- A result is cleaned before it is shown, so the panel shows exactly what will be pasted. Invisible tag characters are always removed. Other hidden characters (zero-width spaces, direction overrides) are removed unless the person's own text already had them. A trailing line break is removed unless the person's text ended with one. Emoji joiners and right-to-left marks are kept
- The Messages chip stays lit while context text exists, even with its editor closed. The screenshot preview shows the whole picture, up to 180 points tall, instead of a cropped strip
- A request waits for a screen capture that is still running. If the capture fails, nothing is sent and the panel goes back to where the reason is shown
- When the panel opens, only the clipboard's types are looked at. Its text is read when the Clipboard chip is pressed. Text marked as concealed or transient is never offered
- Reading a selection with ⌘C and pasting with ⌘V go through `ClipboardRoute`. A copy that arrives up to a second after the panel stopped waiting is undone. Pasted text is handed over lazily, so the clipboard is given back once the app has asked for it: never sooner than 500 ms, and at most 2 seconds later if nobody asks
- The synthetic ⌘C is never sent to terminals, remote desktops or virtual machines. The list is built in, in `SensitiveApps.swift`, with no setting for it yet
- Insert asks for a second press when the focused element is not the one from when the panel opened. Any paste into a terminal asks for a second press too
- ⌘C and ⌘V can't be assigned as shortcuts, because OmanAI presses them itself
- Showing what changed between the original and the result is left for later. It is a new feature, not a fix
- Sparkle checks an update's EdDSA signature before unpacking it (`SUVerifyUpdateBeforeExtraction`) and requires a signed feed (`SURequireSignedFeed`). The update key stays on GitHub, inside a protected environment. Signing the feed on the maintainer's Mac would be stronger and can come later
- The release workflow has three jobs: check, build and publish. Secrets live in a `release` environment that needs the maintainer's approval and only accepts `v*` tags. Build and publish each ask for approval, because they run on separate machines so that the build can't reach the update key
- GRDB and Sparkle are pinned to commits, and the workflows install one XcodeGen release by checksum
- Clipboard operations run one at a time. A second one waits for the first, so a double-click on the menu bar icon can't make two captures read each other's writes
- `mac/OmanKit/Package.resolved` is no longer committed. Xcode and `swift test` each rewrite it their own way, and both libraries are pinned to commits in the manifests
- The landing page is one static file in `site/`, with system fonts and no requests to anyone else, so it can be hosted anywhere and matches what the app says about privacy. Its hero is a scripted demo of the panel. It is not published yet
- The signing certificate is still imported with `-A` in the workflow. Any process on the runner could call `codesign` itself, so narrowing the key's access list would add little, and the change could not be tested without a release

## 2026-11-11 — Explain, smaller action buttons and spending

- A new action, Explain, tells the person how a reader will understand their selected text: what it tells them, what it asks of them, how it sounds, and anything that could be misread. Its answer is for the person only, so the result has Copy and Try again but no Replace, Insert or "Make a change" field. Try again asks for a fresh reading rather than a variation on the last one
- Explain is not a summary in the sense left out of v1. It checks the person's own text before they send it
- Explain sends the same context a rewrite would (pasted messages and the screenshot), so the text is read as part of its conversation. Like Proofread, it ignores the style, the output language and the standing instructions
- Explain has its own short system prompt, because the writing rules say the output is pasted straight back. It keeps the per-request tag codes and the rule that material inside tags is never followed. It answers in the language of the text. Apple's on-device model gets plain sentences with the same request
- Explain has an assignable global shortcut, like the other actions, with none set by default
- Proofread, Rewrite and Explain sit in one row of capsule buttons, 40 points tall with the icon beside the label, replacing the two 80-point cards
- Each Claude request records its date, the model that answered and its token counts (input, output, cache reads, 5-minute and 1-hour cache writes) in a new `api_usage` table, with the cost worked out when the request finished. No text is stored. Apple's on-device model is free and records nothing
- Costs use Anthropic's list prices for the global API, built into `ClaudePricing.swift` and read from the pricing page on 2026-11-11. Haiku 5.5 uses its higher rates for a prompt over 100,000 tokens, cached tokens included. A model ID that starts with a known model's ID is priced as that model, and an unknown one as the model that was asked for. Prices that change need a new release
- A request is recorded whenever the stream reported usage, including answers that were stopped or cut off, because those tokens are billed too. HTTP errors record nothing
- Settings has a Spending page: totals for today and this week, and bar charts for the last 14 days and the last 8 weeks, drawn with Swift Charts and with no animation. Weeks start on the day the person's region starts them

## 2026-11-11 — Apple's Writing Tools off inside OmanAI

- The panel and Settings turn off Apple's Writing Tools for their own text, with `writingToolsBehavior(.disabled)` on macOS 15 and later. OmanAI is a writing tool itself, and the system's floating Writing Tools button appeared beside selected text in the panel, where it could cover Back and take its clicks
- Back writes one line to the system log (subsystem `com.romanbitca.oman`, category `panel`) naming the screen it went to, and no text, so a Back that seems to do nothing can be checked against one that never arrived

## 2026-11-11 — The panel looks like Control Center

Supersedes, for the panel, "Custom buttons replace the system glass button styles, which flex when pressed" from 2026-11-10. Settings is unchanged and still has no animation.

- While the panel is open from the menu bar, a backdrop dims and slightly blurs the side of the screen it is on, fading out beyond it, as behind Control Center. It is a separate window that ignores the mouse, so a click beside the panel still reaches the app there and closes the panel. It goes away while the panel is pinned
- The backdrop is a behind-window blur (`NSVisualEffectView`, full-screen UI material, dark) with a gradient mask, under a black gradient at 22%. The blurred picture is laid over the sharp one at 75%, which keeps the blur slight. AppKit has no lighter blur radius
- With the theme set to Match system, the panel is dark, with white text, as Control Center is in light mode too. A theme chosen in Settings still applies
- Over the backdrop the tiles are clear glass. Pinned, or with a light theme, they stay regular glass, because dark text on clear glass over an unknown background could get lost. Tinted glass is never clear
- Buttons in the panel use Apple's interactive glass, which lights up under the pointer and flexes when pressed, at the maintainer's request ("as much close to native as possible"). Their labels no longer dim when pressed
- A chosen style and a context chip that is on are white with black text, as an "on" toggle is in Control Center, instead of purple
- Clear glass gets a 2% white fill in its own shape, because glass that adds no alpha to the window lets a click through to the app behind

## 2026-11-11 — No backdrop, frosted glass again

Supersedes the backdrop and clear-glass points of "The panel looks like Control Center" above.

- The maintainer installed 0.3.1 and found it looked very bad. Over a white app the backdrop came out as a gray veil across half the screen with no visible blur, and clear glass let the app's text show through the tiles. Both are gone
- Tiles are regular, frosted glass again. Kept from 0.3.1: the dark panel with white text when the theme is Match system, Apple's interactive glass on buttons, and white "on" chips

## 2026-11-11 — Matched against Control Center on screen

Supersedes "No backdrop, frosted glass again" for the panel's glass. Settings keeps frosted glass and no motion.

- With the maintainer's permission, the panel and the real Control Center were shown in the top-right corner and captured on four backgrounds: a white app, a dark app, a bright gradient and the desktop. The choices below came from comparing them side by side
- Tiles are clear glass, as Control Center's are
- The style and context chips sit together in one glass tile, as a Control Center module holds its toggles, so an app's text never shows between them. Inside it they are flat: translucent when off and solid white when on. Outside a tile an "on" chip is solid white too, because tinted glass turned gray over dark backgrounds
- A soft-edged blur built into the panel's window covers what is behind the tiles and fades out 22 points beyond them, in place of the blurred backdrop behind Control Center. It uses the `fullScreenUI` material in the system's light or dark mode. Control Center's backdrop is a pure blur, which no public API offers, and the public materials add a tint: over a dark app in light mode the panel sits on a light frosted card where Control Center stays dark. At less than full strength sharp copies of the app's text showed through, so the blur is always at full strength
- A click on the blur's soft edge closes the panel, as a click beside Control Center does, because the panel's window takes that click. A pinned panel has no blur, because it would cover the drag grip
- A disabled button in the panel dims only its label, as on macOS, instead of fading its glass

## 2026-11-11 — Backdrop and glass set by measuring Control Center

Supersedes the backdrop and glass points of "Matched against Control Center on screen" above. The maintainer rejected that version, a blurred card behind the panel, as a box that was not really transparent, and a wider band of glass tried after it because it blurred everything.

- Control Center was measured on macOS 27 with a checkerboard behind it. Around its modules it blurs what is behind by about 3 points and darkens it by 10%, with no tint: white becomes 90% and black stays black. The blur is full 45 points inside the modules' outline and gone 40 points outside. The darkening is full 34 points inside and gone 126 points outside. Through a tile, white is 73% and black 13%. `PanelBackdropLayout` holds these numbers
- The backdrop uses the window server's own blur, `CGSSetWindowBackgroundBlurRadius`, because no public material or glass blurs without tinting. It is a private call, the one iTerm2 and Ghostty use for see-through windows. It is looked up at run time: without it the panel keeps frosted glass and has no backdrop
- That blur is all or nothing inside a window's shape, so the soft edge is six nested windows whose small blurs add up to 3 points. A seventh window carries the darkening. None of them takes a click or covers the menu bar, and they follow the tiles as the panel changes height
- Tiles are clear glass with a 29% layer of 13% gray over it, which gives Control Center's 73% and 13% exactly
- Text to read or type stays on frosted glass: the result, the compose box, pasted context, setup and errors. Control Center shows no paragraphs, and long white text over a slightly blurred app is hard to read
- Pinned, with the Light theme, or with Reduce Transparency on, every tile is frosted. Pinned or with Reduce Transparency on there is no backdrop either
- Tiles are 12 points apart with a 26-point corner radius, up from 8 and 22, closer to Control Center's 13 to 14 points and its rounder modules

## 2026-11-11 — Tile colour and focus set by measuring Control Center

Supersedes the tile point of "Backdrop and glass set by measuring Control Center" above. The maintainer liked that version in general, but found the tiles too dark and not glassy enough next to Control Center, and saw the panel turn darker when it lost focus.

- Control Center's tiles were measured again, on plain colour fields. Grays follow the same law as before: through a tile, white is 73% and black 13%. Colours come out more vivid than what is behind the tile, about 1.25 times as far from gray. A red that reads 81/27/18 (red, green and blue in percent) behind a tile reads 89/24/11 through it. The gray layer over our glass did the opposite and cut colour by a third, to 72/31/23
- The layer over clear glass is now 30% of 13% gray drawn with a luminosity blend, so it sets a tile's brightness and leaves colour alone, and the panel adds a saturation boost of 1.25. Through a tile the panel reads 13, 44 and 73 on black, mid-gray and white, against Control Center's 13, 43 and 73. On red, orange, blue and green it reads 87/23/10, 80/46/0, 11/37/95 and 0/60/15, against 89/24/11, 84/46/0, 15/37/91 and 0/60/15
- The boost goes on the whole panel, not on each tile. The tiles share one glass container, which draws the glass for all of them, so a boost on one tile never reaches its glass. Frosted tiles get it too. Pictures that must keep their own colours, the app's icon and the screenshot preview, undo it for themselves
- Without clear glass there is no boost. Pinned, with the Light theme, or with Reduce Transparency on, the panel looks as before
- The panel keeps one look whether or not it has the keyboard. macOS draws glass darker and flat in a window that isn't key, and turns a tinted button gray. A pinned panel sits beside the app being typed in and is rarely key. The panel's window answers AppKit's `hasKeyAppearance` with yes. That method isn't in the public headers. SwiftUI's own switches for this, `appearsActive` and `controlActiveState`, were tried first and don't reach glass

## 2026-11-11 — A smooth panel: matched tiles, a cheap glow and a backdrop that fades

Supersedes how the backdrop is drawn in "Backdrop and glass set by measuring Control Center" above, and the glass container the panel's tiles sat in. The maintainer found a click laggy, saw a straight line where the blur began, and asked for a very fast and smooth animation.

- Everything here was decided by measuring: a counter of how many of the display's refreshes the main thread answers on time, and the share of a processor core in use, in an optimised build on a 120 Hz display
- The panel's tiles are no longer in Apple's glass container. With it a screen change ran at 34 frames a second; without it at 111 to 119. The container costs that much whatever its spacing, and whether or not tiles carry glass identities. Settings keeps its container, since nothing moves there
- A tile with an identity now moves and resizes into the tile with the same identity on the next screen, by matched geometry. The style and context tile has an identity too, so it slides instead of showing twice
- What is on the tiles swaps in 0.12 seconds while the tiles take 0.26 to settle. With one timing for both, the old and the new screen were readable on top of each other for most of the change
- The glow around the tile while Claude writes is a Core Animation layer that turns behind a still edge. Drawn by SwiftUI for every frame it kept the main thread 99% busy for as long as the answer took; now it is 1%. It looks the same, checked side by side
- The backdrop is one window with one layer, Core Animation's own backdrop layer with a blur whose strength varies from spot to spot, and the darkening over it. The seven stacked windows it replaces could only blur all or nothing, so their blur began in steps, each a visible line. The new blur measures half a point 30 points from the tiles and one point 14 points from them, as Control Center's does, and 3 points behind the tiles. It also fades in with its window when the panel opens, instead of appearing at once
- `CABackdropLayer` and `CAFilter` are not in the public headers. They are looked up at run time; without them, or before macOS 26, the panel keeps frosted glass and no backdrop. This replaces the private window-server call, which is no longer used
- The panel arrives with a fast fade and a drop of 8 points from the menu bar. Growing into place, as Control Center does, was tried and halved the frame rate while it played, because glass is drawn again for every size and only moved for a slide
- Closing stays immediate. Fading out would keep the keyboard in the panel for longer, and putting text back into the app depends on that hand-over

## 2026-11-11 — Templates and context are choices, and the panel hangs lower

Asked for by the maintainer after 0.3.3. Supersedes "The Messages chip stays lit while context text exists" in the security review fixes above.

- The panel's window hangs from the menu bar's lower edge, with the gap to the first tile inside it. The first tile starts 12 points below the bar, where Control Center's first module starts. It used to hang from the icon's own box, which ends 6 points above the bar's edge, so the first tile began 1.5 points under the bar
- A style chip only chooses the template. It no longer rewrites at once. Exactly one is chosen, and the first chip, As written, is no template: the person's own voice, as it shows in what they wrote. The maintainer picked the name from a short list
- Proofread, Rewrite and Compose use the chosen template. Explain never does, because it only reads
- Proofread with a template still only corrects, but takes the template's habits with capital letters and punctuation as correct, in both directions. It still sends no context, and the standing preferences still don't apply to it. With As written it works as before
- Rewrite with As written is told to keep the writer's own voice: their formality and their habits with capital letters, punctuation and emoji
- A style's global shortcut is an action of its own and still rewrites at once
- The template an app was last written in is remembered when it is used, not when it is chosen. After As written nothing is kept for that app, so its next panel starts on the default template from Settings, or on As written without one
- Screen, Messages and Clipboard are switches, and any of them can be on together. Messages on shows the box and sends what is in it; off hides the box and sends none of it, though the text is kept. Clipboard on reads the clipboard at that moment, shows all of it and sends it; off drops it. So only what is switched on is sent, and everything switched on is on show

## 2026-11-11 — As written, one line of templates, and a new menu bar icon

Chosen by the maintainer from proposals, after trying the preview.

- The first chip is named As written. It stays at the start of the row, with a thin line between it and the templates
- The templates stay on one line. When there are more than fit, the line scrolls sideways under a fade at its right end, and it opens scrolled to the chosen template. Wrapping made the panel taller with every template
- The Screen chip is the only control for the screen: it turns on and off like Messages and Clipboard. The picture that will be sent is still shown while it is on, because everything switched on is on show, but it no longer has a remove button of its own
- The menu bar icon is one wave drawn as a single stroke, the seventh of eight ideas shown. It replaces the app icon's shape traced down to menu bar size

## 2026-11-11 — Settings in macOS's own design

Chosen by the maintainer from two prototypes, a sidebar as in System Settings or tabs in the toolbar as in Safari and Mail: tabs in the toolbar, with macOS's own controls and their own motion. Supersedes "Settings has no animation at all" and the glass tiles Settings was drawn with.

- Settings is a window with a tab for each page in its toolbar: General, Writing, Styles, Shortcuts, Key & Permissions, Spending. About is gone. Updates are a section of General, and the version, the link to GitHub and Quit end that page
- Every page is a grouped form with the system's toggles, pop-up menus, segmented controls, text fields and buttons, in the system accent colour. None of the hand-drawn controls remain, nor the switch that kept them still
- The window is 600 points wide and as tall as the page it shows. It changes height from its top edge in 0.2 seconds when the page changes. A page taller than 620 points, or than the display leaves room for, scrolls instead
- A style is edited in a sheet. The box for a new message comes first and the newest message lands right under it, so adding several needs no scrolling. Try it is fixed at the bottom of the sheet, so a long list never pushes it out of sight
- Deleting a style asks first, in macOS's own alert with Cancel as the button Return presses, because a style and its messages can't be brought back. Before, one click on a bin deleted it
- The default style can be As written
- A shortcut that isn't set reads Record Shortcut. How a shortcut is recorded is unchanged, and recording stops when the page or the window is left
- The model is a pop-up menu. Choosing one that can't be used leaves the choice where it was and says why

## 2026-11-11 — Spending by period

Asked for by the maintainer: more than today and this week, such as this month, last month and all time.

- The Spending page has one period control: Today, This week, This month, Last month, All time. It sets the total, the chart and the list by model together
- The total comes with the number of requests, the tokens sent and received, and the average cost of a request
- The chart has a bar for each hour of today, each day of a week or month, and each month of all time, including those with nothing spent and those still to come. All time starts at the first request and shows at least six months
- By model lists every model ever used, most expensive over all time first, and keeps that list in every period, so the page stays the same height from one period to the next
- All of it is worked out from the stored requests when Settings opens or the page shows. Nothing new is stored

## 2026-11-11 — Apple's model is told to copy casing, not to use capital letters

- Proofread with a template on Apple's on-device model is told to "copy this person's casing and punctuation habits" and to "fix the typos in this text and change nothing else". The wording written that morning, "use capital letters and punctuation the way this person does", made the model answer in capitals throughout. It had not been released
- Seven wordings were run on the model itself, twice each on up to four texts, before choosing. The chosen one keeps a lower-case style lower-case and capitalises for a style that does

## 2026-11-12 — A website with documentation, on the maintainer's own server

Asked for by the maintainer: a richer site with recordings, examples and motion, a page that explains every button, a fuller README, and a Donate button.

- The site is static files in `site/`: a home page and `site/docs/`. No build step, no libraries and nothing loaded from anywhere else. Its one outside request asks GitHub for the latest version number, and it works without the answer
- It is served by nginx from `site/Dockerfile`, on the maintainer's Coolify server at oman-ai.romanbitca.com. Coolify builds it from `main` and deploys again when a file under `site/` changes
- The design is one dark page: large type, the app's own glass, and the app itself at work. A first version with a light body, a rounded display face and bordered cards was turned down by the maintainer as dated. The second was drawn after looking at how Raycast, Linear and Wispr Flow present Mac apps in late 2026
- The recordings and pictures are of the real app: its real panel and Settings, driven by the test harness over a made-up desktop with a stand-in chat window. Nothing in them comes from the maintainer's screen
- Every speed and cost on the site, in the docs and in the README is measured: averages over 11 short writing tasks at the Fast setting, through the app's own client, on 12 November 2026
- The response headers allow scripts, styles, pictures and recordings from the site itself only. That also blocks the analytics script Cloudflare tries to add to pages on this domain, so the page's statement that it has no analytics holds
- Donations take one address: the `data-donate-url` attribute on the home page's `body`. Until it is set, Donate leads to the support section, which says donations open soon. The maintainer plans a PayPal link

## 2026-11-12 — Proofread thinks first, and the app counts the habits itself

Made overnight by the assistant, while the maintainer was away, after measuring real answers. The first two points change what a person sees: Proofread is about a second slower on Haiku, and As written now keeps lower case. The maintainer read both the next morning and said to merge them and release them as 0.3.5.

What was measured: 17 kinds of short text, each asked several times of Haiku, Sonnet and Opus at Fast, Balanced and Best through the app's own client, with every answer graded by checks on its text. With the prompts of 0.3.4, 90 of 432 answers failed a check. Haiku at Fast, the default, failed 32 of 80: it left out apostrophes a template uses, spelled out "u" and "gonna", added "Best, Roman" to a proofread, opened an explanation with "You wrote this in English, so I'll answer in English", and answered a Romanian text in English. With the prompts below, 4 of 459 failed. On ten further kinds of text that were never looked at while the wording was tuned, 31 of 80 answers failed before and 1 of 80 after.

- Proofread asks Haiku and Sonnet for their highest effort whatever quality is set, opens with "This task needs care more than speed: think it through before you write", and is not told to answer at once. Haiku does not think at all at low effort, with or without that line, and without thinking it got about one proofread in four wrong whatever the wording. Thinking first it got none wrong in 80. On Haiku a short proofread now takes about 1.7 seconds, not 0.9, and costs about $0.0002, not $0.0001. Sonnet barely changes. Opus thinks at every effort and keeps the person's setting. Settings says under the quality control that Proofread always takes the time to check
- The app counts a template's habits and states them, instead of asking the model to work them out from the samples: whether sentences start in lower case, whether a message ends without a full stop, and whether apostrophes are written or left out. Asked to work that out while writing, the models got it wrong in about half of their answers. The count is in `WritingHabits.swift`. A list of English contractions without apostrophes (dont, cant, im) is only used when the samples are in English
- Proofread with As written goes by the text itself. Where most of its sentences start in lower case, the case of every letter and the sentence punctuation stay, and only spelling, grammar and missing apostrophes are corrected. Otherwise capital letters and punctuation are corrected too, so a missed capital in a formal email is put right. This supersedes "With As written it works as before" above: before, Haiku mostly kept lower case, Opus always capitalised, and some answers capitalised half of a message
- Chat shorthand such as u, thx or gonna stays in a proofread. It is wording, not a mistake
- The style block ends by saying the samples are the person's own messages and that the name they sign with is part of the voice. How to use the samples is said by each task. Told in the style block to match greetings and sign-offs, a proofread came back as an email with a sign-off added; told only to take "never their content or facts", Haiku signed emails "Best," with no name
- Explain is told that the panel shows every word, so it writes only the reading: no notes to itself, no restating or translating, nothing about the language. "You" is always the writer. It is told not to search for faults: for a plain request Sonnet and Opus had always found two or three, such as "by Friday doesn't say what time"
- Explain names the language to answer in. The app works it out on the Mac with Apple's language recogniser, and says nothing when the text is too short to tell. Nothing is sent anywhere for this
- The writing rules say to write the text once and never to start over or comment on the answer. This is a precaution: the one answer that did so under the old prompts was a proofread, which is now fixed at the root, and no rewrite or new text did it in about 500 answers
- `LiveWritingTests` keeps this measurement in the repository: 29 kinds of text with their checks, two of them with a picture attached as the Screen switch attaches one. It runs only when `OMAN_LIVE_KEY` holds a key, and fails when more than 1 answer in 20 fails a check
- The Spending chart's labels use Charts' aligned preset, which centres each under its bar and keeps the first and last on the chart. They used to start at the bar, which cut "29 Nov" off in a 30-day month and dropped the newest month's label from All time once there were more than twelve
- The website's container is built on nginx's stable line, pinned to the exact image by its digest. It had been built on 1.29, a line that stopped getting updates in April 2026. This one was deployed the same night, because the site is public

## 2026-11-12 — The website is light, with glass, and its header shows the app at work

Asked for by the maintainer after seeing the dark page: no black theme, a header with a video or a set of animations on its right, and more glass, the way Apple uses it. The rest of the page was to stay as it was.

- The page is light. Soft colour stays fixed behind it, and the menu, the cards, the tiles and the second buttons are sheets of glass that blur it as they scroll past. This supersedes "The design is one dark page" above
- The main button is the violet of the panel's own Replace button. Teal marks what is on or done
- The header has the words on the left and recordings on the right: the real panel close up in a slab of glass, one recording after another, with names to choose one and a button to pause. There are four, in the order of the list under Use cases: Rewrite, Proofread, Explain and Compose. Until 0.3.6 was filmed there were three, without Proofread
- The header's recordings are cut from the same raw footage as those under Use cases, cropped to the panel, so they are sharp at that size. The chat under the panel is drawn by the page from each recording's own texts, and changes on the frame where the recording pastes. The line under the recordings says which part is which
- With motion turned off, or without scripts, nothing plays and a still picture of the result is shown
- Settings is shown in its light pictures on the site and in the documentation. The README keeps both
- Style sheets and scripts are kept by browsers for an hour, so their addresses carry a number (`?v=3`) that goes up with each redesign
- The server's proxy no longer compresses what the site sends. It had gzipped the recordings too, and a gzipped file cannot be asked for in parts, which Safari needs before it plays a video. The site's own nginx compresses the text, as its config says. The setting is "Enable gzip compression" on the app in Coolify, now off. The recordings got new file names, because Cloudflare keeps the gzipped copies of the old ones for a week

## 2026-11-12 — Proofread shows what it changed, at once or when asked

Asked for by the maintainer: a way to see what Proofread changed, with a few ways offered to choose from. Four were drawn for them: marks in the text, highlights first, the original in a box above the result, and a list of changes. They chose the first two, and asked for both with a choice between them in Settings.

- The panel compares the person's text with the corrected one word by word, on the Mac, so nothing more is sent anywhere. The texts are cut into words, runs of spacing and single marks, and compared with Swift's `difference(from:)`. The code is `TextChanges.swift`
- Settings, under General, has "Show what Proofread changed". At once tints each changed word as soon as the result appears, and the header shows their count; clicking it shows the words they replaced, struck through just before them. When I ask keeps the result plain until Show changes is clicked
- At once is the default. The assistant chose it because it shows the changes without a click; the maintainer asked for both and named no default
- After a proofread the header shows this button where Show original was, and ⌘O does the same. It says "No changes" when nothing was corrected. When more than half of the words changed, counting both texts and in a text of at least 16 words, marks would cover everything, so Show original stays. Rewrite and Explain keep Show original, because their results are meant to differ from the text
- A word keeps its apostrophe, an emoji stays whole, and in scripts written without spaces between words, such as Japanese, Chinese and Thai, each character stands alone, so one corrected character doesn't mark a whole sentence. A change of spacing alone is neither marked nor counted. A word replaced by another counts as one change, and changed words next to each other count one each
- Replace and Copy deliver the corrected text, never the marks. While the old words are on show the text can't be selected, so a selection never mixes the two texts
- New words are tinted green, and old words are red and struck through. With Differentiate without colour turned on, new words are underlined too. VoiceOver reads each change by name

## 2026-11-12 — The website has 9h Digital's chat assistant

Asked for by the maintainer, who gave the code to embed.

- Both pages load the assistant from `ai-chatbot-staging.9hdigital.com`, with the site key the maintainer gave. The response headers in `site/nginx.conf` allow scripts and connections from that address, and still from nowhere else apart from the site itself and GitHub. This supersedes "nothing loaded from anywhere else" above
- The assistant asks its server for its settings and sends each chat there. It sends no cookies, and keeps a little of its own data in the browser's local storage. The footers say that what a visitor types into it goes to 9h Digital
- Its address is the assistant's staging server, which accepts requests from this site's address. A move to another server needs the new address in both pages and in `site/nginx.conf`
- Cloudflare's analytics script stays blocked

## 2026-11-12 — Dictation on the Mac, from a shortcut or the panel

Asked for by the maintainer, after the free dictation app Handy: light, words shown live while speaking, a choice of model and of language, every transcript to look back at but no old recordings, a separate shortcut for a long dictation rather than Handy's tap-or-hold on one key, the pill's position chosen in Settings, and dictation inside the panel too. They asked the assistant to decide the rest itself, so the choices below not named above are the assistant's.

- Three models, all on the Mac, so the sound never leaves it. Apple's speech model is the default. It uses SpeechAnalyzer: its newer `SpeechTranscriber` where that knows the language, otherwise `DictationTranscriber`, the model behind macOS's own dictation. On macOS 27 that is 68 languages, one at a time, and macOS downloads each language itself. Parakeet is Moondream's Parakeet Ultra, a post-training of NVIDIA's parakeet-tdt-0.6b-v3 (CC BY 4.0), run by FluidAudio: 25 European languages, which it works out itself and can't be told. Whisper is OpenAI's large-v3 turbo in Argmax's 626 MB Core ML build, run by WhisperKit: about a hundred languages, chosen or worked out. Parakeet and Whisper are downloaded from Hugging Face only when the person asks, into `~/Library/Application Support/oman/SpeechModels`, and Remove deletes their folder. This widens "no other model provider" to speech models that run on the Mac; nothing is sent to a speech service
- The language list follows the model, with Automatic first where the model can work the language out, as Handy does. Each model keeps its own choice
- Live words: Apple's model sends a guess at the newest words and settles them; FluidAudio decodes the last seconds again every second; Whisper reads the unsettled sound again each second, and all but its last two stretches then count as settled. Silence before anything is said is not given to Whisper, which tends to make words up for it
- Two global shortcuts, empty at first like the others: Hold to dictate, which puts the words in when the keys are let go, and Start or stop a long dictation. Global shortcuts now also report when their keys are let go. Escape cancels; it is taken as a shortcut only while a dictation runs, beside the others, so a held shortcut isn't disturbed. Cancel is always Escape, as in macOS's own dictation
- While the person dictates into another app, a glass pill shows the live words, the newest in view, with the app's wave moving with the voice and a check button to finish a long dictation. It hangs under the menu bar icon, or sits at the bottom of the screen when Settings says so. The bottom of the screen is the maintainer's choice and the one place something appears away from the menu bar; it is still nowhere near the text field. The pill never takes the keyboard, and the words are pasted at the cursor the way Insert pastes. When there is nowhere to paste they are copied, and the pill says so
- The menu bar icon's wave moves with the voice during a dictation, and clicking it finishes the dictation
- In the panel, the words go into the field being typed in, as they are said: "Describe your change", "Make a change…" or Compose's request. Each has a microphone button, and the shortcuts do the same while the panel has the keyboard. Escape puts the field back as it was
- Settings has a Dictation tab: model, its download with size, progress, Cancel and Remove, language, the shortcuts, where the pill shows, the microphone permission, Keep transcripts, and the transcripts with Copy and Delete. The microphone is the Mac's input, chosen in System Settings, Sound; the tab has no choice of its own, to stay short
- Kept transcripts are text only, in a `dictations` table: the words, when, how long, the model, the language and the app they went to. This supersedes "never its text" in the privacy decision above, for dictations alone, and Keep transcripts turns it off
- The app asks for the microphone with `NSMicrophoneUsageDescription`, and release builds carry `com.apple.security.device.audio-input`, which the hardened runtime needs. Apple's speech model needs no speech recognition permission
- FluidAudio 0.18.3 (Apache 2.0) and WhisperKit 1.1.1 (MIT, from `argmax-oss-swift`) are pinned to their release commits. FluidAudio is used with no package traits, so its voices, speaker separation and prebuilt text normaliser are not built in. That needs Swift tools 6.2, so OmanKit's manifest moves to 6.2

## 2026-11-12 — The dictation pill has two looks, chosen in Settings

Nine looks were drawn as moving mockups. The maintainer turned down the first four, asked for Done to sit outside the box with the words, then chose two of the next five, with Card changed as they described.

- Card: a row with the moving wave in a glass circle, the seconds in a glass capsule and, for a long dictation, Done in a glass circle at the far end; the words below it in a glass card. This supersedes the pill described in the dictation entry above, with its wave and check button inside the box
- Floating: the words float on a soft blur and darkening of what is behind, fading out at the edges, with no box; below them a glass capsule with the wave and the seconds, and Done beside it. The blur is the panel backdrop's tint-free one; on a Mac without it, only the darkening shows
- Done is only there for a long dictation; letting go of the keys finishes a held one. Escape still cancels, so neither look has a cancel button
- Settings, under Dictation, has Look with Card and Floating. Card is the default, being the one the maintainer liked first

## 2026-11-12 — Dictation: models that stream, a list to choose from, and Settings in parts

The maintainer tried a signed test copy with the microphone. It worked, but with Parakeet Ultra the first words came about 10 seconds after they were said, since FluidAudio's live mode for it decodes 11-second windows. They showed how Handy lists its models and settings, asked for the same kind of list, for the Dictation page in parts with a picture of each look, for the shortcuts to move to the Shortcuts tab, for a word list and for unloading the model, and for a cancel button beside Done.

- Two models that stream are added, both NVIDIA's, run by FluidAudio and downloaded from Hugging Face: Parakeet Unified, English only, which Handy uses (CC BY 4.0), set to answer 0.64 seconds behind the voice; and Nemotron Unified, in Parakeet's 25 European languages, told the language or working it out (OpenMDW 1.1), set to answer 1.12 seconds behind. Each latency is a separate download, and these are the tiers the library measures as best for the work they take
- Parakeet Ultra no longer uses FluidAudio's windows: while the person speaks it reads everything said so far again about every second, which it does more than a hundred times faster than speech, and once more at the end. Whisper keeps its own reading again of what isn't settled
- Settings lists the five models as Handy does: name, Live for the three that stream, a line about it, the person's own languages ticked where the model knows them, speed and size, with Download, its progress, and Delete. The person's languages are the ones macOS lists in Language & Region, so there is no setting for them. A click chooses a model; one still to download is downloaded first, then chosen. Deleting the chosen one goes back to Apple's
- Settings' Dictation page is in four parts, chosen at the top: Model, Look, Words and Transcripts. Look has a drawing of each look to choose from. The dictation shortcuts move to the Shortcuts tab, and the microphone to Key & Permissions with the other permissions. This supersedes the layout of the Dictation tab described above
- The person's own words, such as names, are written their way in what is dictated: a match ignores case, spaces and punctuation, a word of five letters or more also matches with a letter or two different, and up to three spoken words can make one. Apple's model and Whisper are also told to expect them. FluidAudio's own way of boosting words needs a further model, so it isn't used
- Remove filler words takes out um, uh and the like where they stand alone, and is on at first, as in Handy
- A downloaded model stays loaded for the next dictation and is unloaded after 5 minutes without one, to free its memory; Settings offers right away, 1 minute, 15 minutes, an hour and never. macOS looks after Apple's model
- Both looks get a cancel button beside Done for a long dictation; Escape still cancels either kind

## 2026-11-12 — Dictation starts at once, and the words arrive smoothly

The maintainer found the first dictation after launch slow, as if frozen, and asked for a loading sign, for the words to grow to about ten lines, and for words to arrive with an animation rather than pop in.

- Measured: the first time a downloaded model loads in OmanAI, Core ML prepares it for the Neural Engine, which took 23 seconds for Parakeet Unified. macOS keeps the result in OmanAI's cache folder, so every load after that, in a new launch too, took about 0.2 seconds. That first preparation normally happens at the end of the download in Settings, which now says Preparing meanwhile; the test copy met it at its first dictation because its models were put in place by hand
- The chosen model is loaded a few seconds after launch and whenever the model or its language changes, then unloaded after the time Settings gives, unless that is right away
- The microphone starts the moment a dictation starts, before the model is ready, so nothing said while it loads is lost; its words follow once the model is ready. Meanwhile the pill shows a spinner and "Getting Parakeet Unified ready…", with the model's name
- The words grow from one line to ten, and then scroll to keep the newest in view. This supersedes the three lines above
- Each word fades in from a slight blur and a little below its place as it arrives, and the area grows smoothly with them. With Reduce Motion on, words only fade in

## 2026-11-12 — Dictation with Option or Command alone, ten models in plain words, and the ✨ button

The maintainer asked for: Copy last transcript in Compose, more of Handy's settings, Transcripts first, a very light red cancel button, hold-to-dictate and the long dictation bound separately to Left or Right Option or Command, a model list that looks less like Handy's, more models, no speed bars that people can't read, a button that takes dictated words to the panel's Proofread, Rewrite and templates, and then a release with the website and documentation brought up to date. They asked the assistant to decide the rest, so the choices below not named above are the assistant's.

- Option or Command on its own: under each dictation shortcut in the Shortcuts tab, "Or hold a key on its own" and "Or tap a key on its own", each None, Left or Right Option, or Left or Right Command, beside the key combinations. OmanAI watches the keys through macOS's event monitors, which work with the Accessibility permission it already has. A hold starts 150 milliseconds after the key goes down, so a quick ⌥E stays a shortcut. Another key, Shift, Control or another Option or Command while it is down makes it part of a shortcut: nothing starts, and a hold that had started is thrown away. A press shorter than 0.35 seconds is a tap. With the same key for both, a tap starts a long dictation and holding it dictates until it is let go
- Four more models, each read again about every second like Parakeet Ultra, all downloaded only when chosen: Parakeet TDT v2, NVIDIA's English Parakeet (CC BY 4.0); Whisper Large v3, about a hundred languages (Apache 2.0, in Argmax's 947 MB Core ML build); Parakeet Redux, Moondream's smaller re-training of Parakeet v3 (CC BY 4.0, macOS 15 or later); Whisper Small (Apache 2.0, 216 MB). This widens the three models of the first dictation entry and the five of the later one to nine
- NVIDIA's Canary 1B v2 was tried and left out. FluidAudio calls its build a beta, it needs macOS 15, and the first time it loaded, macOS spent more than 15 minutes preparing it for the Neural Engine on an M1 Pro without finishing, while Settings would only have said Preparing. Its 25 languages are those of Nemotron Unified and Parakeet Ultra
- The list no longer copies Handy's: no language badges and no bars. The models sit in three groups, each with a line saying what it means: Live (Apple, Parakeet Unified, Nemotron Unified), Accurate (Parakeet Ultra, Parakeet TDT v2, Whisper Large v3, Whisper Large v3 Turbo) and Small (Parakeet Redux, Whisper Small). Each row has a round choice mark, the name, a line about it and one line of facts in words: how soon its words show, such as "Words as you speak" or "Words a moment later"; its languages as a phrase that names the person's own, such as "25 languages, including English but not Japanese" or "English only"; and its size. Download shows its percentage and then "Preparing…"; a downloaded model has a ⋯ menu with Delete Download; one that can't run here says "Needs macOS 15". The chosen model's language and when to free its memory now sit above the list. This supersedes the list "as Handy does" in the earlier entry
- Settings' Dictation page is in five parts, Transcripts first and on show when the page opens, then Model, Look, Words and Sound
- Taken from Handy's settings, as fits a writing tool: how many transcripts to keep, none, the last 10, the last 50 or all, which replaces Keep transcripts; a microphone of the person's choice, used while it is connected, otherwise the one in System Settings, which supersedes "the tab has no choice of its own" above; a sound when listening starts and stops, macOS's Tink and Pop; muting the Mac while listening, undone afterwards only if OmanAI did the muting; a space after the words; and Return or ⌘Return pressed after the words go in, never when they could not go in. All are off at first. Not taken: Handy's paste and clipboard options, translation to English, start hidden and its model-specific settings
- The ✨ button sits between Cancel and Done in the pill, for a long dictation into another app. It finishes the dictation and opens the panel with the words, as if they had been selected: Proofread, Rewrite, a template, Explain, or Compose with them as reference. They aren't in the app yet, so the result goes in at the cursor with Insert rather than replacing anything. The transcript is kept as usual
- Copy last transcript sits at the bottom left of Compose when there is one: the last dictation since OmanAI started, or else the newest kept transcript. It says Copied for two seconds
- The pill's Cancel button is the faintest red: red glass at 13% and a pale red cross. Done and ✨ stay plain glass
- The next release is 0.4.0, since dictation is a new part of the app

## 2026-11-12 — Spending shows the fixes put back beside what was spent

The maintainer asked for every bar on the Spending page to be split in two, the fixes applied to text and the money spent, with more details on hover, and for the page to be "even more advanced". They asked the assistant to decide the rest, so the choices below are the assistant's.

- A fix is a text OmanAI wrote that was put back into an app with Replace or Insert, with any model, Apple's included. Every text written is noted too, so the page can say how many of them were kept
- Each written text is kept as a row in a new `writing_actions` table: when, what for (Proofread, Rewrite, Explain or Compose), the model, the app's name and whether it was put back. Never its text. A change asked for, or Try again, is another text of the same kind; only the one put back counts as a fix. Claude's requests also note their kind, in a new `kind` column of `api_usage`, so cost can be split by action; requests from before have none and show as "Earlier requests"
- Each hour, day or month has a pair of bars: fixes put back in teal and money spent in the accent colour, side by side, each on its own scale. Money's is on the left and fixes' on the right, each labelled in its bar's colour and ending on a round number with a round middle, so a slow day's fixes still show beside a cheap day's cost
- Pointing at a pair highlights it and shows a card beside it, on the side with more room: the date, the fixes and texts written, the kinds written, the money spent with the requests, the cost of each model and the tokens. The card is drawn over the chart and never takes the pointer
- The two figures at the top, money spent and fixes put back, each with a square in its bar's colour, stand for the chart's legend. Below the chart come By action, By app (the six with the most fixes) and By model
- Fixes are counted from the release that brings this, called 0.4.1 in the page's note and the documentation; the number has to match the release that ships it

## 2026-11-12 — The model list says what Handy's says, in a look of its own, and Your words is redrawn

The maintainer found the list of plain words too simple, with nothing that stands out and no languages or speed to see. They asked for every element of Handy's list, in a design with nothing in common with Handy's. They also found the row for adding their own words poor-looking.

- Read from Handy's source, its list has per model:
  - a mark for the one in use;
  - the name with a Live icon;
  - an accuracy grade for each of the person's languages;
  - a speed level and the size;
  - a status line while downloading or loading;
  - stop and delete;
  - a legend of the scales.
- OmanAI's rows carry each of these:
  - a tile in the colour of the model's family with its symbol (Apple's, Parakeet, Nemotron, Whisper);
  - the name with Live and "Best for your languages" tags and an ⓘ;
  - Speed and Accuracy as five steps with a word under them, such as "Very fast" or "Excellent", beside the download size;
  - the person's languages as chips, ticked or crossed, and a globe button with how many languages it knows;
  - a status line while downloading: "Downloading 45% of 609 MB, then in use", then "Preparing for this Mac's Neural Engine". When the model can't run, the line says why;
  - "In use", or Use or Download, a stop button while downloading, and a ⋯ menu with its details and Delete Download.
- A ? over the list explains every step of Speed and Accuracy, what Live means and where the languages come from.
- The ⓘ opens everything about the model: who made it, its speed and how soon its words show, its accuracy, whether it is live, how it picks the language, the size, the macOS it needs, its licence, and every language it knows, with the person's tinted.
- Handy grades accuracy for each language from its own benchmarks. OmanAI has no such figures, so it rates each model once, from 1 to 5, from published benchmarks and its own tests, and shows for each of the person's languages whether the model knows it. Speed is rated from how soon the words show, as measured for the live models. The ratings are `DictationModel.speed` and `DictationModel.accuracy`.
- The suggestion is the fastest live model that knows every one of the person's languages and can run here: Parakeet Unified, then Nemotron Unified, then Apple's.
- Your words:
  - a field across the row with an Add button;
  - the words as tokens, each with a button that takes it out;
  - a count, and an empty state with examples.
  Several can still be added at once, with commas between them.
- Capsules in Settings have circular ends. Drawn with continuous ends, a thin line stood off each end.

## 2026-11-12 — Dictated words wait in the pill when nothing can take them

The maintainer asked whether OmanAI could notice when a dictation finishes with nothing that takes text under the cursor, such as the desktop, a list or a web page with no field, offer to copy the words or let them click into a field, and then go. They said yes to the design below, and asked the assistant to decide the rest; the choices not named in it are the assistant's.

- Right before dictated words are pasted into another app, OmanAI asks Accessibility what has the cursor in the app in front and sorts the answer three ways: it takes text, it clearly doesn't, or it can't be told. Words that can go in, or can't be told, are pasted as before. The rules are in `TextFocusRules.swift`
- Takes text: a text field, text area, combo box or search field, by role or subrole; anything else whose value can be set, apart from controls such as sliders and checkboxes, which covers text views of an app's own making and pages made to be written in, such as a mail being composed; and anything not named below that has a text range. A terminal's text area takes a paste although its value can't be set
- Clearly doesn't: the Finder's desktop, lists, outlines, tables, column browsers, rows and cells, a web page with no field in focus, the app itself when none of its windows has the keyboard, and buttons and other controls. OmanAI's own windows in front count too
- Can't be told: everything else. That includes an app that answers that nothing has the cursor, which the design asked for counted as clearly not: read on this Mac, Slack and the other Electron apps answered exactly that, and dictations into them would have waited instead of going in. Terminals, remote desktops and virtual machines are never asked
- A text range alone doesn't make a field: the Finder's desktop has one, for finding icons as their names are typed
- A password field counts as can't be told. A dictation made while one has the cursor goes in as before, but words that wait never go into one, because a click into it is for typing a password and Return could follow the words
- When nothing can take them, the words stay in the pill, which says "Click where these words should go", with × and Copy where the seconds and Done were. Copy copies them and closes the pill, × throws them away, and Escape cancels as before. The transcript is kept as usual, as soon as the words are ready
- While they wait, the app in front is asked again four times a second. As soon as a field that takes text has the cursor, in the same app or another, the words are pasted there, with the space after them and Return or ⌘Return if Settings says so, and the pill fades. An app that can't be told is never pasted into this way, since nobody chose it
- After a minute with no choice, the words are copied and the pill says "No field was chosen, so your words were copied." for a moment
- Accessibility is asked away from the main thread, so an app slow to answer never holds up the pill or the menu bar. Each question has the 0.25-second limit that reading a selection has
- While words wait, the dictation itself is over: the menu bar icon is still again and opens the panel, and the shortcuts start a new dictation. Either first copies the waiting words, so none are lost. Opening the panel also closes the pill, which under the menu bar icon would hang where the panel does

## 2026-11-12 — Paste in the pill, for words that wait

The maintainer tried 0.4.2. Words dictated with the Finder in front waited in the pill, as they should, but a click into an Electron app's message field didn't take them, and they had to press Copy and paste by hand. Electron apps answer that nothing has the cursor even while their own field has it, so they can't be told, and by the entry above waiting words never go into them by themselves. The maintainer's first idea had been to ask for the cursor to be put in place and then paste, and they asked for that as a button.

- The waiting pill has Paste beside × and Copy. A click into a field, then Paste, puts the words where the cursor is, with the space after them and Return or ⌘Return if Settings says so, and the pill fades. The pill never takes the keyboard, so the field just clicked keeps it, in any app
- Paste doesn't ask what has the cursor first, because the person has just chosen the place. A paste that can't be made copies the words instead, as after a dictation
- Where an app says what has the cursor, a click into a field still takes the words by itself
- The pill says "Click in a field, then Paste". "Click where these words should go" left no room for a third button and didn't mention Paste
- Paste's symbol is the one macOS's Edit menu shows for Paste, beside Copy's

## 2026-11-12 — While words wait, Electron apps are asked to say what has the cursor

The maintainer asked for a click into a field to take waiting words in Slack and the other apps that can't say what has the cursor, as it does elsewhere. With their yes, a test switched on those apps' accessibility support through `AXManualAccessibility`, the switch Electron offers apps that assist the person, while they clicked into each app's field. Slack and two other Electron apps then named their message field within about three seconds, and Arc did too. Chrome and another Chromium browser refused the switch.

- This narrows "Accessibility mode is not forced on in Electron apps" (2026-11-10). It is switched on only while dictated words wait for a field, only in an app in front that can't say what has the cursor, and only where the switch reads as off, so support that a screen reader or another tool switched on is never touched
- When the wait ends, however it ends, it is switched back off in every app OmanAI switched it on in
- Each app is asked once per wait. Terminals, remote desktops and virtual machines are never asked, as before
- An app whose switch can't be read, such as Arc, is left alone, so OmanAI never switches off what something else switched on. Chromium browsers that refuse it keep Paste
- A dictation made while such an app is in front goes in as before; nothing is switched on for it

## 2026-11-12 — The Lab, keys held together, and a cleaner pill

The maintainer tried 0.4.2 and asked for:
- round buttons in the pill;
- no Settings button in the panel's header;
- a dictation shortcut of keys held together, such as Right ⌘ with Right ⌥;
- a cleaner background behind the Floating look's words;
- in place of Settings when OmanAI is opened, a Lab with a few numbers (transcripts, fixes, how their English goes) and their transcripts.

The Lab opens from a right-click on the menu bar icon, whose menu holds Open Lab, OmanAI Settings and Quit. The rest is the assistant's.

- **The panel's header** keeps only its pin. Settings opens from the menu bar icon's menu, from the style chips' Create a style, and from the setup screens. Check for Updates leaves that menu; Settings' General page has Check Now.
- **Keys on their own become a chord:** one or more Control, Option or Command keys, left or right, held together. Control joins Option and Command for this.
  - In the Shortcuts tab, Record Keys takes the keys held and keeps the most that were held at once when they are let go. Esc stops recording, and the keys already chosen don't start a dictation while it records.
  - A chord counts only while its keys and no others are held. Shift, Fn or any other key makes the press a shortcut until every key is let go.
  - A chord that grows into another chosen one, such as Right ⌥ then Right ⌘ when both chords are chosen, hands over to the larger one.
  - Shift stays out of chords, since holding it to type capitals would start dictations.
  - Settings saved by 0.4.2 with a single key load as a chord of that key.
- **Opening OmanAI while it runs shows the Lab.** Settings had appeared because macOS brings back the app's window when an app is opened again, and OmanAI keeps its Settings window after it closes.
- **The Lab** is a plain macOS window. It has:
  - four figures: dictations, with words and time spoken; fixes put back, of all texts written; changes per proofread this week, against last week; and money spent this month and in all;
  - the last two weeks, day by day, as dictations and fixes put back;
  - "Your writing": for the last eight weeks, how many places a proofread changed on average, and the share of proofreads that found nothing to change;
  - the transcripts, with search, Copy, Delete, Delete All and how many to keep. They moved from Settings, whose Dictation page now has Model, Look, Words and Sound.
- **How the person's English goes** is measured without keeping any words. Each proofread notes how many places it changed, as its own count in `writing_actions`, migration v5. Fewer changes over the weeks means fewer mistakes in what they write. It works for any language, so the Lab calls it "Your writing".
- **The pill's round controls**, Paste from 0.4.3 among them, get an even white ring at 22%. In the maintainer's screenshot, the cancel button measured 70 by 68 pixels: lit from above, the glass's sides read darker than its top and bottom, and the circle looks a little wide.
- **The Floating look's words** sit on a stronger blur that fades out well beyond them:
  - blur radius 28 points, up from 14;
  - darkening 24%, down from 34%;
  - the fade starts a third of the way out and eases in and out, where it used to start halfway;
  - the blurred area reaches 30 points past the words' sides and 16 above and below;
  - the text's shadow is lighter.

## 2026-11-12 — OmanAI's own window replaces the Lab

The maintainer saw the Lab on their screen and turned it down: its name, what it said and how it looked. A page in Settings' grouped style and a dark glass one, both of the same layout, were turned down too, and they asked for research. The assistant looked at Apple's Journal on the Mac, Wispr Flow, Typeless, Paste and Flighty's Passport, and drew three directions. The maintainer chose the grid of bold tiles, then sent the home screen of another dictation app and asked for its map of the year, as GitHub draws contributions, without that app's sidebar. The rest is the assistant's.

- **The name:** the window is called OmanAI, and the menu bar icon's menu says Open OmanAI. Nothing is called the Lab any more.
- **The page** is light, with tiles in OmanAI's own colours, teal into blue with violet. It is not Settings' grouped form: plain grey rows were what was turned down. It has a dark form too.
- **A stretch of time** is chosen at the top: This week, This month or All time. It sets every tile.
- **The first tile** says how many words were spoken in the stretch, with dictations, minutes, and pages or time saved under the number. The stretch is drawn as OmanAI's wave: a day at each step of a week or month, and a week or month at each step of all time.
- **Two small tiles:** the streak, with this week's days as dots, and the speed in words a minute against typing.
- **The second row has three tiles, chosen by what there is to say.** In order of choice: fixes, by kind; Your English; where the person dictates, by app; time saved; and, until a proofread has been counted, an invitation to proofread. They are shown in one steady order, and one of them is in colour. When time saved has no tile it is said under the first tile's number.
- **Tiles follow what was ever counted, not the stretch,** so they don't come and go with every quiet week. Someone who never dictated gets their fixes as the first tile, and someone new is told how to start.
- **The year map** has a square for each day of the last 53 weeks, darker for more, in four shades set by the busiest day shown. It counts words or fixes. Pointing at a square says its words, the time saved and the date. Days before anything was counted are only outlined, and the card says since when it counts.
- **What is measured and what is worked out:**
  - measured: words, dictations, time, speed, the streak, the apps and the fixes;
  - worked out: pages, at 275 words each; "times typing" and time saved, against typing at 40 words a minute, the usual figure for an adult. Both say so when pointed at.
  - Your English is the count each proofread keeps of the places it changed, from this version on.
- **Every dictation is counted without its words,** in a table of its own, `dictation_counts`, migration v6: when, how many words, how long, which app. The Lab counted the transcripts kept, so keeping the last 50, or none, made its numbers wrong. Deleting transcripts leaves the counts. The table is filled once from the transcripts already kept.
- **A day counts for the streak** when anything was dictated or written on it. Until today is over, yesterday's run still stands.
- **Transcripts** are listed day by day under the map. Copy shows under the pointer, a click shows all of a long one, and a right-click deletes. How many to keep and Delete All are in the menu that says how many are kept. Search is in the window's toolbar, beside a button for Settings.
- **Money is left out.** It has its own page in Settings.
- **An app's icon** is found by the app's name, among running apps first and then in the usual folders, since only the name is kept with a dictation.

## 2026-11-13 — After a first look at the window: the chip stays chosen, and the microphone shows

The maintainer tried the window for five minutes in a test build with their own dictations and liked it. They asked for: rows that don't jump when Copy shows; the line of the first tile to follow the pointer, as the year map does; and search over the transcripts instead of in the toolbar. They also reported that the panel keeps going back to their Slack template instead of the chip they chose last, that the panel's microphone can hardly be seen and could be a round button, and that the shadow behind the Floating look's words draws too much attention, for which they want variants to choose from. They said to release once this was done. The rest is the assistant's.

- **A row of transcripts keeps its height.** Copy and the app's icon lie over the row's corner. Laid out in the row, the taller Copy button made a row of one line 4 points taller under the pointer, and every row below it moved.
- **The first tile's line follows the pointer.** The step under the pointer gets a mark, a thin line down from it, and a note beside it: when it was, and its words with the time saved, or its fixes. Days still to come say so. The note goes to the right of the mark where there is room and to its left otherwise, and never past the tile.
- **Search is in the heading of the transcripts**, beside how many are kept, so that what is found shows right under what was typed. The toolbar keeps Settings alone. The field doesn't take the keyboard when the window opens.
- **The chip chosen in the panel stays chosen.** This supersedes "The template an app was last written in is remembered when it is used, not when it is chosen" of 2026-11-11.
  - A click on a chip is remembered for that app at once, whether or not anything is then written with it.
  - As written is a choice like any template. It used to be stored as nothing, so an app went back to the default template, or to whichever template was used there before. The table that holds the choices can now name no template, migration v7, `app_style_choices`.
  - Writing with the chip the panel opened on stores nothing. Only a choice is kept, so a default changed later in Settings still reaches every app nothing was chosen in.
  - A template's shortcut is one rewrite and not a choice. It used to leave its template chosen for the app. The maintainer has a shortcut for their Slack template, and the two apps remembered on their Mac were both on Slack, so this may be what put their panel back on it; which of these causes it was could not be told from the data.
  - An app nothing was chosen in still starts on the default from Settings, as Settings says, and not on the chip chosen last in another app.
  - A choice is kept under the app's bundle identifier, under its name where it has none, and under one key for no app at all.
- **The panel's microphone is a round button.** On its own beside Write it is glass with the even ring the pill's buttons have, as high as Write. At the end of a field it is a flat patch on the field's glass. Its symbol is filled and in the text's colour, where it was an outline in grey.
- **The shadow behind the Floating look's words is not decided.** 0.4.4 has the lighter one from the entry of 2026-11-12, which the maintainer had only seen in pictures. Variants are to be shown on their screen before one is chosen.

## 2026-11-13 — The Floating look darkens only what is bright

The maintainer asked for less of a shadow behind the Floating look's words, with variants to choose from. Away from home, they agreed to the variants being shown on their screen if it wasn't locked, and left the choice to the assistant. This supersedes "The shadow behind the Floating look's words is not decided" in the entry above. The measurements are in KNOWN_ISSUES.md.

- **Only what is bright behind the words is darkened.** Each colour goes through one curve: white comes out as 0.55, a mid grey of 0.5 as 0.44, and what is darker stays nearly as it was. The even darkening of 0.4.4, by 0.24 everywhere, is gone.
- **The curve is Core Animation's `curves` filter, in a layer of its own under the blur.** `luminanceCurveMap` bends brightness the same way but on brightness alone, and turned the desktop picture's colours grey behind the words. As a second filter on the blur's own layer, the curve needed that layer faded as a whole, which weakened the blur.
- **White goes to 0.55, not 0.45.** 0.45 made white words easier to read over a white window, 4.4:1 against 3.4:1, but darkened every background more, which is what the maintainer wanted less of. 0.55 keeps white words above 3:1 over white.
- **The curve keeps its full strength out to 45% of the way to the oval's edge,** where the blur keeps it out to a third, and then fades out the same smooth way. So the words' longest lines stay over the darkened part.
- **The blur stays at 28 points, and the letters' shadow goes from 0.3 to 0.35,** which helps where the background is now lighter.
- **What changes, behind the words, from 0.4.4 to 0.4.5:**
  - over the desktop picture, brightness 0.48 to 0.53 and white words 4.2:1 to 3.6:1, so less of a dark cloud;
  - over a white window, 0.67 to 0.55 and 2.3:1 to 3.4:1, so the words can be read: here it is darker than before, on purpose;
  - over a dark window, 0.17 to 0.20 and 14.2:1 to 12.8:1, so less is darkened where nothing needed it.
- **Where a macOS lacks the filter,** the even darkening of 0.4.4 stands in.
- **The numbers sit together in `FloatingBackdrop`,** read from the environment, so variants can be drawn side by side with the same code as the app.

## 2026-11-13 — The website shows 0.4.5

The maintainer asked for the website to be updated and its recordings filmed again. The rest is the assistant's.

- **Dictation gets a clip in the header,** a fifth after Compose: words appear in the pill under the menu bar icon, then go into the chat drawn under it. It also gets a fifth use case, ✨ and a rewrite in the Work style, and a section of its own with pictures of the Card and Floating looks.
- **OmanAI's window gets a section** after dictation, with one picture of it and three short lists: words and time, what the writing needed, and transcripts. The picture shows made-up use, never the maintainer's.
- **Every recording and panel picture is filmed again,** so the panel on the site is the one people install: without the gear, with the chip memory and the round microphone of 0.4.4.
- **The docs follow 0.4.5:** a section for OmanAI's window, keys held together, words that wait for a field, Settings opened from the menu bar icon or the window, and transcripts kept in the window.
- **Old recordings and pictures are deleted** once nothing names them, and new ones get new names, because Cloudflare keeps a file for a week.

## 2026-11-14 — OmanAI is installed from a disk image

The maintainer asked for an installer like other Mac apps have, a direct download link on the website, and both kept up to date. The rest is the assistant's.

- **A disk image, not an installer package.** It holds OmanAI beside a link to Applications, over a picture that says "Drag OmanAI to Applications" with an arrow from one to the other. That is how Mac apps are usually installed, and it needs no administrator password and leaves nothing behind.
- **The picture is OmanAI's own,** light, with the website's soft teal, blue and violet, and drawn at 1x and 2x. Finder's path and status bars, which some people keep on, cover its bottom 60 points, so nothing there matters.
- **Every release makes one.** `release.sh` puts the stapled app into the image, then signs, notarizes and staples the image itself, so Gatekeeper accepts it before it is opened. The release carries it as `OmanAI-x.y.z.dmg` and as `OmanAI.dmg`.
- **One address for the website:** `releases/latest/download/OmanAI.dmg`, which GitHub always sends to the newest release's `OmanAI.dmg`. The site never needs a new link, and its script shows the version and size it gets from GitHub.
- **Updates keep using the zip.** The feed is made from a folder without the image in it, so Sparkle never offers the disk image.
- **dmgbuild lays out the window** by writing the `.DS_Store` itself, where scripting Finder needs a window on the screen and is known to be unreliable on GitHub's machines. It and its two helpers are pinned by version and hash, and installed into a throwaway folder for each build.

## 2026-11-13 — Quick fix: Proofread puts its corrections straight back

The second build in the research report on competitors: an option on a global shortcut that proofreads the selection and pastes the corrected text back over it without opening the panel, as Tidy, Raycast, Kerlig's headless mode and Fluent do. The maintainer asked for it to be built and for the choices to be made and recorded here.

- **An option on Proofread's shortcut.** The Shortcuts tab has a Quick fix switch right under "Proofread selection", off at first. With it on, that shortcut corrects the selection where it is and opens no panel. The panel's own Proofread button and every other shortcut are unchanged. With the panel open and holding the keyboard, the shortcut proofreads in the panel as before, as a dictation goes into the panel's field then.
- **Proofread only.** Templates' shortcuts don't get it, nor do Rewrite and Explain. A template's shortcut is a rewrite, and a rewrite changes the wording, while the people the report quotes accept a silent replace only for small edits. Explain is never pasted, and Compose has nothing to replace.
- **The template of the app still counts.** The proofread follows the template the app's panel would open on, the chip chosen there or the default from Settings, so a template's habits with capital letters, apostrophes and full stops hold as they do in the panel.
- **The same proofread as the panel's:** the same request, model and quality. A cut-off answer is never pasted, and the answer is cleaned as the panel cleans it before anything is pasted.
- **Pasted the way Replace pastes.** The selection is read again just before, and nothing is pasted if it changed. The paste is a ⌘V, so ⌘Z in the app brings back what was there, and the clipboard is given back afterwards.
- **Nothing is pasted when:**
  - nothing is selected: the alert sound plays, the icon shows an exclamation mark for 2 seconds, and nothing is asked of the model;
  - the proofread found nothing to correct, counted as the panel counts changes, so the text keeps any formatting a plain paste would drop;
  - the selection changed while it worked, or another app is in front by then, which isn't brought back to the front;
  - the proofread changed more than half of the words of a text of 16 words or more, the measure at which the panel shows the original instead of marks. A proofread shouldn't do that, so it waits for a look;
  - the app is a terminal, where the panel asks for a second press before a paste;
  - the request failed, or the key or the Accessibility permission is missing.
- **The menu bar icon:**
  - while it works, the wave rocks steadily from side to side, unlike a dictation's, which follows the voice. With Reduce Motion it stays still and faint;
  - done shows a check mark for 3 seconds;
  - nothing pasted shows an exclamation mark in a triangle. It stays until the icon is clicked, the panel opens, or another quick fix or a dictation starts, so a failure isn't missed;
  - VoiceOver reads the icon's state, and says how each quick fix ended.
- **One thing at a time.**
  - A second press while one works does nothing.
  - A click on the icon while it works stops it before anything is pasted, and opens the panel on the same text with Proofread running there.
  - Opening the panel any other way, or starting a dictation, stops it too, since its paste must not land in the panel. A paste already under way finishes.
  - During a dictation the shortcut only plays the alert sound. Words waiting for a field are copied first, as when the panel opens.
- **The last quick fix in the panel.** A click on the icon while its check mark or exclamation mark shows, or Show Last Quick Fix in the icon's right-click menu, opens the panel on it. It is the Proofread result screen, with the changes marked as Settings says and a line saying what became of it:
  - one that went in, or found nothing to correct, is only for reading. It has Copy, and no Replace, Try again or change, since its text is in the app already. The line says that ⌘Z in the app brings back what the person wrote;
  - one that wasn't pasted has Replace, which puts it in once the same text is selected again, and Try again and a change as after any proofread;
  - one that failed shows its error, with Try again.
  The panel itself gets no new row: the menu bar icon is where a quick fix shows, so it is where the way back to it starts.
- **Kept in memory only,** until OmanAI quits or the next quick fix ends, and never stored. Spending and OmanAI's window count it as they count a proofread from the panel: a text written, and a fix put back when it was pasted.
- **A missing key or permission keeps nothing,** so a click on the icon opens the panel, whose setup says what is missing.

## 2026-11-13 — The person's own actions, saved in Settings

Built for the next version from item 3 of the research report on competitors: instructions such as "Make it shorter" or "Turn into bullet points", written once and run on the selection from the panel or from a shortcut, as saved versions of the panel's Describe your change. The maintainer wants feature choices made and written down here, so the ones below are the assistant's.

- **What an action has:** a name, an instruction, and what becomes of its result: Replace or Insert, as with Rewrite, or only to read, as with Explain. It can have a global shortcut. None come with OmanAI: the list is the person's own, so the panel holds nothing they didn't choose.
- **Where they are kept:** a `custom_actions` table, migration v8, in the order they were made. An action's shortcut is kept with the other shortcuts in the preferences, under `custom:` and the action's identifier, as a template's is under `style:`. A result kind a newer OmanAI wrote, which this version can't name, is read as only to read, so nothing is ever pasted that the version can't account for.
- **Settings has an Actions tab**, between Styles and Shortcuts. Actions are listed as styles are, each with Edit…, and Add an Action… makes one called New action. The sheet has the name, the instruction in a box of its own, Result as two choices with a line saying what each does, and the shortcut. Every change is saved as it is made. Delete Action… asks first in macOS's own alert, with Cancel as the button Return presses, and the shortcut goes with the action. The shortcuts are also listed in the Shortcuts tab, after the templates'. Drawn off the screen, the eight tabs fit the 600-point toolbar, between 40 and 560 points.
- **In the panel, the actions sit on one line in a tile of their own, right under Proofread, Rewrite and Explain**, in the order they were made. The three buttons keep their size and place however many actions there are. The line scrolls sideways under a fade at its right end, as the templates' line does, and the tile shows only when there is an action to run. A chip has a sparkle, the panel's mark for an instruction, or reading glasses when the answer is only read, and its instruction shows under the pointer. The tile adds 64 points to the panel's height.
  - Not chosen: inside the row of Proofread, Rewrite and Explain, which would squeeze them; above them, under Describe your change, which would move them down for everyone with an action; a menu behind a button, which hides the actions behind a click; and the tile of template and context chips, where a chip only chooses and starts nothing.
- **An action whose result is pasted is sent as the rewrite that typing its instruction into Describe your change sends**, word for word: the chosen template, the context that is switched on and the standing preferences apply. Its result has Replace or Insert, Copy, Try again and Make a change, as Rewrite's has, and a result written from dictated words goes in with Insert.
- **An action whose answer is only read has rules of its own**, written like Explain's: the answer is for the person, shown in the panel, never pasted. It takes the context and the screenshot, but neither the template nor the standing preferences, since it is not written as the person. It answers in the language of the instruction unless the instruction asks for another, in plain text. Its result has Copy and Try again, and Try again asks afresh, as Explain's does.
- **An action without an instruction is left out of the panel**, its shortcut does nothing, and Settings says so under its name. An action needs a selection, as Rewrite does: with nothing selected its shortcut opens the panel in Compose and runs nothing.
- **Counting:** a text an action wrote is noted as "Your actions", a kind of its own on the Spending page, whatever its result. One that is put back is a fix, and OmanAI's window counts it among the rewritten ones.
- Apple's on-device model gets the same split in plain sentences: an action whose result is pasted is its rewrite with the instruction, and one to read asks for an answer for the person, with no template.
- `LiveWritingTests` has four cases for actions: bullet points to paste, a summary to read, an answer in the language of the instruction, and text that gives orders. They have not been run, because they need a key.

## 2026-11-14 — A new app icon: the menu bar's wave on blue

The maintainer asked for the app icon to match the menu bar icon, one white wave on a blue rounded square, and sent a picture of a white wave on slate blue. This supersedes "App icon: the `flow` concept" of 2026-11-10. The rest is the assistant's.

- **The wave is the menu bar icon's own curve.** `wave.svg` holds the path from `MenuBarIcon.svg` unchanged, 41 times larger and centred on its middle point, so the two icons are one shape. Its line is 2.4 where the menu bar's is 2, a fifth heavier, so that it still reads at 16 pixels. It spans about 64% of the icon's width.
- **The blue** runs from #5b7eac at the top to #36537c at the bottom: the slate blue of the maintainer's picture, about #4d6f9c to #3f5f8a, with a little more light and depth. As macOS draws it, the middle of the icon comes out at #476692, the middle of that range.
- **One group holds the wave, with glass and specular light on and a light shadow**, the way Icon Composer builds Apple's own icons. The line and lens layers of the old icon are deleted. Its sources stay in `design/icon/` with the other concepts.
- **The file asks for the blue to run from the top left to the bottom right, but macOS draws it from top to bottom.** Nothing in macOS 27 follows the direction of an icon's background gradient (see KNOWN_ISSUES.md). So the top is lighter and the bottom deeper, and the glass's highlight runs along the top.
- **One file serves macOS and iOS** (`"squares": "shared"`), so the iPhone app can use it as it is. It compiles for iPhone and iPad without a warning, and the Dark, Clear and Tinted looks work on both. In Dark the wave takes the blue, on black.
- **The website and the README show the same icon:** the favicon, which is also the README's picture, and the logo beside the name at the top of both pages. The favicon adds a soft light along its top edge and a shadow under the wave, as the app's glass has. The pages ask for `favicon.svg?v=2`, so neither Cloudflare nor a browser keeps showing the old one.
- **The picture shown when the site is shared is `og-2.png`:** the same layout, words and cards as before, with the new icon on blue instead of the old green. It has a new name because Cloudflare keeps a file for a week, and `og.png` is deleted, since nothing names it any more.

## 2026-11-14 — OmanAI on the iPhone

The maintainer asked for an iPhone version that does everything OmanAI does now, opened, dictated into and proofread from, with a design like the Mac's and as easy to use. The choices below are the assistant's.

- **One package for both.** The iPhone app is a second target in `project.yml`, `OmanMobile`, built from the same `OmanKit` as the Mac app. It reuses the panel's, dictation's, the window's and Settings' view models whole, so a change to how a proofread or a dictation works reaches both. What only a Mac has is behind `#if os(macOS)`: the status item, the floating panel, global shortcuts, keys held on their own, the pill, Accessibility, the picture of the screen, opening at login and Sparkle.
- **iOS 26 and later,** for Liquid Glass, which the Mac panel's look follows, for SwiftUI's new tabs, and for Apple's on-device model and SpeechAnalyzer, which need it anyway.
- **The same bundle identifier as the Mac app,** `com.romanbitca.oman`, so both are one app to Apple and can share one iCloud container.
- **Four tabs.**
  - **Write** is the Mac panel's own screens, with a box on top in place of the selection, since iOS lets no app read or change another app's text. The box takes typed, pasted or dictated text. A result's main button is **Use**, which puts it back in the box for the next step, and Copy takes it away.
  - **Dictate** has one large microphone button. The words show as they are said, as in the pill, and are copied when the dictation ends. Proofread and Rewrite open Write on them.
  - **Home** is OmanAI's window: the counts, the map and the transcripts.
  - **Settings** is the phone's own grouped list, with the Mac's choices except the ones only a Mac has: the model and key, how long Claude thinks, the language to write in, the rules, how Proofread shows its changes, styles with Try it and the default style, actions, dictation, Spending, iCloud and About. Remember the last style in each app is left out, since the phone has no other apps; Write keeps the last style chosen in it.
- **The look:** the panel's glass tiles over a soft teal, blue and violet background, the Mac's glass buttons and chips, and the system's tab bar, which iOS 26 draws as glass.
- **What the system bridge does on the phone:** writing into another app becomes copying, the Accessibility permission counts as given since there is none to ask for, the microphone is asked for through `AVAudioApplication`, and the start and end of a dictation play the system's own sounds.
- **Not built, and the next steps for getting text in and out without copy and paste:** a share extension, a keyboard, Shortcuts actions, a widget or a control in Control Center.
- **Not in the App Store.** It is run from Xcode, signed with the person's own team from `mac/Signing.xcconfig`, which git ignores (see docs/IPHONE.md). The simulator needs no signing.

## 2026-11-14 — Syncing through iCloud

The maintainer asked that the person may, or may not, connect their Apple Account and sync everything through iCloud. The choices below are the assistant's.

- **Off until the person turns it on,** with a switch on each device: in Settings, General on the Mac, and in Settings on the iPhone.
- **What syncs:** the styles, the actions, and the settings that belong to the person: Quality, the language to answer in, the instructions, the default style, whether each app remembers its style, how Proofread shows its changes, the dictation words and whether filler words are taken out.
- **What doesn't:**
  - The API key stays in each device's Keychain. It is a secret, and sharing it through iCloud Keychain would need the Mac app and the iPhone app in one keychain group, which a Developer ID app only gets with a provisioning profile.
  - Transcripts and counts stay on each device, in this version. They are the largest data and the most private, and the window counts what was done on that device.
  - What belongs to the device stays there: the writing model, since Apple's model runs on some devices and not others, the dictation model and its language, the theme, the panel, shortcuts, the pill, the microphone, sounds, and the style last chosen in each app.
- **How:** Apple's CloudKit sync engine, `CKSyncEngine`, in a zone of its own, `OmanAI`, in the private database of the person's iCloud, in a new package target, `OmanSync`. Each style and each action is a record, and the settings are one. What the person wrote is in CloudKit's encrypted fields; only the dates of changes are plain.
- **When both changed, the newer change wins.** A style or an action is taken whole. Settings are weighed one field at a time, so a change to one on the iPhone doesn't undo a change to another on the Mac. At the same date, iCloud's wins, so the second device takes on what the first sent.
- **A setting changed before anything was noted beats one still at its default.** Without this, a new iPhone turning syncing on after the Mac would have nothing to tell its defaults from the Mac's choices, and could undo them.
- **A deletion is followed, unless the other device changed the style or action since;** then the change brings it back. Deletions made while syncing was off are sent when it is turned on.
- **Each change and its date are noted in `sync.json`, beside the database,** whether syncing is on or not, by stores that stand in front of the database's. The database is unchanged. The same file keeps the sync engine's state and the parts of each record iCloud needs.
- **Changes are fetched** when OmanAI starts, when it comes to the front, and every five minutes while it runs. On the iPhone, iCloud can also tell the app, which has the remote notification background mode.
- **Signing out of iCloud keeps everything on the device** and forgets what was learnt from that account. Another account signing in gets everything sent again. When OmanAI's data is deleted from iCloud, syncing stops on each device rather than sending it all back.
- **Only builds signed for the container can sync.** CloudKit stops an app that asks for a container it isn't entitled to, so the container's name comes from the build setting `OMAN_ICLOUD_CONTAINER` through the Info.plist, and is empty unless set. Without it there is no switch and CloudKit is never touched. The iPhone app sets it from `Signing.xcconfig`. The Mac's Developer ID build needs a provisioning profile with iCloud, which only the maintainer can make (see docs/ICLOUD.md), so releases don't sync yet.

## 2026-11-16 — Notes for each release, and the installer's arrow in the icon's blue

The maintainer said yes to releasing 0.4.6, and asked for its version to show on GitHub and for the installer to look good, with a small instruction to drag OmanAI to Applications.

- **Each release can have notes of its own,** in `docs/release-notes/<version>.md`, written for the people who use OmanAI. The publish job gives them to the GitHub release, and the app's update window shows the same text. Without them it falls back to GitHub's generated notes, which list the pull requests merged since the last release: 0.4.6 reaches `main` by fast-forward, so those would have been empty.
- **The installer keeps its picture:** "Drag OmanAI to Applications", a line on what to do next, and an arrow between the two icons. The arrow now runs from the slate blue of the new icon into the blue of the Applications folder, where it ran from teal to violet. The soft teal and violet corners stay, as on the website. Also tried: the corner behind the title in the icon's slate blue, which made the picture look grey.
- The window was checked by building the disk image, reading its layout back, and drawing it with the app's and the folder's real icons, without opening Finder.

## 2026-11-16 — An instruction comes first, and the pill switches models

The maintainer made an action asking for five words, ran it on dictated words from the pill's ✨, and found the result came back about as long as the text. They also asked for a quick way to switch between the speech models already downloaded, from the pill, behind a setting. The choices below are the assistant's.

- **A rewrite with an instruction says the instruction comes first.** The rewrite task told the model to keep the text's meaning "and roughly its length", even when an instruction, typed into Describe your change or saved as an action, asked for five words. Haiku then gave back the whole text, six times in six for the maintainer's own action, and one answer named the conflict. With an instruction, the task now says to rewrite as the instruction asks, to keep a number of words, sentences or lines exactly, and to follow another length or a form such as a list even if that leaves most of the text out. Without an instruction, nothing changed.
- **An instruction is thought through first, as a proofread is.** With that wording alone, Haiku without thinking wrote seven to twelve words when asked for five, in about half its answers. Asked for its highest effort it failed once in thirty, with half the answers back within about two seconds instead of one. So a rewrite with an instruction and every action, whether its result is pasted or only read, ask Haiku and Sonnet for their highest effort whatever quality is set. Opus thinks at every effort. Settings' Writing page and the docs say so where they said it of Proofread.
- **The pill shows the model listening, in a chip after the seconds, when more than one model is ready.** A click shows the ready models in place of the words, the one listening ticked, each with how soon its words appear, and choosing one switches. In the Card look the chip is in the top row; in the Floating look it is beside the capsule with the seconds. The list opens in the pill itself rather than in a menu: the pill never takes the keyboard and sits at the level of menus.
- **Switching while listening keeps the words.** The old model finishes the words it heard, they stay first, and the new model listens from there; its words follow on screen and in what goes in. Done, ✨ or the key let go during the switch puts in what was heard and doesn't start the new model. Cancel throws it all away. The chip shows only once the microphone listens: starting again with another model while the first start was still under way could leave two sessions on the microphone. The choice is stored as the dictation model, so it stays for the next dictations, as a choice made in Settings would.
- **Settings has "Switch models from the pill", under Dictation, Model, on by default.** With one model ready the chip never shows, so someone who keeps to one model sees nothing either way. Turned off, it also skips asking each model whether it is ready when a dictation starts.
- **Names short enough for the chip:** Apple, Parakeet, Nemotron, Parakeet Ultra, Parakeet v2, Whisper Large, Whisper Turbo, Parakeet Redux and Whisper Small. With ten minutes on the clock and all three buttons, the longest are up to seven points too wide for the Card's row, so they may shrink to 85%.

## 2026-11-17 — "Copied" at the top of a result, for two seconds

The maintainer sent a screenshot of a result with an arrow from the "Copied" line under the text to the top bar, and asked for it to show there for a few seconds.

- **Copy says "Copied" in the result's top bar, beside the pin, for two seconds,** with a checkmark that fades in and out. It no longer adds a line under the text, so Replace, Copy and Try again stay where they are. Two seconds matches the app's other Copied marks: Copy last transcript, and Copy on a transcript in the window.
- **A line already under the text stays when Copy is pressed,** such as "Hidden characters were removed from this result." Before, Copied took its place; taking it away now would move the buttons up.
- **A new result, Back, or the panel opening again clears it,** so Copied never stands over text that wasn't copied.
- Replaced and Inserted, which a pinned panel shows under the text after putting a result in, stay where they are: the request was about Copied.

## 2026-12-15 — The window shows the last few transcripts, with Show More

The maintainer reported that the window's list of transcripts, 229 of them, lagged, and asked for the last 5 with a way to show more, and a setting for how many. The details are the assistant's.

- **Only the transcripts on show are laid out.** The window draws the newest 5, then a "Show 5 More" button in the look of the menu beside the search. Each press adds as many again. All transcripts are still read, so the count beside the search and the search itself cover every one.
- **A search looks through all of them** and shows the first 5 it finds, with Show More for the rest. Changing the search starts again from 5.
- **Opening the window starts again from the first few.** Coming back to it from another app keeps what was shown, so a list someone opened up doesn't close while they look elsewhere.
- **Settings, General, has "Transcripts shown" under "OmanAI's window": the last 5, 10, 20 or 50, 5 by default.** There is no "all", which would bring the lag back; Show More reaches every one. A change shows the next time the window becomes the front window. A saved count that isn't one of these falls back to 5.
- The rows stay in the page's own scroll view rather than a lazy list: with at most 50 at first, laying them out is cheap, and the page keeps scrolling as one.

## 2026-12-15 — Three open choices for the next five features

The maintainer asked for the open choices in "OmanAI next five features" to be decided rather than asked. The choices below are the assistant's.

- **Tidy what I say is on by default.** A pass nobody turns on helps nobody. It starts with As written, so the person's own habits, lower case included, are kept; it runs on Apple's model where Apple Intelligence is on, otherwise on Claude when a key is saved, and with neither it stays off and the Words page says why. Terminals start on As said. The raw words are one click back for four seconds, and the transcript keeps both texts. This supersedes "Off at first" in the report.
- **The last take is kept for one minute,** in memory only, so it can be heard again by another model from the pill's chip. The sound is never written to disk, and it is gone after the minute, after the next take, or when OmanAI quits. "The sound is never kept" in W12 still holds for anything stored.
- **"Write it in" is allowed, as a choice the person makes on a dictation key.** The 12 November decision against translation stays for everything OmanAI does by itself: Proofread, Rewrite, Explain, Tidy and Automatic never change the language of the text. Only a key the person set to "Write it in" another language writes in that language, and the pill's tag says so during the take.
- **Dependabot watches the website's nginx image,** once a month, and opens a pull request when a newer image than the pinned digest is out. The pin stays, so nothing changes until that pull request is merged, which redeploys the site and so waits for the maintainer.

## 2026-12-15 — Say a change (W16)

The maintainer asked for the next five features to be built and for the assistant to decide the details. W16, Say a change, is the first. These choices are the assistant's.

- **A section of its own in Settings, Shortcuts: "Say a change",** with a shortcut, keys held or tapped on their own, and "Show the change before it goes in" (on by default). Nothing is set at first, so nobody's keys change. Keys belong to one row only: choosing for Say a change keys already set for Hold to dictate or Long dictation takes them from that row, and the other way round.
- **Hold to talk, let go to write.** Holding the shortcut reads the selection and opens the pill with a chip showing how many words are selected (the app and first line on hover); what is said goes to Claude when the key is let go. With nothing selected, the chip says it will write at the cursor and the words are a request for new text. Tapping the shortcut starts a long change, finished with Done, another tap, or the key again.
- **The change waits in the pill.** It shows the result with the changes marked as the panel marks them, a count of what changed, and Keep mine, Open in panel and Replace (or Insert). A tap of the key, up to 350 ms, is Replace; holding it longer says a further change to the result, which the request sends as a refinement of the last answer. Esc, or Keep mine, puts nothing in. With "Show the change before it goes in" off, it goes straight in, except in a terminal and for actions that are only read.
- **Naming an action runs it, only when that is all that was said.** "Proofread", "proof read", "correct", "fix" and "fix the spelling" are Proofread; "rewrite", "explain" and the name of one of the maintainer's actions run those, with "please", "now", "it", "this" and the like around them ignored. The maintainer's own actions are matched first. Anything longer is an instruction, so "proofread the second line only" is an instruction, not a Proofread.
- **Nothing but the selection and the words is sent.** No text around the selection and no screen, as with a rewrite from the panel. The style is the one last used, as in the panel.
- **A change is not saved as a transcript.** The words are an instruction, not dictation; the result is recorded as a writing action, so Spending counts it as it counts the panel's.
- **Putting it in is guarded as a quick fix is:** if another app has come to the front nothing goes in and the pill says so, with Copy, and in a terminal Replace needs a second press. A change that didn't go in stays in the pill with Copy.
- **The menu bar icon shows the change's state,** as for a quick fix, and its menu gains "Show Last Change" beside "Show Last Quick Fix". A click on the icon while a change waits opens it in the panel. Pressing the quick fix shortcut while a change is shown beeps instead of starting a second job.
- **"With text selected, Hold to dictate says a change",** under Hold to dictate, off by default. When on, Hold to dictate checks for a selection once it has started listening and turns into Say a change if there is one.

## 2026-12-15 — Tidy what I say (W17)

Built on the decision of the same day that Tidy is on by default. The details below are the assistant's.

- **A tidy is a proofread made for speech.** It takes out fillers, false starts and doubled words, keeps only the corrected version of a self-correction, turns "new line" and "new paragraph" into layout, makes a list said as first, second, third into a numbered list, and punctuates. It never rewords, shortens, answers or adds, and keeps names, numbers and links. With a style it follows the style's habits with capitals, apostrophes and full stops, as Proofread does; with As written it uses ordinary capitals unless the words are all in lower case. No preferences, context or screen are sent, as with Proofread. It is a task of its own, so the Spending page counts it as "Tidy what I say".
- **It thinks first, as a proofread does.** On Haiku, 18 answers to six cases all passed, half within 1.7 seconds. Not tried without thinking: a tidy does more than a proofread, which got one in four wrong without it.
- **Claude tidies with Haiku, whatever model the panel uses.** Speed comes first, and a slower model would often miss the four-second limit. Apple's model is used where Apple Intelligence is on, unless Settings says Claude; "Automatic" is the default.
- **Three words or fewer go in as said.** There is little to tidy and the tidy would cost a second.
- **The guards:** no answer in 4 seconds, an error, an empty answer, or a tidy that changed more than half the words of a text of 16 words or more (Quick fix's rule) puts the words in as said, and the pill says why for four seconds. Apple's model refusing a language or a text says "Apple's model couldn't tidy it".
- **The choice for each app is kept in the preferences**, under the same key the panel uses for its style. Without one, an app starts on the panel's style for it, or As written; terminals start on As said. A style deleted since falls back the same way. The tag over the words shows it while the words are heard; clicking it lists As said, As written and the styles, as the model chip lists models. Once the tidy starts, the tag reads "Tidying in Friends…" and can't be clicked.
- **As said takes the tidy back by selecting it, not with ⌘Z.** OmanAI checks through Accessibility that the cursor still sits right after the pasted words with nothing selected, selects them and pastes the words as heard. Anything typed since, another field, another app, or an app that can't say, copies the words as said instead. After Return was pressed, it only copies, since a message may have gone. Taking it back doesn't change the transcript, which already keeps both texts.
- **"Show the tidy before it goes in" (off) keeps the tidied words in the pill** with what changed marked, and ×, As said and Put in. Nothing is saved until one is chosen; Esc puts nothing in.
- **The transcripts table gains one column, `heard_text`,** filled only when what went in was tidied. Nothing in OmanAI's window shows it yet, since another session is changing the transcripts list; "Show what I said" waits for that.
- **Not tidied:** the panel's fields, the pill's ✨, which sends the words as heard to the panel, and Say a change.

## 2026-12-15 — OmanAI in the Shortcuts app (W20)

The maintainer asked for the next features to be built and the details decided. These choices are the assistant's.

- **The Mac half only.** The iPhone app lives on the `iphone` branch (PR #29), which isn't merged, and the plan's iPhone parts (a Control Center control, the Action button, a Live Activity) also wait on how that app ships. They are left for after #29.
- **Six actions, in the app target:** Proofread Text, Rewrite Text, Run Action, Explain Text, Dictate and Get Last Transcript. Each returns text, and none opens the app or the panel. The logic is `ShortcutRunner` in the package, so the iPhone app can use it later; the intents themselves stay in the Mac app, where Xcode extracts their metadata.
- **Model: As in Settings by default,** with Apple's model as the other choice on each writing action. Apple's model needs no key and sends nothing. The panel's rule that everything sent is shown first can't hold here, since a shortcut runs without a window; the docs say so, and the Spending page lists these requests under the app name "Shortcuts", not as put in.
- **The menu bar icon shows the work,** as for a quick fix: it rocks while one works, then a check mark or an exclamation mark for three seconds. Errors go back to Shortcuts, which shows them, rather than waiting in the panel.
- **The request is the panel's:** the style chosen, the Settings for quality, language, instructions and the person's spellings; no context or screen. A proofread notes how many places it changed.
- **Dictate** opens the pill for a long dictation, without ✨, and on ✓ hands the words back to the shortcut, fillers removed and the person's words spelled their way, but not tidied, since the shortcut can Proofread next. The transcript is kept, under Shortcuts. A model and a language code can be given for that take only. × or Esc stops the shortcut with an error; a dictation already running makes it fail at once.
- **Get Last Transcript** gives the last dictation's words, or after a restart the newest kept transcript.
- **No Siri phrases yet:** the actions are found in Shortcuts and Spotlight by name. Phrases can come once they have been tried.

## 2026-12-15 — Words that learn (W19)

The maintainer asked for the next features to be built and the details decided. These choices are the assistant's.

- **Learn from my fixes is on, as Ask first.** It watches only after the person's own dictation, for a minute, only the field the words went into, and keeps nothing; nothing is learned without a click. Without asking and Off are in Settings, Dictation, Words.
- **What is read:** after a paste into another app (not after Return, which sends the message, and not the panel's fields), OmanAI reads the field that has the cursor through Accessibility, then reads it again twice a second. The watch ends when the field loses the cursor, its app is no longer in front, the minute ends, or another dictation starts. Password fields, terminals, remote desktops, virtual machines and apps that don't say what has the cursor are never read. Fields over 200,000 characters are not compared.
- **What counts as a fix:** the text before the words must be unchanged; text typed after them is allowed. Comparing word by word, a run of one to three words replaced by one to three words is a fix when the spellings are close (at least half the letters the same, by edit distance) or differ only in capitals and spaces. Not a fix: a new word that is ordinary English in lower case (macOS's spelling dictionary), a capital at the start of a sentence, a number, or a word already known with that hearing. One sighting is enough, since nothing is learned without a click.
- **What is learned:** the new spelling joins Your words, and what was heard is kept with it. A hearing is always written the person's way from then on, however different, so "Tony" becomes "Toni" although four-letter words don't match by closeness. A word typed in another case gives way to the new spelling. Undo removes a word learned only from that fix, or only the hearing.
- **The offer** takes the pill's place as one row: a book, the capsule "Learn “Toni”? Heard as “Tony”" (or "Learn 2 words? Toni, kubectl"), Cancel and Learn. It fades after eight seconds, and stays while the pointer is on it. Found during another dictation, it waits until that one is over. Without asking shows "Learned “Toni”" with Undo for four seconds.
- **The writing tools keep the spellings,** on by default: Proofread, Rewrite, Tidy, Say a change, the quick fix and the person's actions name the words of Your words that appear in the text, up to 50, in the task, telling Claude or Apple's model to write them exactly as given and never correct them. Only those in the text are named, so a long list costs nothing and suggests nothing.
- **Paste a List…** takes words one to a line or between commas, and "heard → written" lines (also -> and =>). They are not marked as learned.
- **Not built:** Always Write It As… in OmanAI's window waits for the transcripts list, which another session is changing; and the line saying how many words a model reads, since neither Apple nor WhisperKit says where its limit is.

## 2026-12-15 — The language beside the model (W18)

Built on the decisions of the same day that the last take is kept for one minute in memory, and that "Write it in" is a choice the person makes on a dictation key. The details below are the assistant's.

- **The chip reads model and language, such as "Whisper Turbo · RO",** and shows when there is a choice: another model ready, or more than one language to choose for the model listening. With Automatic it reads "Auto" until the model says which language it hears; only a limited Whisper says so today. The transcript keeps the language heard.
- **The list puts languages first,** as capsules 26 points tall, the one chosen white with black text: Automatic where the model can work the language out, then the person's languages the model knows, in Language & Region's order, then "Other…", a menu of the rest. Below, the ready models, each with a grey line naming which of the person's languages it knows (its pace where it knows none). A language Apple's model hasn't downloaded is greyed with "Download in Settings", since switching to it would stall.
- **A language switched in the pill is kept for that model,** as Settings keeps it, and a model switched keeps its own language. During a take started with an extra key, a switch lasts for that take only, and a new model keeps the key's language if it knows it.
- **Automatic is limited to the person's languages by default, for the Whisper models only.** Whisper's own detection is asked with every other language's score left out, on each reading until three seconds have been heard; the language then stays for the take, so a take that changes language part way needs the chip. Parakeet can't be told a language, and Apple's model listens for one at a time, so the setting shows only for Whisper. "Every language" leaves Whisper as before.
- **Up to four more dictation keys,** in a "More dictation keys" section of Settings, Shortcuts. Each has a language and a model (the ones downloaded), a shortcut and keys on their own, and Write it in. A new key starts on Hold to dictate's model and language. Holding dictates until it is let go; a tap, under 350 ms, starts a long take and another tap finishes it. Keys on their own belong to one row, as before.
- **Write it in uses the tidy,** with the model chosen under Dictation, Words, even when Tidy is off, since the person asked for it on that key. As said can't write in another language, so it becomes As written for that key, and the tag reads "As written, in English". Every word may change and a short take is written all the same, so the three-word floor and the "changed too much" guard don't apply. With no model to write with, the words go in as said and the pill says why. The model is told the language's English name.
- **The last take's sound is kept in memory for a minute** only when it can be used: its words went into an app, the chip is on, and another model is ready. The pill then stays four seconds with "Hear again", a menu of the other models, and holds while the pointer is on it. The menu bar icon's menu offers the same for the minute. The other model's words take the place of the first ones through Accessibility, as As said does, or are copied after Return or when the cursor has moved; they are tidied the same way, and the kept transcript is replaced by them. The sound is dropped after the minute, at the next take, or when OmanAI quits.

## 2026-12-15 — OmanAI's window redesign (W21, step 1 of the meetings build)

The maintainer chose direction A, quiet tiles, and asked for both layouts with a picture of each in Settings. The details below are the assistant's.

- **Quiet tiles:** every tile is a white card on #F5F5F7, with one accent, blue (#1B66C9 light, #4C93F0 dark). The first tile is white too, its line in the accent; the one second-row tile in colour is gone. Figures are SF Pro, not rounded. The line stops at today, with a dotted line for the days to come. The streak's days are accent dots, with a ring on today. The year map's shades go from pale blue to the accent, for words and fixes alike. The iPhone's Home shares these tiles, so it changes the same way.
- **Pages:** Home and Dictations. Home's list is now "Recent Dictations", with PR #33's limit (Settings, General, now "Dictations shown") and Show More on the left of a line, "5 of 229" on the right. The Dictations page lists every transcript that matches its search, laid out lazily, with the search and the keep menu beside its title. Each page starts without a search.
- **Layouts:** Sidebar, the default, is AppKit's split view with the system sidebar, the sidebar button and the period control (Week, Month, All Time) centred in the toolbar while Home shows. Tabs puts Home and Dictations as a centred control in the toolbar, and the period control goes back beside Home's title. Both toolbar controls are native segmented groups, so macOS 26 draws them in glass by itself; no page or card uses glass. In the sidebar layout Home's title has the days it covers on the right, such as "14 – 20 December".
- **Switching** happens at once from Settings, General, OmanAI's window, Layout: two small drawings, the chosen one with an accent ring. The page area keeps its width: the window grows or shrinks by the sidebar's 200 points, within the screen.
- **Left for step 2:** Meetings, folders, New Folder and the Record button. The layout is the Mac's own setting and doesn't sync.

## 2026-12-15 — Meeting recording, folders and copy (W22, step 2 of the meetings build)

The maintainer asked for meeting transcripts close to Granola's, without summaries: chat for each meeting, folders and fast copy. Their answers: calls are mostly Google Meet, sometimes Teams, rarely Zoom, with headphones and the Mac's microphone; English only; macOS 14.4 or later is fine for meetings; transcribe after the call, with live text as a setting; a window at the bottom right when a call starts, configured in Settings; only the text is kept, never the sound; no reminder to ask for consent. The details below are the assistant's.

- **The call window is the one window OmanAI opens by itself.** It breaks the rule that all UI opens from the menu bar icon, at the maintainer's request. It never takes the keyboard or activates OmanAI, floats on every Space and over full-screen apps, and sits at the bottom right by default, or under the menu bar icon as a row of capsules (Settings › Meetings › Where to ask). An offer stays until the call ends or Not Now; "Recording started" stays 6 seconds; Transcript ready and No transcript stay 20 seconds. When a call starts: Ask Me (default), Record Right Away, or Do Nothing.
- **Noticing a call:** every 2 seconds OmanAI lists the processes using the microphone through Core Audio (macOS 14.4). Zoom, Teams, Slack, FaceTime and Webex are in a call whenever they use it. A browser counts only while one of its windows is titled as a Google Meet or Teams meeting, read through Accessibility, which OmanAI already has. A call is over 30 seconds after its app stops using the microphone, so a restart of the app's sound or a bad moment on the line isn't the end; a recording of that call then stops by itself. The meeting is named from the window title, or "Google Meet call" until a title is found, when it is renamed.
- **What is recorded:** two files of 16 kHz, 16-bit mono WAV in Application Support/oman/Recordings/<meeting>: the microphone as "You", and the call app's processes (a Core Audio process tap, re-checked every 5 seconds for new helper processes) as "Others". With no call, as from the Record button, and until the call app has played a sound, the second side is everything the Mac plays except OmanAI. Each side is lined up with the recording's start by writing silence, so the times match. The first recording asks macOS for System Audio Recording. A side that can't be recorded is named on the recording page; if neither can, nothing is kept.
- **The sound is deleted once the transcript is saved.** It is kept only when the transcript fails, for Try Again, and is deleted with the meeting. A recording cut short by a quit or a crash is repaired and written at the next launch, or marked "The recording was lost" when its sound is gone.
- **Turns are You and Others** until names come in step 5: a pause of 1.5 seconds starts a new turn, and a turn that has run a minute ends at its next full stop, so long talk reads in paragraphs. Times are from the meeting's start.
- **Parakeet TDT v2 writes every meeting,** whatever model dictation uses: it is the most accurate English model OmanAI has, and gives word times. It downloads (465 MB) when the first recording starts, so it is usually ready by the end of the call, and unloads after the delay set for dictation models. Not measured yet: how long an hour of talk takes to write.
- **Live text** (off by default) reads each side every 10 seconds once at least 4 seconds have built up, cut at the quietest tenth of a second near the end so no word is cut in two, and skips silence. It doesn't wait for the model's download. At the end the whole recording is written again, so live text never becomes the transcript.
- **Copying:** Copy Transcript copies the title, the date with the times and the app, then each turn as "[04:12] You: …". Its menu has Copy Without Times and Copy Text Only, the words alone. Each turn has its own Copy, and a row of the list copies the whole transcript. The text can also be selected.
- **Folders** are flat, in the order made. In the Sidebar layout they are listed under Meetings with counts and a New Folder button; in Tabs they are chips over the list. Renaming and deleting are in their context menus; deleting a folder keeps its meetings, in All Meetings. A meeting is moved from its page's menu. Search on the Meetings page covers names, apps and the words of transcripts.
- **Record is in three more places:** the window's toolbar (it turns into Stop with the time), the panel (a row under Compose) and the menu bar icon's menu. While recording, the menu bar icon is a red capsule with the time.
- **Settings › Meetings is a ninth tab,** so the Settings window is 660 points wide (600 before). These settings stay on each Mac and don't sync. On macOS older than 14.4, the tab and the Meetings page say that recording needs 14.4.
- **Not in this step:** talk time, Resume, Coming Up, the Ask bar and chat (step 3), the calendar (4), speaker names (5), export and sync (6), screen pictures and MCP (7).

## 2026-12-15 — Chat per meeting (W23, step 3 of the meetings build)

The maintainer asked for a chat for every meeting, and no summaries. The details below are the assistant's.

- **Only that meeting goes to Claude:** its title, when it was and its turns with times, as the transcript is copied, in the system prompt with a 5-minute cache mark, then the chat so far and the question last. Nothing from other meetings, and nothing else from OmanAI. A question left without an answer, as when it was stopped, isn't sent again.
- **Claude only, through the person's API key.** Apple's on-device model holds about 15 minutes of talk, so it is never offered. Haiku 5.5 by default, at low effort; Sonnet 5.5 or Opus 5.5 in the Ask bar's menu or Settings › Meetings › Chat model, which are the same setting. It stays on each Mac, as the other meeting settings do.
- **Answers cite times in square brackets,** such as [01:22], exactly as the transcript writes them. The app shows each as an accent-coloured link, without the brackets; clicking it clears the transcript's search, scrolls to the turn said at that second and lights it for 3 seconds. A time inside a long turn finds that turn.
- **Answers are plain text,** with lines starting "- " drawn as a list. The prompt asks for no other Markdown, so nothing shows a stray symbol.
- **Chats are kept with the meeting** in a table of their own, and deleted with it. A meeting can have several: New Chat starts another, and the clock button lists the earlier ones by their first question, newest first, with Delete This Chat. Opening a meeting shows its newest chat, folded down to the Ask bar.
- **The panel sits under the transcript,** which scrolls clear of it. It is as tall as its messages, up to 340 points. Stop keeps what was written so far; a failed answer isn't kept, and Try Again asks the same question.
- **Cost** shows on the Spending page as its own kind, Meeting chat.
- **Not in this step:** dictating a question with the microphone button drawn on board 5, chats in iCloud sync and in the backup file (step 6), and screen text in the chat (step 7).

## 2026-12-15 — Meeting transcripts exported to a folder (first part of step 6 of the meetings build)

The maintainer asked for export of all meetings or chosen folders, as Markdown without the chat, into a folder such as Google Drive's, with no Drive sign-in. The details below are the assistant's.

- **Settings › Meetings › Export transcripts:** Off (default), All Meetings or Chosen Folders, with a Choose… button for the folder and a switch for each meeting folder under Chosen Folders. These settings stay on each Mac.
- **One file per meeting,** named like "2026-12-15 14.00 Pricing review with Northwind.md", with slashes and colons made dashes. Inside: the title, the date with the times, the length and the app, then each turn as "**[01:22] You:** …". No chat, no pictures. Talk time and people come with step 5.
- **A meeting in a folder of OmanAI's goes into a subfolder of that name.** Two meetings that would share a name get " 2", " 3".
- **A file is written once its transcript is ready,** and again when the meeting is renamed or moved, or its folder renamed: the old file is removed, unless it was changed by hand since. Deleting a meeting in OmanAI leaves its file. A ledger beside the database, MeetingExport.json, keeps each meeting's file and a fingerprint of its text, so a run writes only what changed. Choosing another folder writes everything there again.
- **Runs happen off the main thread:** at launch, when a transcript is ready, after a rename or a move, and when these settings change. When the folder isn't there, as Google Drive's while Drive isn't running, Settings says so and a run is tried again every 5 minutes.
- **Not in this part:** the backup file (Export Data… and Import Data…) and iCloud sync of meetings and chats, which are the rest of step 6.

## 2026-12-15 — Claude Code reads the meetings through MCP (first part of step 7 of the meetings build)

The maintainer wants no summaries in the app; Claude Code summarizes through MCP when asked. The details below are the assistant's.

- **A helper inside the app,** `OmanAI.app/Contents/MacOS/omanai-mcp`, built from the package's `omanai-mcp` executable and the `OmanMCP` library, and copied in by the app target. Claude Code starts it with `claude mcp add omanai -- <path>`; Settings shows that line for the copy of OmanAI that is running, with Copy.
- **It speaks MCP over standard input and output,** one JSON-RPC message a line, with no SDK: initialize, ping, tools/list and tools/call. It answers with the protocol version the client asks for when it knows it, else 2025-11-25.
- **Four tools, all reading:** list_folders, list_meetings (by folder name or id, from and to days, a limit), search_meetings (words in titles and turns, with up to five matching turns each) and get_transcript (the meeting as the export file writes it). get_screen_text waits for screen pictures.
- **It opens the database read-only** and never migrates it; a read waits up to 5 seconds while OmanAI writes. It is opened afresh for each tool call, so new meetings and the switch take effect at once. OMANAI_DATABASE names another database, for tests.
- **Off by default:** Settings › Meetings › Claude Code access. While it is off, every tool answers with an error that says where to turn it on.

## 2026-12-15 — Talk time (W26)

- **Talk time is the length of a side's turns,** so pauses count for no one. Shares are whole percents that add up to 100 (largest remainder). The side that talked most comes first; on a tie, You.
- **Shown only for a ready meeting with turns,** as one line of names and one bar in the accent's shades, between the heading and the transcript. The export file's header gets the same numbers.

## 2026-12-15 — Backup file (W24, second part)

The maintainer asked for a backup file with checkboxes that never holds the API key, and an import that merges and skips duplicates. The details below are the assistant's.

- **One file, "OmanAI 2026-12-15.omanai", JSON:** a format name, a version, when and on which Mac it was made, and each chosen table's rows column by column. An older OmanAI skips columns it doesn't know; a newer file version is refused with a message to update.
- **Seven parts:** settings, styles, actions, dictations (with their counts), meetings and folders (with turns), chats, spending (usage and actions). The template last chosen in each app stays with its Mac. Screen pictures join when they exist. The API key lives in the Keychain and has no part.
- **Import skips what is here by id,** so a file imported twice adds nothing; spending rows, which have no id of their own, match on time, model and cost. A turn or chat whose meeting isn't here is skipped; a meeting whose folder isn't here goes in no folder.
- **Settings replace this Mac's** and are unticked in Import Data… until chosen. Styles, actions and settings go in through the same stores as an edit, so iCloud sends them like any change.
- **The file is read before importing** to show each part's total and how much is new, by running the import in a transaction that is rolled back.

## 2026-12-16 — System Audio Recording in Settings, after testing 0.4.10

- **Key & Permissions lists System Audio Recording** with Open Settings… to its pane (Screen & System Audio Recording), not Allow…, and no Allowed mark: macOS gives an app no public way to read whether it may record other apps' sound, so the row can't say. macOS still asks at the first recording.
- **Microphone's line says "when you dictate or record a meeting".**

## 2026-12-16 — PR 42 fixed after testing it on the Mac

- **A backup file's type is the one the Mac gives its extension,** which is only data, since OmanAI declares none. Import Data… also opens .json. A type of OmanAI's own, with a kind name in Finder, could come later
- **The setup line adds the helper for every project:** `claude mcp add --scope user omanai -- <path>`. This supersedes the line in "Claude Code reads the meetings through MCP" above; with Claude Code's default scope the helper was there only in the folder the line was run in
- **The chat's model menu and Settings › Meetings › Chat model follow each other at once,** and a choice in either stays when something else changes in Settings
- **The helper refuses a day not written as YYYY-MM-DD,** so a filter never quietly answers with every meeting

## 2026-12-16 — How the Chrome extension reaches OmanAI, and how it is installed

The maintainer chose both, in the thread Build meeting sync, speakers and screen pictures.

- **Chrome's native messaging.** Chrome starts a small helper inside OmanAI.app; no network and no open port. OmanAI writes the helper's manifest file for each Chromium browser it finds (Chrome, Arc, Brave, Edge).
- **Loaded by hand first,** in developer mode, then uploaded to the Chrome Web Store from the maintainer's own developer account.

## 2026-12-16 — Meetings in iCloud sync (W24, third part)

The spec set CloudKit records extending the iCloud sync, not a shared iCloud Drive folder. The details below are the assistant's.

- **Three new kinds of record in the OmanAI zone:** a meeting with its transcript, a meeting folder, and a chat. Everything the person said or wrote is in encrypted fields. A meeting's turns go as one compressed JSON field, so a long meeting stays well under CloudKit's 1 MB a record.
- **Only a meeting with its transcript syncs.** One being recorded, written or that failed stays on the Mac doing it, and is sent once its transcript is saved.
- **Meetings and folders follow the templates' rule:** the newer change wins, and a deletion is followed on every device. Deleting a meeting deletes its chats in iCloud too; deleting a folder sends its meetings without it.
- **Chats merge by message:** a chat continued on two devices keeps every message of both, in time order.
- **Out of order is fine:** a meeting whose folder hasn't come yet, or a chat whose meeting hasn't, waits and is taken once it has.
- **No switch of its own:** Sync with iCloud now covers meetings. The iPhone leaves meeting records alone until it has a Meetings list.
- **Import Data… offers everything to iCloud again,** because the backup writes to the database directly.
- **Dictations don't sync yet.** The spec lists them; they are a later part.

## 2026-12-16 — Speaker 1, 2, 3 (W26, second part)

The spec set FluidAudio's offline speaker split on the call's sound, no voiceprints, and Speaker 1, 2, 3 in the order they first speak. The details below are the assistant's.

- **FluidAudio's Diarizer trait is now built,** at the same pinned revision. Its models (about 30 MB) go in SpeechModels/speaker-split and download the first time a meeting is written; nothing is kept between meetings.
- **Each of the others' words goes to the voice that spoke longest during it,** or else to the nearest voice within 2 seconds; a word farther from every voice stays "Others". Turns are then cut per speaker as before.
- **When the split fails,** as offline before its models are downloaded, the meeting is still written, with the others as one side, "Others". A setting to turn it off isn't added.
- **Speakers are stored as speaker1, speaker2…** in the turns, shown as "Speaker 1". Talk time, export, chat, MCP and sync read them like any side. The chat prompt and the MCP instructions now say the others are Speaker 1, 2, 3 told apart by sound.
- **Not in this part:** renaming a speaker, and names from the Chrome extension.

## 2026-12-16 — Screen pictures (W25, second part)

The spec set ScreenCaptureKit pictures of the call window, text read by Vision on the Mac, the two settings, and pictures that never leave the Mac. The details below are the assistant's.

- **Without the Chrome extension, text decides when a share is on.** A look at the call's window is kept only when Vision reads at least 20 words in it, so a grid of faces with names is skipped and slides are kept. When the extension exists, its share start and stop can gate this as the spec says.
- **"When the screen changes" looks every 2 seconds** and keeps a look whose words overlap the last kept one's by less than 70%, so a slide with a ticking clock is kept once. The timed choices keep every look whose words changed at all.
- **The call's window:** in a browser, the window whose title shows the meeting (a Meet tab that isn't the front tab isn't seen); in a call app, its largest window. Pictures are JPEG at 70%, at most 1,920 pixels on the long edge, in MeetingPictures/<meeting> beside the database.
- **The user's own share isn't pictured,** as the spec's open question recommends: nothing until the extension says which window or tab is shared.
- **On the meeting page,** a small mark with the time sits under the turn the picture was taken in; clicking it shows the picture in a popover, or its text once the picture is gone or came from another Mac.
- **Screen text goes to chat** in a screen section after the transcript, with times Claude cites like turns, **to Claude Code** as get_screen_text and in search_meetings, and **to iCloud** inside the meeting's record. The pictures don't sync and aren't in the backup file yet.
- **Without Screen Recording, nothing is looked at.** Settings › Meetings shows an Allow… button then; OmanAI never asks during a call.

## 2026-12-16 — The call window becomes one line

The maintainer didn't like the corner card and picked "One line in the corner" (10c) from four small versions on the design canvas. The details below are the assistant's.

- **One line in either corner.** A glass capsule 44 points tall, at the bottom right or under the menu bar at the top right, as Settings › Meetings › Where to ask says. When a call starts it shows the app's badge, the call's name, Record and ×; while recording, a red dot, the time, the levels and Stop; when the call ends, Transcript ready with Copy and ×; and No transcript with ×. A name longer than 240 points is cut short. The window is resized to the line, so the line stays in its corner when its width changes. This replaces the card and the row of capsules in "The call window is the one window OmanAI opens by itself" above
- **Today's timings stay.** An offer stays until the call ends or ×. The recording line goes after 6 seconds, and the menu bar icon keeps the time. Transcript ready and No transcript go after 20 seconds
- **Record shrinks the line instead of closing it.** Pressed on the line, Record turns it into the time and Stop for those 6 seconds, as Record Right Away does, so the press shows it worked. A recording started from OmanAI's window, the panel or the menu while no line shows brings none, as before
- **Open moved onto the words.** The card's Open buttons are gone. A click on the line's icon and words opens the meeting, and their tooltip says so. For No transcript the tooltip also gives the reason
- **The app's own glass**, as on the dictation pill: Liquid Glass on macOS 26 and later, frosted material before. It follows the light or dark mode, as the card did. The window answers that it has the key window's look, as the pill's does, because glass in a window that is never key is drawn dim and flat. Record and Copy are the accent blue and Stop is red, each lit along its top edge. × is a flat round patch, since glass isn't meant to sit on glass. Copied takes the place of Copy and its icon for a moment, in their room, so the line doesn't move. The icons are the board's own shapes drawn in code, so each line is as wide as on the board to within 1.5 points

## 2026-12-16 — Screen pictures on the meeting page and in the export

The maintainer asked for the pictures on the meeting page and their text in the export. The details below are the assistant's.

- **On the meeting page, a picture is a small picture** (132 by 76 points) with its time, under the turn it was taken in, several to a row. Clicking it shows it larger in a popover. This supersedes the time-only mark above; a picture whose file is gone, or that came from another Mac, keeps that mark and shows its text.
- **The Markdown export puts each picture's text after its turn,** as a quote headed with its time and "On screen". Pictures without text add nothing. The pictures themselves aren't exported. A text that arrives later, as from iCloud, rewrites the file.
- **Copy Transcript and Claude Code's get_transcript stay without screen text;** Claude Code has get_screen_text for it.

## 2026-12-16 — The writing and dictation settings on the iPhone and in iCloud

The maintainer asked for the settings that came with Tidy, the language beside the model, words that learn and the rest to show on the iPhone and sync. The details below are the assistant's.

- **Six more settings sync:** Tidy what I say, Tidy with, the spellings models wrote and learned for your words, Learn from my fixes, Proofread, Rewrite and Tidy keep these spellings, and Automatic listens for your languages. Each is a field of the settings record, newer change wins, like the eight before.
- **These stay on each device:** the tidy picked in the pill for each app, Show the tidy before it goes in, the keys for a spoken change and the extra dictation keys with their language and model, whether a change waits in the pill, and Hold to dictate saying a change. They are about keys, the pill and the Mac's apps.
- **The iPhone's Settings shows** a Tidy section (Tidy what I say, Tidy with), Automatic listens for beside the language when the model is a Whisper one, and the spellings switch on the Your Words page. Learn from my fixes isn't shown there, since the iPhone can't read another app's field; it syncs so the Mac keeps its choice.
- **Shortcuts on the iPhone** wait for the iPhone half of that feature (DECISIONS.md, 2026-12-15).

## 2026-12-16 — Calendar names (W27, step 4 of the meetings build)

The maintainer chose a Google sign-in inside OmanAI over the Mac's Calendar app, and set up the Google Cloud project with the assistant in their browser. The details below are the assistant's.

- **The Google project** has an iOS-type OAuth client, which has no secret, for com.romanbitca.oman. It is In production and not verified by Google: each person clicks through "Google hasn't verified this app" at sign-in, and at most 100 accounts can ever sign in. Verification, which needs a demo video, only if OmanAI gets more users. Its links point to the website and the docs' Privacy and data section.
- **Two read-only permissions:** calendar.events.readonly, as the spec says, and calendar.calendarlist.readonly, added so Settings can list the calendars to choose from. If the events box is left unticked on Google's page, the sign-in is ended at Google and Settings says why. Without the list, only the person's own calendar is offered.
- **The sign-in** opens Google's page through ASWebAuthenticationSession, which showed it in a Safari window on the maintainer's Mac, with PKCE and the client ID turned around as the return address, and no Google library. The refresh token, the account's address and the permissions granted are one Keychain item, on this Mac only, never in a backup or iCloud; the hour's access token stays in memory. Sign Out forgets it and ends it at Google. When Google refuses it, because it was ended from the Google account, OmanAI forgets it and Settings asks to sign in again.
- **Which event belongs to a call:** OmanAI reads the chosen calendars when a recording starts and again when it stops. An event counts if it has a call link or someone else invited, starts no more than 10 minutes after the call does (people join early) and hasn't ended before it. All-day, cancelled and declined events don't count, nor Focus time, Out of office, working locations and birthdays. An event whose link opens another app than the call's doesn't count; a recording of the whole Mac can be any. First the event with the call's Meet code, once the Chrome extension reports it, then one whose link opens the call's app, then any call link, then people only; among those, the longest overlap, then the nearest start.
- **The name changes only while it is one OmanAI gave:** the app's "Google Meet call", the call window's title, or an earlier event's. A name the person typed stays, and an event with no title leaves the name. At the stop, the event the call spent longest in replaces the one found at the start, so a call joined a few minutes early takes the next meeting's name.
- **The people invited** are the guests who didn't decline, without the person and without rooms, in the calendar's order, by Google's name or their email address. They are kept with the meeting in a new table, deleted with it. They show in one line under the meeting's name (up to six, then "and N more", every one in its help tag), as a "People:" line in the export file, and in a backup's meetings. Not yet in the chat's prompt, the Claude Code helper or iCloud sync. They aren't matched to Speaker 1, 2, 3: a voice gets a name only from the Chrome extension, later.
- **Coming Up** is a card over All Meetings, not over a folder or a search, as on board 3: the next three events in the coming week with a call link in Meet, Teams, Zoom or Webex, or the video link of an event's conference. Each shows its day, times, name and app, and the first says "in N min" within the hour, or "Now". A click opens the link. It is read when the page shows, at most every 5 minutes, and at once after signing in or choosing calendars, and is kept in memory only. Without a sign-in or a call coming, there is no card. Board 3's folder chips are left out: an event has no folder until it is recorded.
- **Settings › Meetings › Names**, after Recording, as on board 8: the Google Calendar row (Sign In with Google…, or the account with Sign Out) and Calendars, a menu of the person's calendars to tick, where the last one stays ticked. None chosen reads their own calendar. The choice is a meeting setting, so it stays on this Mac, and Sign Out clears it. The Chrome extension's row comes with step 5.

## 2026-12-16 — The Chrome extension names Speaker 1, 2, 3 from Google Meet (W26, third part)

The maintainer chose native messaging and loading by hand (above). The details below are the assistant's.

- **What the extension sees:** on meet.google.com only, each person's tile (`data-participant-id`, the one attribute of Meet's relied on) and its speaking indicator, found as the part of a tile that changes at least three times in 0.6 seconds while its person talks; Meet's class names change too often to name it. Stretches of speaking join across pauses under 0.8 seconds, and shorter than 0.4 seconds are dropped. The name comes from a tile's "More options for …" label, else its first plain text that isn't one of Meet's labels or icons. The tile with `data-self-name` is the person at the Mac. `localStorage.omanaiDebug = "1"` logs what it finds, for tuning in a real call.
- **What it sends:** each stretch's name, start, end, whether it's the person at the Mac, and the meeting code, every 5 seconds and on leaving. No words, no sound, no network.
- **The helper, omanai-chrome, in Contents/MacOS beside omanai-mcp,** writes the stretches a file a day in MeetSpeech beside the database, and when the extension was last heard from. Files older than seven days are deleted. It refuses messages over 1 MB, stretches over 30 minutes or more than a day from now, and empty names.
- **Matching after the call:** each voice of the speaker split takes the name Meet showed for at least half of its overlapping time, with at least 2 seconds of it; otherwise it keeps its number. Two voices may take the same name, as the split sometimes hears one person as two. Others, when the voices couldn't be told apart, takes a name only when one person had 80% of it. The person at the Mac's own stretches never name anyone. Only stretches during the recording count, so no live connection is needed and a call recorded while OmanAI's window was closed is named too.
- **A named speaker's raw value is the name,** stored where speaker1 was. No migration, so PR 46's v13 is untouched, and an older OmanAI or the iPhone shows the name as it is. A name that would read as You, Others or speakerN is not used.
- **The manifest's `key` fixes the extension's id** (eiopiopdklpnodiceiooakjabdicdiil) for a copy loaded by hand; its private key was not kept, as an unpacked extension needs none. The Web Store gives its own id, to be added to `ChromeExtensionSetup.extensionIDs` and the `key` taken out of the uploaded copy.
- **Browsers:** the manifest is written for each Chromium browser whose data folder exists: Chrome (and Beta, Dev, Canary), Chromium, Arc, Dia, Ardia (com.ardia.browser/Chromium), Brave, Edge (and Beta, Dev, Canary), Vivaldi and Opera. Nothing is written before Add to Chrome…; after it, each launch of OmanAI rewrites manifests that point elsewhere, adds browsers opened since, and recopies the extension when its version changed.
- **Settings › Meetings › Names › Chrome extension:** "Add to Chrome…" writes the manifests, copies the extension to Application Support/oman/Chrome Extension, shows that folder in Finder and opens chrome://extensions in the default browser when it is a Chromium one, else in Chrome. The row then says how to load it (Show Folder), and once heard from, "Installed, last heard from …" (Set Up Again…). PR 46's Names section will hold the calendar rows too.
- **The offer when it's missing is on the meeting's page, not the call line:** under the talk time of a Meet call that has Speaker 1, 2, 3, while the extension was never heard from, one line with Open Settings and Don't Ask Again, as the spec asks; Don't Ask Again is kept on this Mac. The one-line call window the maintainer picked has no room for it.
- **The chat prompt and Claude Code's instructions** say a name in place of a number is the one Meet showed for whoever spoke then.
- **Teams on the web** comes later, in the same extension.
- **Ardia, Dia and Chromium count as call browsers** (from the test with the maintainer, whose browser is Ardia), so a Meet call there is noticed and its window pictured.

## 2026-12-16 — The call's echo under You, and more browsers

The maintainer asked for the echo fixed after the test call, and for many browsers. The details below are the assistant's.

- **Echo is removed by words, after the call and in live text:** a run of at least three of the microphone's words that the call's sound has with the same spelling within 1.5 seconds each is the speakers heard by the microphone, and is left out of You; one differently written word inside such a run goes with it. Two or fewer shared words, as both saying "okay, good", stay. macOS's own echo cancelling only removes what the app itself plays, not a browser's call, so it can't do this. Headphones remain best: when the two sides talk at once, the echo can still be heard under the person's words.
- **Call browsers:** besides Chrome, Edge, Arc, Brave, Safari, Firefox, Opera, Vivaldi, Dia, Ardia and Chromium, now Comet, Sidekick, Orion, Zen, Waterfox, Tor Browser, Whale and Yandex.
- **The extension's browsers:** the helper's manifest also goes to Opera GX, Comet, Sidekick, Thorium, Whale and Yandex, and to Firefox, Zen, LibreWolf and Waterfox, which allow it by the extension's Firefox id (meet@oman-ai.romanbitca.com). OmanAI copies a Firefox Extension folder beside the Chrome one, with a background script in place of the service worker and without Chrome's key. Firefox keeps an unsigned extension only until it quits (about:debugging); a lasting one needs Mozilla's signing, from the maintainer's account, as the Web Store does for Chrome. Safari needs an app extension of its own and isn't covered.

## 2026-12-16 — The next meeting in the menu bar (W28)

The maintainer asked for a new menu bar item, apart from the dictation icon, as the home of the meeting Record button: the time to the next meeting, "No meetings" when there is none, a minimal width, a setting for the title and the time or the time only, how long a recording has run while it records, and the next meetings for today on a click. The details below are the assistant's.

- **A second item, to the left of the wave,** made just after it. macOS keeps it where the person drags it with ⌘. Settings › Meetings › Menu Bar › Next meeting chooses Title and Time (the default), Time Only, or Off for no item. It stays on this Mac, as the other meeting settings do.
- **The next call is one Coming Up would list:** an event with a link to a call in Google Meet, Teams, Zoom or Webex, in the chosen calendars, that hasn't ended. Only today's count, so after the day's last call the item says "No meetings", even with calls tomorrow.
- **What it says:** "Design sync in 25 min" within the hour, counted as Coming Up counts it; "Design sync at 16:00" later today; "Design sync now" from the event's start to its end; and "No meetings". Time Only leaves the name out: "in 25 min", "at 16:00", "Now". The time of day, not a count of hours, keeps the item narrow when the call is far off. A name wider than 120 points is cut short with "…", and its help tag and VoiceOver say the whole name with the times. A calendar symbol leads, so the item can be told apart from the clock.
- **Only what is known is said.** Without a sign-in, and until the calendar has been read once, the item is the calendar symbol alone, never "No meetings". The calls are read again once they are five minutes old, as Coming Up reads them, checked as each minute turns, when the menu opens and when the Mac wakes. The words change just after the minute turns.
- **While recording,** the item is a red capsule with a white dot and the time, ticking each second, as on board 10d. The wave stays the wave then, so the time isn't shown twice; with the item Off, the wave turns into the red clock as before. Changing the setting during a recording moves the time at once.
- **Its menu:** Record Meeting, or Stop Recording and Open Meeting while recording; then Today, with each call left today by name, and under it its times, its app, "Now" for a call going on and how soon the first one to come starts within the hour. A click joins a call, as in Coming Up. Then Open Meetings, OmanAI's window on All Meetings, and Meeting Settings…, Settings on its Meetings page. Without a sign-in, Sign In to Google Calendar… opens that page. The lines under the names need macOS 14.4; before it, they follow the name.
- **Kept as they were:** Record Meeting in the wave's menu, the panel and the window, and the call line in the corner.

## 2026-12-16 — Deleting several turns of a meeting, and Record apart from Settings

The maintainer asked for a Select button to pick several turns of a transcript, such as the start or the end of a call, and delete them together, and for Record and Settings to be two separate glass buttons. The details below are the assistant's.

- **Select** is on a meeting's page with a transcript, after the search and before ⋯ and Copy Transcript. While selecting, a circle shows before each turn; a click anywhere on a turn selects it or lets it go, and a Shift-click selects every turn on show from the one clicked last. In place of ⋯ and Copy Transcript, the bar says how many are selected, with Delete (⌘⌫) and Done (Esc). Meanwhile the words can't be selected as text, Copy doesn't show under the pointer, and a click on a screen picture selects its turn. Leaving the meeting stops selecting
- **Delete asks first,** with how many turns and screen pictures go. The pictures shown under a deleted turn are deleted with it, files and text, because they show as part of the turn and their text goes to chat, Claude Code, the export file and iCloud
- **The other turns keep their times,** so a transcript whose first minutes were deleted starts at, say, 05:12. The meeting's own start, end and length stay; talk time is counted again from the turns left
- **A search lets go of selected turns it hides,** so Delete only deletes turns on show
- **Afterwards** the exported Markdown file is written again and iCloud sends the shorter transcript, newer change wins. A transcript changed meanwhile, as from another Mac, isn't overwritten: the page shows it instead, with nothing selected. Chats keep their answers; a time an answer cites from a deleted turn points to the turn before it, or to the first turn
- **Record and Settings are two pieces of glass on macOS 26 and later:** a space item between them, which AppKit leaves out of the glass, as Apple's guidance says to separate toolbar items. macOS 14 and 15 keep the toolbar as it was

## 2026-12-16 — The rest of the meetings build, and the iPhone half of W20

The maintainer asked for everything left in the spec and PLAN.md to be built and released without asking them, and then said their calls will mostly be in Teams on the web. The details below are the assistant's.

- **Renaming a speaker.** On a meeting's page, a click on any speaker's name but You's (underlined under the pointer, with a help tag), or Rename… in a turn's menu, asks for a name. Every turn of that voice takes it: the transcript, talk time, the exported file (written again), chat, Claude Code and iCloud. Typing another voice's name, Others or Speaker 2 makes them one. You can't be typed, as You is only ever the microphone. The rename is made on the transcript as saved, so a change from another Mac meanwhile is kept. Names can't be clicked while turns are selected
- **The people invited** go into the meeting's iCloud record, encrypted, as an empty list when there are none; a device without the calendar's table sends none. They go into a chat's meeting section as "Invited: …", with a rule that being invited doesn't mean they joined or spoke, and to Claude Code: list_meetings takes a person (part of a name or email, invited or a speaker's name) and get_transcript has the "People:" line. A Mac that receives people shows them on the open meeting's page
- **Screen pictures follow the extension's word on shares** (W25's open question). In Google Meet the extension reads who presents from Meet's labels ("(Presentation)", "is presenting"), and the person's own share from the page's getDisplayMedia, in a small script that runs in the page itself. While someone else shares, the call's window is pictured as before, and any text counts, not only 20 words. While nobody shares, nothing is pictured. The person's own shared window or browser tab is pictured from the share itself, by the extension, every 2 seconds while OmanAI records and asks for it (the ask lasts 3 minutes and is renewed each minute); the whole screen, or a surface the browser doesn't name, never is. Only the newest picture of the share is kept beside the speech notes, at most 900 KB, and deleted when the share or the recording ends; OmanAI reads its text and keeps it as the call's pictures are kept. A Meet tab that hasn't seen a share yet says "unknown", and OmanAI goes by text as without the extension, as it does when the extension has said nothing for 15 seconds
- **Teams on the web in the extension, first,** since the maintainer's calls will mostly be there: teams.microsoft.com, teams.cloud.microsoft, teams.live.com and teams.microsoft.us. Who speaks is the ring Teams lights around a tile, `data-tid="voice-level-stream-outline"`, whose ::before shows while that person talks, as other open-source projects found; Teams' class names change, so only data-tid values are relied on. The name is the tile's participant-info-nametag, then its label ("Ana Lee, video is on"), then its first text that reads as a name, without "(Guest)" and the like; a name cut short with "…" isn't used, nor a raised hand's number. A tile is the largest element around a ring that holds no other ring, so another person's name is never read. Shares: the person's own, as in Meet, and someone else's only when a label says "is presenting" or "is sharing". Otherwise Teams says "unknown", never "none", so others' slides are still kept by their text. Teams calls in Edge, whose window title adds the profile and "Microsoft Edge" after "| Microsoft Teams", and in the free Teams, "(free)", are now noticed. The meeting page offers the extension for Teams calls too. The Teams desktop app still has no names: that needs a test call with a second person
- **Dictations in iCloud sync** (W24's last part). Each kept dictation is a Dictation record with its date, text, length, model, language, app and what was heard, in encrypted fields. How many to keep stays each device's own setting: a device that keeps none ignores those that arrive, and one that keeps 50 keeps its newest 50. Trimming to the limit deletes on that device only; deleting a dictation or Delete All deletes everywhere. The window's counts stay on each device, as each counts what was done there. This replaces "Dictations don't sync yet" above and, for transcripts, "Transcripts and counts stay on each device" (2026-11-14)
- **The iPhone takes meetings now** (above: "The iPhone leaves meeting records alone until it has a Meetings list")
- **Screen pictures in Export Data:** a Screen pictures part, unticked by default as it is the largest, with the count and size. The pictures' rows and text go with the meetings part; their files, as Base64, only with this part. Import adds a file only to a picture this Mac has without one, and refuses a file name that is a path
- **A microphone in the meeting chat's Ask bar,** before the model menu. It dictates into the question with the dictation model and language chosen in Settings, filler words taken out when Tidy what I say says so, and the person's spellings. It keeps no transcript and counts nothing. Ask while listening sends the question with the last words; closing the chat or leaving the meeting stops it and puts back what was typed. A problem, such as no microphone access or a model not downloaded, shows under the bar
- **The iPhone's Meetings tab,** between Dictate and Home: the meetings that came through iCloud, by day, newest first, searched by name, folder, words said and people invited. A meeting shows its heading, people and turns, with Copy Transcript (with times, without, or words only) and each turn's Copy as on the Mac. Reading and copying only: no recording, renaming, folders or chat on the iPhone
- **W20's iPhone half.** The writing actions of 2026-12-15 (Proofread, Rewrite, Run Action, Explain, Get Last Transcript) are in Shortcuts on the iPhone too, from code both apps share; Apple's model reads "on this device" there. Open OmanAI opens a tab: Dictate, Write or Meetings. A Dictate control, for Control Center, the Lock Screen and the Action button, opens OmanAI listening, from a new controls extension (iOS 26, com.romanbitca.oman.controls) without iCloud. Still no Siri phrases, as on the Mac
- **The website's Privacy section and the docs** say what leaves the Mac for meetings, Google Calendar, the extension and iCloud

## 2026-12-16 — The browser extension in the Chrome Web Store

The maintainer pointed to their Chrome Web Store developer account and chose, on a card, to submit the extension unlisted. It was submitted on 2026-12-16 and publishes itself once Google approves it. The rest is the assistant's.

- **Unlisted.** Only people with the item's link can install it, and OmanAI is the way in, so the store's search adds little. It can be made public later.
- **Two ids.** The store refuses a manifest with a `key` and gives its copy an id of its own, agijkgcmlihbfpmnjknhmkljfdjdgmam. The helper's manifest allows both ids (above: "The Web Store gives its own id"), so a copy loaded by hand keeps working. `mac/scripts/webstore-zip.sh` writes the upload, without the key and the tests.
- **What the listing declares:** the names the call shows (personally identifiable information) and website content: who speaks, share labels, pictures of the person's own shared window or tab. All of it goes only to OmanAI on the same Mac. The privacy policy is the docs' "Names from Google Meet and Teams" section. Text, answers and reviewer notes are in docs/WEBSTORE.md.
- **Add to Chrome… still has the folder loaded by hand** until Google approves the item; then it can open the item's page instead.

## 2026-12-17 — What trying 0.4.16 on the maintainer's Mac found

The maintainer asked for the real app to be tried on their Mac while they were away, Zoom call included, and for what is wrong to be fixed and released without asking them. The choices below are the assistant's.

- **In Zoom, only the meeting window is pictured,** the window Zoom names "Zoom Meeting" or "Zoom Webinar", in each of Zoom's 17 languages as its own strings give them; no longer Zoom's largest window. In a test call Zoom's home window, with the calendar's meetings, chats and an offer, was pictured twice after the call ended, and was the window chosen while the meeting window was minimized. With no meeting window on screen, nothing is pictured. A Zoom in a language it doesn't list, or a later Zoom that names the window otherwise, gets no pictures rather than pictures of the wrong window. Other call apps keep their largest window, as they haven't been tried
- **Nothing is pictured while the call's app has let go of the microphone,** the 30 seconds in which the recording waits to see whether the call ended. Pictures go on if the call comes back
- **A recording's time is never hidden behind the notch.** On a MacBook, a call's own items in the menu bar, such as Zoom's and macOS's microphone light, pushed the meeting item behind the notch, where macOS hides it, and OmanAI's icon leaves the time to that item, so nothing showed that a meeting was being recorded. The item now measures its room, from its right edge to the notch, as status items fill the menu bar from the right. macOS 27 also hides items behind its "«" button when space beside the notch looks free, and a hidden item's frame can still look on screen, so the item also asks Accessibility whether macOS shows it: macOS leaves hidden items out of an app's list of its menu bar items. A recording that doesn't fit, or isn't shown, hides the item, and its time goes on OmanAI's icon in red, as before the item existed, until the recording ends. A next call whose name doesn't fit shows its time only, and its name again once there is room, looked at each minute. Room and whether it shows are looked at again half a second after each change, once the menu bar has laid the item out. Without Accessibility, or where macOS lists none of OmanAI's items, only the room counts. Screens without a notch are unchanged unless macOS hides the item
- **More's "⋯" is a character** in the button's text, as a symbol drew an empty button on macOS 27 in builds made with the macOS 26 SDK, as releases are

## 2026-12-17 — A faster window and clearer Settings (W29)

The maintainer asked for a plan to make the app faster and Settings easier to use, said not to over-engineer Settings nor add pictograms because they had asked for them, and then asked for everything the plan proposed to be built. The details below are the assistant's.

- **One copy of the settings.** `PreferencesStore` reads the settings from the database once and keeps them in memory, under the iCloud sync. Every part reads that copy, and changes it a field at a time with `updatePreferences`, on the settings as they are now: Settings, the dictation pill, the words that learn, the Dictations page, the meeting chat, iCloud and Import Data. A change made elsewhere while Settings is open shows there at once and is never put back. The store tells `PreferencesStore.didChange` after each real change, on the main thread, and replaces the notices Settings posted by hand for the window's layout, the meeting item, the meeting chat's model and the meetings' export: each listener looks at its own setting and does nothing when it didn't change. The settings stay one JSON value in the database, as before.
- **The window reads only when something changed, and off the main thread.** The database tells `ActivityChanges.didChange` when a dictation is kept, counted or deleted, or a text is written, and after Import Data. An open window then reads again in the background; a closed one notes it and reads when it opens. The first time, the window opens once its first read is done, so it never opens empty; after that it opens at once with what it read before. Deleting transcripts in the window takes them off the list without reading everything again, and a change to a meeting reads only the meetings. Every read makes the summaries of all three stretches, so Week, Month and All Time switch without reading. The plan also said to read only the weeks on show for Week and Month: not done, because the streak, the year's map, the totals and "since" need every count, and a read off the main thread already keeps the window from waiting.
- **Lists built once, search after a pause.** The transcripts and meetings are filtered and put under their days when they or the search change, not each time the window draws them, and a day's heading is written once instead of for every row. A row redraws only when what it shows changed, so moving the pointer along the list doesn't redraw the whole list; the hover stays with the list, which hides the line between two rows when either is under the pointer. The search waits 200 ms for typing to pause, and looks through the meetings' words off the main thread.
- **Settings doesn't read Spending when it opens.** The Spending page reads it when it shows, as it already did.
- **Signposts.** Instruments' Points of Interest show Window open, Window read, Settings open and Key to listening (from the key going down to the microphone listening), to measure these waits on a Mac.

- **Meetings in three parts.** Settings › Meetings has Dictation's control at its top: Recording (when a call starts, where to ask, Transcribe, and the screen pictures), Calendar & Names (Google Calendar, the next meeting in the menu bar, and the Chrome extension, under "Who is speaking") and Transcripts (the chat model, the export and Claude Code access). The rows moved as they were; only "Next meeting" became "Next meeting in the menu bar", since its Menu Bar heading is gone. Settings opens on Calendar & Names from the names hint on a meeting's page and from the meeting item's menu (Sign In to Google Calendar…, Meeting Settings…), and on Recording from "Live text is off" on the recording's page; before, the two buttons on those pages opened Settings on whichever page it showed last. Otherwise each page keeps the part it showed, as Dictation does.
- **Dictation in five parts: Model, Look, Words, Tidy, Sound.** Tidy holds Tidy what I say, Tidy with, Show the tidy before it goes in, and "When your words go in" (filler words, a space after, Then press). Words keeps your words and Learning. This replaces the four parts of 12 November.
- **The panel's switches are in Writing.** Keep open when I click elsewhere, Include the screen by default and Show what Proofread changed are a Panel group at the end of Writing, as the iPhone keeps the third with writing. General keeps what belongs to the whole app.
- **Files split, nothing rewritten.** The speech model list left `DictationSettingsView` for `DictationModelList`. `SettingsViewModel`'s pages are in `SettingsViewModel+Dictation`, `+Shortcuts`, `+Styles` and `+Meetings`, and the Meetings page's part of `HomeViewModel` in `HomeViewModel+Meetings`; the state stays in one object, as the views and tests use it. Swift's `private(set)` reaches one file only, so what those files change now has an internal setter; nothing but the model sets it.

- **One line under a row, one footer under a group.** A row says what it does in at most one line, about 65 characters. What must be said about privacy, cost or a limit, such as what leaves the Mac, the price of a chat question, English only or a 465 MB download, is in one footer under its group. How a feature works in detail is left to the feature itself and the site's docs. Taken out: Whisper settling on a language, another model hearing the words again, what Quick fix shows in the menu bar icon, how a tidy marks its changes, the template and context of an action's result, and which version fixes are counted from.
- **Settings › Meetings › Recording has no note card.** Where calls are noticed, Parakeet's English and download, and the sound being deleted are the footer of the first group; the screen pictures' privacy is the footer of theirs. The row under "Screen pictures" is "Take pictures", so the heading and the row no longer read the same.
- **The Chrome extension is a section of its own.** Its row says only where it stands (Not installed, Set up, Installed and when it was last heard from), and the footer says what it does, or, while it waits to be loaded by hand, how to load it.
- **The Mac's iCloud switch has its explanation in the footer,** as the iPhone has.

- **A meeting's page is worked out when it changes, not when it's drawn.** The turns that hold the search, the pictures under each turn and the talk time are kept in `HomeViewModel` and made again when the transcript, its pictures or the search change. Whether the browser extension was ever heard from, which opens a file, is read once for a Meet or Teams meeting, off the main thread.
- **A turn keeps its own hover and is drawn again only when what it shows changed,** as the meetings list's rows are since step 2. Before, the pointer moving along a transcript redrew the whole page, with its talk time, its pictures and that file read.
- **The level bars read the levels themselves.** The recording page and the corner card no longer redraw every 150 ms: only the bars do. The levels are set only when they changed, so silence redraws nothing.
- **A screen picture's small copy is made off the main thread and kept,** up to 300 of them, so a turn scrolled back into view shows it at once.
- **`MeetingsPages.swift` is in four files:** the list, `MeetingPage`, `MeetingRecordingPage`, and `MeetingsParts` for what the pages share. The types they share are internal now; nothing else changed.

- **A long dictation with Parakeet Ultra, TDT v2 or Redux reads only its end.** Each reading used to read the whole take again, so a five-minute dictation read five minutes of sound every two seconds and again when it ended. Now a sentence that ended at least 8 seconds before the end of a reading, with a pause after it, is settled with everything before it: it is never read again, and the next reading starts in the middle of that pause (`Rereading` in OmanCore). Parakeet's word times leave no gap between words: on the maintainer's Mac the pause after a sentence lay inside the last word's time or the next word's. So the pause is found in the sound: the longest silence of at least 0.1 s within 0.4 s of where the model ends the sentence, where silence is 28 dB quieter than the whole reading. In the test take the pauses were 36 dB quieter or more, and a consonant's closure inside a word, such as the k of "asked", 24 dB or less. In a room too noisy for that, nothing settles and the take is read whole, as before. Only a sentence's end settles, so each reading starts a sentence, as the model was trained on, and a take that never pauses is read whole, as before. The text is the settled words and the last reading's words, joined by spaces, as Parakeet's own text is. Short takes don't change: nothing settles in the first 8 seconds.
- **After a call, the speaker split runs beside the reading.** A meeting's words were read for your side, then for the others', and only then were the others split by voice. Timed on the maintainer's Mac with an 18-minute call in macOS's voices (`OMAN_LIVE_ONLY=meetingSteps`): reading both sides 17 s, the speaker split 34 s; one after another 51 s, side by side 37 s, the same words and voices either way. An hour's call is now written in about 2 minutes instead of 3. The split's result is dropped when the others said nothing, as before.
- **Launch has a signpost too,** "Launch", from the moment macOS hands OmanAI its start until the database, the settings, every controller and the icon are ready, beside the four above.

## 2026-12-17 — Dictation and meetings together (W30)

The maintainer asked for the app to show how dictation and meetings work together: an overview of both, a place to proofread and explain a text, a better meetings list and folders, and a folder the app proposes for each meeting, as close to Apple's design as can be. They approved the drawings (11 boards), left three comments on them (no search on Home; Write's actions at the top, running as soon as one is chosen; selected rows that touch drawn as one block), and picked the recommended option of each open choice: Write is a toolbar button beside Record, a suggested folder is only suggested, the page is named Dictation, and the work is built in six steps, each released on its own. That evening they had steps 4 to 6 go out together, as 0.4.25. The details below are the assistant's.

Step 1, Home for both:
- **Home has a Dictation card and a Meetings card side by side,** then Streak, Speed, You Spoke and Top Folder, then the year. The Dictation card has the stretch's words, how many dictations, the minutes spoken and the fixes, and the stretch's line; under a hairline, the key that dictates. The Meetings card has the time in meetings in hours and minutes, how many and the average, and a bar for each day, week or month; under a hairline, the next call in Google Calendar, which a click joins, or a way to connect the calendar.
- **A meeting counts once it ends, on the day it started,** with its whole length, also when it ran past midnight. One being recorded counts after Stop.
- **You Spoke is the person's turns over everyone's,** added up over the stretch's meetings that have a transcript, as a meeting's page counts talk time. A meeting without turns is left out, not counted as silence. The database adds the turns up in one query.
- **Top Folder is the folder whose meetings took the most time;** of two that took as long, the first by name. A meeting in no folder, or in a folder deleted on another Mac, counts for none.
- **The year map counts minutes in meetings too,** with a third chip. On the Mac it has "The Last 12 Months" over it and the total under it, without the weekdays' names, as drawn. The iPhone's stays as it was.
- **The streak still counts dictating and writing only.** A meeting is recorded by itself, so it says nothing of the habit the streak is about. Its note now says since when it runs.
- **The four tiles share one form:** a figure with its unit and a note, which take shorter forms where the window is narrow. Speed lost its two bars and Streak its week of dots, as drawn.
- **The tiles Home chose by what there was to say are the Dictation page's,** always four: Time Saved, Fixes, Your English and Where You Dictate. The welcome for someone who has done nothing yet and the invitation to proofread went with the choosing: a tile shows a dash and says what would fill it.
- **The Dictations page is the Dictation page,** and Week, Month and All Time count for it too, in the toolbar or beside its title. Its list still holds every transcript in one scrolling list; the drawing's Show More under it isn't built. The menu of how many to keep sits beside the list's heading as quiet text.
- **The window opens 900 points wide instead of 780,** the width it is drawn at, so the two cards and the four tiles show as drawn. It still narrows to 700.
- **Home's numbers are read again when a meeting ends, moves or is deleted,** off the main thread, as after a dictation.
- **Home's recent dictations stay as they are until step 2,** which makes them one list with the meetings, without a search.
- **The iPhone's Home doesn't change.**

Step 2, Recent for both:
- **Home's Recent is one list of dictations and meetings,** newest first, day by day, with All, Dictations and Meetings beside its heading. It shows as many as Settings › General › Shown in Recent says (once Dictations shown), with Show More and "5 of 40" under the card. Choosing All, Dictations or Meetings starts again from the first few. Home has no search; the Dictation page and the Meetings list keep theirs in their headings.
- **A dictation and a meeting have one row:** the time, the app's badge, one line of words or the meeting's name, and a place kept free at the end of every row for Copy, which shows under the pointer as a small button with its symbol, so nothing moves. Copy copies a dictation's words or a meeting's transcript. A click shows all of a dictation, as before, and opens a meeting. Open in Write joins Copy in that place in step 3.
- **A meeting's line is its name, how long it ran and who was there,** such as "56 min · Dana Kim, Theo Park". Two names fit; more are counted, "6 people". The people are those invited, from its Google Calendar event, else the names the call gave its speakers, in the order they first spoke. Its folder shows as a chip; a meeting in no folder shows none until step 5 suggests one. One being recorded says "Recording now" in red, one still being written "Writing the transcript…", and one that failed "No transcript".
- **Every meeting's people and named speakers are read in one query each** when the meetings are read, not one meeting at a time.
- **The Dictation page's rows are the same rows on the Mac,** one line until clicked. The iPhone's rows don't change.

Step 3, Write:
- **Write is a page over the page it was opened from,** from the toolbar's Write button, left of Record. The sidebar or the tabs keep the page it was opened from, and a link at the top left, "‹ Home" or the page's name, goes back to it, as System Settings does from a pane inside a pane; so does choosing another page. The period chooser hides while Write shows. Closing the window leaves Write.
- **The page runs on the menu bar panel's own writing,** a panel model of its own that keeps every result on the page instead of putting it into an app. So it needs no Accessibility and shows no setup steps; without a key, a result fails with Open Settings, as the panel's does.
- **Proofread, Rewrite and Explain are one switch beside the title,** with Actions ▾ after them when the person has actions of their own. Picking one runs it on the text at once; picking the one on show again runs it only if the text changed since. Nothing runs while typing. The style menu sits at the title row's right: a new style writes the result on show again, unless it is an explanation or an action whose answer is only read.
- **Your Text is on the left and the Result on the right.** Your Text has Dictate, Paste and Clear under it; Dictate turns into Stop with a red square, red level bars and the time while it listens, and its words go in after what is there. Paste puts the clipboard's text in place of what is there. The Result says "The result shows here" until there is one, then shows it with Copy, Replace, Try Again and Show Original; an explanation, or an action's answer that is only read, offers Copy alone. A proofread always shows its marks on Write, with "N changes" over them. Replace makes the result the text, ready for another pass. Stop, while a result is written, leaves no result.
- **Describe your change, in a floating glass bar under both sides, has a microphone and Send.** It changes the result on show; with none yet, it rewrites the text as described; with no text, it writes new text from the description.
- **Open in Write shows beside Copy on a dictation's row,** in Recent and on the Dictation page, over the end of the row's words, which fade out before it; it is also in the row's menu. It opens Write with the dictation's words and no result.
- **Selected turns of a meeting open in Write too,** from Open in Write beside Delete while selecting. The turns of one voice go in as their words alone; those of several voices as "Name: words", a turn a line. The meeting's search narrows while selecting, so the buttons fit.
- **The iPhone's Write tab doesn't change.**

Step 4, the meetings list:
- **A meeting's row in the Meetings list has its name over who was there:** two names, "Dana Kim, Theo Park"; three to five, the first two and "and 3 more"; six or more, "8 people", from the same people as Recent. A meeting nobody is known for names its app, or says "Recorded on this Mac"; one being recorded, written or that failed says so, as in Recent. On the right follow its folder, on All Meetings only, how long it ran, and the place kept for Copy, which shows as Recent's small button.
- **Unfiled is a row under All Meetings in the sidebar,** with a tray and its count, and the chip after All with tabs. It lists the meetings in no folder, and those whose folder was deleted on another Mac. A meeting's menus say Unfiled where they said No Folder, and deleting a folder says its meetings stay in Unfiled.
- **Select, after the count in the list's heading, selects meetings as turns are selected:** a click selects one or lets it go, a Shift-click selects every meeting listed from the one clicked last, and the circle shows in the place kept for Copy. The heading then says "3 selected", then Move to, Copy, Delete in red, and Done, which Esc presses too. Move to lists the folders, Unfiled and New Folder…, which makes a folder with them in it. The meeting being recorded can't be selected.
- **Move to and Delete end the selecting; Copy doesn't,** so the same meetings can be moved or deleted next. Copy copies the selected transcripts, oldest first, each as Copy Transcript writes it, two blank lines apart; a meeting without a transcript is left out. Delete asks first. Another folder, another page or opening a meeting ends the selecting, and a search lets go of the selected meetings it hides.
- **Selected rows that touch are one block,** square where they meet, in the meetings list and among a meeting's turns. A row selected alone keeps its round corners. The list's blocks end at each day's heading.
- **A meeting dragged onto a folder or Unfiled goes there,** in the sidebar, or onto a chip with tabs, which lights up under it. Dragging one of the selected meetings carries them all, and the selecting goes on.
- **Folders are put in order by dragging them,** up or down in the sidebar, or with tabs by dropping one chip on another, whose place it takes. The order is saved with the folders and goes to iCloud with them. A new folder goes last, and until the first drag, folders keep the order they were made in. Folders stay flat.
- **A search in the Meetings list shows, under a meeting found by what was said, the first turn that says it:** who said it, then the words, with what matched in heavier type. Up to 28 letters before the match show, from a whole word, after "…". This wasn't drawn. The database finds the first turn of each meeting in one query.
- **A long folder name gives way:** with tabs a folder's chip shows up to 170 points of its name, ending in "…", with the whole name in its tooltip, so the chips after it stay in view; a meeting's folder pop-up is at most 180 points wide, so its date and length keep their room. During a search, the count in the heading is the meetings found.

Step 5, a suggested folder:
- **A meeting in no folder is offered the folder its earlier meetings point to,** worked out on the Mac from the meetings already in folders, with no model. Four rules are tried in turn: the same calendar series; mostly the same people; people from the same company; then a name like theirs. A rule finds a folder only where one folder holds more than half of the meetings it matched (two in three for a company); else the next rule is tried, and where none finds one there is no suggestion. The meeting being recorded gets none.
- **The same calendar series is Google Calendar's id of a repeating event,** now kept with each meeting the calendar names (a new column, and a field in iCloud). Meetings recorded before this have none, and aren't looked up again.
- **Mostly the same people means two in three of the larger meeting's people were in both,** known by email or by name. The people are those invited, else the names the call gave its speakers, as on the rows.
- **The same company is the domain of the invited people's email,** leaving out the person's own domain, mail anyone can have, such as gmail.com, and Google's calendar addresses. The reason names the domain with the most meetings in the folder.
- **A name like theirs is, in turn:** the same title; the folder's whole name in the title, the longest where several are; or a word of the title that only one folder's meetings have. Numbers, words of two letters and words that only say what kind of meeting it is, such as "weekly", "sync" or "call", don't count, nor do the names OmanAI gives a call it couldn't name.
- **It only suggests (choice 4a).** "Move to Clients", in pale blue, shows where the folder would, on All Meetings and in Home's Recent, and beside the folder's pop-up on the meeting's page with why under it: "Same people as 6 meetings in Clients". One click moves the meeting; nothing moves by itself.
- **Unfiled shows each row's reason, a folder pop-up and Move, as drawn.** The pop-up starts on the suggested folder, else on Choose Folder, with "No folder fits yet"; choosing another folder moves nothing until Move. How long it ran joins who was there under the name, the row has no place for Copy (it stays in the row's menu), and the reason hides where the row is too narrow for it. While selecting, the rows are the list's usual rows.
- **File N Suggested, in Unfiled's heading after Select, moves every meeting listed to the folder its pop-up shows,** a folder chosen by hand too. A line under the list says where a suggestion comes from and that nothing moves until the person says so.
- **Settings › Meetings › Transcripts has Suggest folders, on at first.** Off, nothing is suggested, and Unfiled keeps the pop-up and Move.
- **Not built:** suggestions on the iPhone, and filing by itself with Undo, which choice 4a left for later.

Step 6, Your words in meeting transcripts:
- **A meeting's transcript writes the words of Your words the person's way, as a dictation does:** what a model wrote for one before, learned from a fix or pasted as "heard → written", and a close spelling of a word of five letters or more that starts with the same letter. In everyone's turns, since anyone on the call can say a name.
- **It happens once, when the transcript is written,** after the names from the call's page, and again when Try Again writes a transcript that failed. Transcripts written before, and words added later, change nothing already written.
- **Live text during the call stays as the model hears it;** the transcript written at the end replaces it. Spelling it every few seconds would go over the whole call so far each time.
- **The words are written off the main thread,** and a word whose length or first letter rules out a close spelling is passed over before the edit distance is worked out. The results are the same as before: on 20,000 made-up texts the two ways wrote the same. An hour of talk, about 9,000 words, with 50 words of the person's took 1.8 s instead of 33 s, in a debug build in the cloud.
- **Settings › Dictation › Words says so:** "When a model hears something close, in a dictation or a meeting's transcript, it writes these your way."

## 2026-12-17 — How a recording shows in the menu bar, and when it stops

During a call, the maintainer asked to choose how the red recording sign in the menu bar looks: without the time, with the time alone, or not at all, picked from small pictures. Right after the call they asked for the recording to stop by itself once the call ends, "for example, after 10 seconds". The details below are the assistant's.

- **Settings › Meetings › Recording has While recording, under Menu bar,** with four small pictures of a menu bar: Dot and Time (as before, the default), Dot Only, Time Only and Off. Dot Only is a red circle with the white dot. On OmanAI's icon, where the recording shows when Next meeting in the menu bar is off, the icon's wave stands in for the dot.
- **Off leaves the menu bar as it is while recording:** the next meeting item keeps its next call, and the icon stays plain. The recording still shows in the panel and on the meeting's page, and macOS still shows its own microphone sign.
- **A call's recording stops 10 seconds after the call ends, instead of 30.** Settings › Meetings › Recording has Stop when the call ends: After 10 Seconds, After 30 Seconds, After 1 Minute or Never. The call ends when its app, or the browser it runs in, stops using the microphone; with Never, the recording goes on until it is stopped by hand.
- **A recording started before OmanAI noticed the call takes the call found while it runs.** Such a recording, started by hand from the menu bar or the window, recorded everything the Mac played but never stopped by itself, because it had no call to end. Now it takes the app and the name of the call found while it runs, unless it was renamed, and stops when that call ends.

## 2026-12-17 — Names and screen pictures after a real Meet call

The maintainer recorded a six-person Google Meet call in a Chromium browser with the extension installed. Most of the others' lines came out as "Others", and the screen pictures showed the people's tiles while nobody shared but nothing of what the maintainer shared. They asked for the names, for pictures only while someone shares, and to see what they shared. The details below are the assistant's.

- **Each of the others' words takes the person Meet showed speaking as it was said.** The voice split had placed few of the others' words, and "Others" took a name only when one person did 80% of its talking. Now the words no voice took go to the person shown speaking through each word's time, widened by a quarter second before and a second after because the tiles show speech about half a second late, when that person had at least two thirds of the showing and covered half the word. A word no one clearly covered takes the person of the nearest word that has one, within the same stretch of speech. A turn still unnamed takes the person shown through it, when one clearly was; a voice named after someone shown hardly at all through a turn, while another clearly spoke, takes the other's name for that turn. Lines already named, by voice or by hand, stay
- **The person at this Mac is found by their showing,** since Meet no longer marks their tile: the name shown most while You spoke, at least 3 seconds and half of its own showing. It is never given to another voice
- **A presentation's tile is never a speaker** ("Ana Lee (Presentation)", "(Your presentation)", "is presenting"), and when three or more tiles start speaking within 0.3 s, their first 1.5 s is Meet redrawing them, not speech
- **Meetings of the last week take the names they missed** when OmanAI starts: Meet and Teams meetings with "Others" or "Speaker N" lines, while the extension's notes are kept (7 days). Only lines that change are saved
- **While the Meet tab is in the background, who speaks is heard from the call's sound streams** (extension 1.2.0), because Meet stops updating its tiles there. A script in the Meet page notes the page's connections and, four times a second, which person each of the call's sound streams carries (the number Meet gives each person, the stream's contributing source) and how loud it is, as the browser measures it, without reading any sound. While the tab is in front, a number heard clearly louder than the rest while one tile speaks counts for that tile; after eight such quarter seconds, if they are at least 60% of its counts, the number is that tile's. While the tab is hidden, and for 1.5 s after it comes back while Meet redraws, numbers louder than about −40 dBov are their tiles' speech; a number not matched yet waits up to two hours for its match. Untried in a real call when written
- **Pictures in a Meet call only while someone shares.** The Meet page says "nobody shares" once it shows the call's tiles, not only after it saw a share. While the extension is heard (a message in the last two minutes), a Meet call with no word on shares isn't pictured, instead of going by the 20 words in its window. Without the extension, and in Teams, the window's text still decides
- **The person's own share is pictured whatever it is, the whole screen too.** This replaces 2026-12-16's "the whole screen, or a surface the browser doesn't name, never is": the maintainer wants to see what they shared, and the whole screen is what the call saw. The website, README, Settings and the store listing say so
- **The browser's helper ends once its own file is replaced or deleted,** as when OmanAI is updated, and the extension starts the new one with its next message. It compares its file's number and date after each message. A browser had kept a helper from a deleted test build for a day; it knew nothing of shares, so no share was noted in the call
- **The extension reloads itself when OmanAI copied another version into its folder,** checked every minute while it runs, only when no Meet or Teams page has said in the last three minutes that it is open (pages say so every minute, and goodbye when they close) and not in its first three minutes. A page keeps the scripts it started with, so a reload under an open page would leave it without names. Version 1.1.0 can't reload itself: a browser running it needs one reload on its Extensions page, or a restart

## 2026-12-17 — The meeting item when no call is left today

The maintainer saw "No meetings" beside the item's calendar symbol whatever Next meeting in the menu bar was set to, Time Only included, and wanted the symbol alone then. Of four ways offered (the symbol alone when no call is left today; words only in the hour before a call; tomorrow's first call; no item at all), they chose the first. The assistant had recommended the second.

- **With no call left today, the item is its calendar symbol alone.** Its help tag and VoiceOver still say "No more meetings today", and a click lists the day's calls and Record as before. This replaces "No meetings" in the entry of 2026-12-16 (W28).
- **With a call later today nothing changes:** "Design sync at 16:00", "in 25 min", "Now", with its name under Title and Time.

## 2026-12-18 — Calls in the browser, which meeting records, talk time colors, new folders, calendar changes

After a day of calls, the maintainer found that OmanAI offered to record 2 to 3 minutes into a call and didn't notice its end, that talk time's colors couldn't be told apart, that the menu bar's recording sign didn't say which meeting it recorded, that no folder was proposed where none fitted, and that a call cancelled in Google Calendar 10 to 20 minutes before still showed. They asked for all six, and for the calendar either a setting for how often it is read or a better way. The details below are the assistant's.

- **What their Mac showed** (read only): their browser, Ardia, lists no windows to Accessibility and calls its main and focused windows "Ardia", so a Meet call in it was never found by its title. Their two recordings that day were started by hand, 22 and 32 seconds after the browser took the microphone; with no call found, neither stopped by itself.
- **A call in a browser is found by,** in order: a window's title, as before, now also the main or focused window when Accessibility lists none; the Meet page of a tab the extension heard from in the last 15 seconds, named after the calendar event with its code, else the Meet event nearest in time; an event in the chosen calendars with a call link that runs now, from 5 minutes before its start; else, once the browser has used the microphone for 15 seconds, a call named after the browser, such as "Ardia call".
- **How sure each finding is decides what happens.** The call's app, a window's title, the Meet page and the calendar are sure; the browser's microphone alone is not. A call found only by the microphone is offered, never recorded by itself, Record Right Away included, and a recording started by hand doesn't take it. While a call goes on, a surer finding replaces a less sure one, and the recording takes its app and name unless the person renamed it.
- **Which meeting is recording:** while recording, the meeting item's menu, and the wave's on a right-click, start with "Recording" and the meeting's name, with its app, since when and how long under it; a click opens the meeting. The sign's help tag and VoiceOver say the name.
- **Talk time's colors follow the person, not the share.** You take the first color, the others the next ones in the order they first spoke, so a color stays with its person as shares change; Others, and anyone past the eighth color, are grey. Eight colors for light and eight for dark, checked for color-blind readers (no pair fails; light's low-contrast warnings are covered by the names beside each swatch). Pointing at a part of the bar or at a name fades the rest to 30%. A share of 0% draws nothing.
- **A new folder is proposed for a meeting no folder fits:** for the times of one repeating calendar event, even one; two or more meetings with the same name; two or more with a project's name in theirs; three or more with people from one company. The name comes from the meeting's name without its date, at most 40 characters, never a call's default name such as "Zoom call", and never a name a folder already has. A folder found from the meetings in folders always wins. One click makes the folder and moves the meetings proposed for it; nothing moves by itself, and Suggest folders turns these off too.
- **The calendar is asked every minute whether an event changed,** deleted ones included, with one small request (at most one event back), and read again in full when one did, or after 30 minutes. A cancelled call leaves Coming Up and the menu bar within a minute. No setting for how often: the check costs one small request a minute, so a setting could only make it slower.
