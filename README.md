# ChatFilterX

Chat spam filter for **World of Warcraft 3.3.5a (WotLK, Interface 30300)**. Hides gold/boost/recruiting spam, raid ads, duplicate lines and copy-paste bots, while never touching messages from your friends, guild or group.

- **Author:** Sorcher @ Icecrown
- **Version:** 2.0.0
- **SavedVariables:** `ChatFilterXDB` (account-wide)

## Features

- **Global filter list.** Rules that always hide matching lines (optionally limited to one channel type).
- **Chat buttons.** Up to 12 named buttons on every normal chat tab (hidden on the Combat Log tab). Grey = matching lines hidden, green = shown. Hover a button for its rules, channel scope and session hit count. `<` / `>` collapses the bar.
- **Smart matching.** Color codes and item links are stripped, and spam tricks are folded before matching: `W.T.S`, `w t s`, `boooost`, `w4rmane`, Cyrillic lookalike letters.
- **Whitelist.** Your own messages, guild, officer, party, raid and battleground chat are never filtered, and nothing from friends, guild members, party or raid members is hidden (toggle, on by default).
- **Whisper filtering.** Whispers from strangers go through the same rules (toggle).
- **Duplicate throttle.** Hides repeats of the same line within a configurable window (0-600 s, default 30 s). Numbers, punctuation and spacing are ignored, so tweaked copies count as duplicates.
- **Spammer auto-mute.** Mutes a player who repeats the same line 3 times, or 3 players pasting the same long line within 60 s. Session only, never permanent.
- **Opposite faction in Dalaran.** Hides chat in the other faction's languages while in Dalaran.
- **Tools.** Blocked-message log (last 50), session stats, a test box that runs any line through the live filters, and plain-text export/import.

## Rule syntax

| Syntax | Meaning | Example |
| --- | --- | --- |
| `,` | separates rules | `wts+boost, lod+boost` |
| `+` | all terms must match | `guild+latina` |
| `\|` | any of the alternatives | `wts\|selling+boost` |
| `!` | term must not match | `recruiting+!pvp` |
| `=word` or `"word"` | whole word only | `=boost` |

Matching is case-insensitive. Words of 3 characters or less (`is`, `lf`, `wts`) automatically match whole words only, so `is+recruiting` does not hit "whisper".

## Slash commands

| Command | Action |
| --- | --- |
| `/cfx` or `/chatfilterx` | open the options |
| `/cfx on` / `/cfx off` | master filter switch |
| `/cfx add <rule>` | add a rule to the global list |
| `/cfx test <text>` | test a chat line |
| `/cfx log` | show recently hidden lines |
| `/cfx stats` | session hit counters |
| `/cfx mutes`, `/cfx unmute <name>`, `/cfx ignore <name>` | manage session mutes / add to ignore list |
| `/cfx reset` | restore defaults |
| `/cfx help` | list commands |

## Settings (Esc > Interface > AddOns > ChatFilterX)

- **Enable chat filters** - master switch for the global list and buttons.
- **Global filter list** - **Edit list..** opens a multi-line editor; **Channels** limits the list to All, Trade, Global, General, Say/Yell or Whispers.
- **Hide opposite faction in Dalaran**, **Never filter friends, guild, party and raid**, **Filter whispers from strangers**.
- **Chat buttons** - order, name, **Filter..** (rules), channel scope, **Save**. Clear the name and Save to remove a button.
- **Throttle duplicated messages** + duplicate window slider, **Auto-mute spammers**.
- **Tools** - test box, **Log**, **Stats**, **Export**, **Import**.
- **Defaults** - restores default rules and buttons with filters enabled.

## Installation

1. Copy the `ChatFilterX` folder into `World of Warcraft\Interface\AddOns\`.
2. Enable **ChatFilterX** on the character screen AddOns list.
3. Log in and type `/cfx`.

## Files

- `ChatFilterX.toc` - addon metadata
- `ChatFilterX.lua` - filter engine, whitelist, throttle, auto-mute, chat buttons, slash commands
- `ChatFilterXOptions.lua` - options panel and editor popups
