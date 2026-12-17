# The browser extension in the Chrome Web Store

The extension in `mac/ChromeExtension` is also in the Chrome Web Store, so it installs and updates like any other. A copy loaded by hand keeps working: its id comes from the `key` in manifest.json, and the store gives its copy an id of its own. OmanAI's helper answers both, from `ChromeExtensionSetup.extensionIDs`.

The item is agijkgcmlihbfpmnjknhmkljfdjdgmam, unlisted: only people with its link can install it, at https://chromewebstore.google.com/detail/agijkgcmlihbfpmnjknhmkljfdjdgmam once Google has approved it.

## Upload a new version

1. Raise `version` in `mac/ChromeExtension/manifest.json`. The store refuses a version it already has.
2. Run `mac/scripts/webstore-zip.sh`. It writes `mac/build/webstore/OmanAI-extension-<version>.zip`: the folder without its tests, and with no `key`, which the store refuses.
3. In the developer dashboard, open the item, then **Package**, **Upload new package**, and **Submit for review**.

Google reviews every version. Because the extension runs on other sites' pages, a review can take a few days.

## Store listing

- **Name** and **summary**: from manifest.json.
- **Category**: Productivity, Communication. **Language**: English.
- **Store icon**: `mac/ChromeExtension/icons/icon-128.png`.
- **Screenshot**: 1280 × 800, OmanAI's page of a meeting with names on its speakers, drawn from the app with an invented call.
- **Homepage**: https://oman-ai.romanbitca.com. **Support**: https://github.com/romanbitca/oman-ai/issues.

**Description**

> OmanAI is a Mac app that records your calls and writes their transcripts on your Mac. In a transcript, the other people on the call are Speaker 1, 2 and 3, told apart by their voices. This extension tells OmanAI who Google Meet and Microsoft Teams on the web show speaking, and when, so OmanAI can put their names on those speakers. A voice no name clearly matches keeps its number.
>
> It also tells OmanAI when a screen is shared in the call. While you share a window, a tab or your whole screen and OmanAI takes pictures of the call, the extension passes OmanAI a picture of your share every few seconds, as the call sees it. While a Meet tab is in the background or the call is in Meet's picture-in-picture window, it tells who speaks from how loud each person's sound stream is, never the sound itself.
>
> The extension needs OmanAI for Mac, free at https://oman-ai.romanbitca.com. On its own it does nothing.
>
> How to use it
> 1. In OmanAI, open Settings › Meetings and click Add to Chrome… under Names. This lets the browsers on your Mac reach OmanAI.
> 2. Add this extension.
> 3. Record a call in Google Meet or in Teams on the web.
>
> Privacy
> • The extension talks only to OmanAI on the same Mac, through the browser's native messaging. It sends nothing over the network.
> • It sends the names the call shows on the people speaking and when each one spoke, the call's code in Meet, whether a screen is shared, and, while OmanAI asks for them, pictures of your own share. While a Meet tab is in the background or the call is in Meet's picture-in-picture window, it reads how loud each person's sound stream is, as numbers, to tell who speaks.
> • It never sends what is said, the sound, the call's chat, or anything from other websites. It runs only on Google Meet and Teams pages.
> • OmanAI deletes the notes of who spoke after seven days, and keeps only the newest picture of your share.
> • The code is open: https://github.com/romanbitca/oman-ai

## Privacy practices

- **Single purpose**: Tells the OmanAI Mac app who Google Meet and Microsoft Teams on the web show speaking, and when, and when a screen is shared, so the transcripts OmanAI writes on the Mac show the speakers' names instead of Speaker 1, 2, 3.
- **nativeMessaging**: The extension's only output. It passes who the call shows speaking, whether a screen is shared, and pictures of the user's own share to the OmanAI app on the same Mac, through OmanAI's helper. Nothing goes over the network.
- **Host permissions** (the content scripts' sites): They run only on Google Meet and Microsoft Teams web pages. They read who the call shows speaking and the names on the participants' tiles, and notice screen shares. share-hook.js wraps getDisplayMedia in those pages to know when the user shares a window, a tab or the screen, and to picture that share when OmanAI asks. In Meet, audio-hook.js notes the page's RTCPeerConnections and reads, four times a second, each incoming sound stream's contributing source and level (numbers, no sound), to tell who speaks while the tab is in the background or the call is in Meet's picture-in-picture window.
- **Remote code**: No. Every script is in the package.
- **Data usage**: Personally identifiable information (the names the call shows) and Website content (who speaks, share labels, pictures of the user's own share, the loudness of the call's sound streams in a Meet page). Nothing else.
- **Certifications**: all three hold. Nothing is sold or passed to anyone; it is used only for the single purpose; never for creditworthiness or lending.
- **Privacy policy**: https://oman-ai.romanbitca.com/docs/#meet-names

## Test instructions for the reviewer

> The extension needs OmanAI for Mac (free, macOS 14 or later): https://oman-ai.romanbitca.com. Without it the extension sends nothing and shows nothing. To see it work: install OmanAI, open Settings › Meetings and click Add to Chrome… under Names, add the extension, then record a Google Meet call in OmanAI. The call's transcript shows the people's names on its speakers.

## Distribution

Free, in all regions.
