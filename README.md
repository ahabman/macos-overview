# Overview

Full-screen macOS dashboard showing Slack and Teams unread counts, the next calendar meeting, and the state of each Claude Code session.

## Build and run

```bash
./build.sh
open build/Overview.app
```

## Data sources

- **Slack, Teams**: Dock badge labels, read through the Accessibility API. Requires Accessibility permission (System Settings > Privacy & Security > Device Control and Data Access). No message content is read.
- **Slack conversations**: optional. `SlackLiveClient` receives message events over Slack Socket Mode and lists who wrote in DMs, group DMs, and channels where you were @-mentioned. The list clears when the Slack Dock badge clears. Message text is checked only for an @-mention and is never stored or shown. Setup is in "Slack app setup" below.
- **Next meeting**: EventKit, from calendars synced into macOS Calendar. The Outlook/Exchange account must be added in System Settings > Internet Accounts. Requires Calendar permission.
- **GitHub pull requests**: open pull requests that request BAMF's review, that BAMF authored, and that are assigned to BAMF (when not already listed). Read with one `gh api graphql` call through the `gh` CLI and its signed-in account, at most once per 5 minutes, including after a failure. Each row shows the repository and number, the title, the most urgent status (Draft, Checks failing, Changes requested, Conflict, Review required, Approved), and the time since the last update. Clicking a row opens the pull request in the default browser. Press `h` to flip this card to Hacker News and back; the card returns to GitHub when the dashboard comes back after 15 minutes idle.
- **Hacker News**: the "top 10" selection of hckrnews.com: the 10 stories with the most points. hckrnews.com applies it per UTC day and lists the stories newest first; Overview uses the past 24 hours and lists them by points, most first. Data comes from the Algolia Hacker News Search API (`https://hn.algolia.com/api`) in one request, at most once per 10 minutes, including after a failure. Each row shows the title, the source site, and points/comments. Clicking the title opens the Hacker News discussion; clicking the source opens the article.
- **Claude sessions**: `hooks/session-status.py`, registered as a Claude Code hook in `~/.claude/settings.json` for SessionStart, UserPromptSubmit, PreToolUse, PermissionRequest, Notification, Stop, StopFailure and SessionEnd. It writes one file per session to `~/.claude/overview-sessions/` with the session ID, working directory, state and timestamp. Files not updated for 12 hours are ignored.

## Person-message cue

While the Slack Dock badge shows unread messages and the latest message in at least one unread conversation came from a person, the dashboard shows two cues:

- A band across the top edge of the window: soft colour blobs that drift left to right and slowly change hue.
- A soft orange halo around the Messages tile that pulses every 4 seconds.

A sender counts as a bot when `users.info` reports `is_bot` or `is_app_user`, when the event carries a `bot_id`, or when the sender is Slackbot. Teams messages do not trigger the cues, because Overview reads only the Teams Dock badge and has no sender information.

To show the cues without a real message:

```bash
defaults write com.bamfhealth.overview simulatePersonMessage -bool true
```

To stop:

```bash
defaults delete com.bamfhealth.overview simulatePersonMessage
```

## Permissions after rebuild

The app has an ad-hoc signature. `build.sh` sets its designated requirement to the bundle identifier `com.bamfhealth.overview` instead of the default cdhash, so Accessibility and Calendar grants stay valid after a rebuild. Builds made before this change had cdhash requirements; remove their entries from the Accessibility list once and add the app again.

Diagnostic lines go to `~/Library/Logs/Overview.log`.

## Slack app setup

1. In the Slack app at https://api.slack.com/apps, open **Socket Mode** and enable it. Create the app-level token it offers with the `connections:write` scope and copy the `xapp-` token.
2. Open **Event Subscriptions**, enable events, and under **Subscribe to events on behalf of users** add `message.im`, `message.mpim`, `message.channels` and `message.groups`.
3. Open **OAuth & Permissions** and confirm the user token scopes include `channels:history`, `groups:history`, `im:history` and `mpim:history` (step 2 adds them). Reinstall the app to the workspace.
4. Store both tokens in the Keychain (each command prompts for the value; `-U` replaces an existing item):

```bash
security add-generic-password -U -s com.bamfhealth.overview.slack -a app-token -w
security add-generic-password -U -s com.bamfhealth.overview.slack -a token -w
```

5. Quit and reopen Overview. On first launch macOS asks whether Overview may read each Keychain item; choose **Always Allow**.

## App icon

`scripts/make-icon.swift` draws the icon from measurements of `Resources/icon-source.png` and writes `Resources/AppIcon.icns` (plus `Resources/AppIcon-1024.png` for preview). Rerun it after changing the drawing:

```bash
swift scripts/make-icon.swift
```
