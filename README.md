# ChatFilterX

Hides gold/boost/recruiting spam, duplicate lines and copy-paste bots, while never touching messages from your friends, guild or group.

**<span style="color:#2DC26B;">Easy to customize!</span>**


![](https://media.forgecdn.net/attachments/description/1871331/description_e43eb7e3-1332-4069-a3ec-e4d6523b5b80.png)

***
*   **Author:** Sorcher @ Icecrown
*   **Version:** 2.0.0
*   **SavedVariables:** `ChatFilterXDB` (account-wide)
***


[**https://youtu.be/KqCh1ocU9YU**](https://youtu.be/KqCh1ocU9YU)


## Features

*   <span style="color:#3598DB;">**Global filter list.**</span> Rules that always hide matching lines (optionally limited to one channel type).
*   <span style="color:#3598DB;">**Chat buttons.**</span> Up to 12 named buttons on every normal chat tab (hidden on the Combat Log tab). Grey = matching lines hidden, green = shown. Hover a button for its rules, channel scope and session hit count. `<` / `>` collapses the bar.
*   <span style="color:#3598DB;">**Smart matching.**</span> Color codes and item links are stripped, and spam tricks are folded before matching: `W.T.S`, `w t s`, `boooost`, `w4rmane`, Cyrillic lookalike letters.
*   <span style="color:#3598DB;">**Whitelist.**</span> Your own messages, guild, officer, party, raid and battleground chat are never filtered, and nothing from friends, guild members, party or raid members is hidden (toggle, on by default).
*   <span style="color:#3598DB;">**Whisper filtering.**</span> Whispers from strangers go through the same rules (toggle).
*   <span style="color:#3598DB;">**Duplicate throttle.**</span> Hides repeats of the same line within a configurable window (0-600 s, default 30 s). Numbers, punctuation and spacing are ignored, so tweaked copies count as duplicates.
*   <span style="color:#3598DB;">**Spammer auto-mute.**</span> Mutes a player who repeats the same line 3 times, or 3 players pasting the same long line within 60 s. Session only, never permanent.
*   <span style="color:#3598DB;">**Opposite faction in Dalaran.**</span> Hides chat in the other faction's languages while in Dalaran.
*   <span style="color:#3598DB;">**Tools.**</span> Blocked-message log (last 50), session stats, a test box that runs any line through the live filters, and plain-text export/import.

## Rule syntax

| Syntax                                    | Meaning                 | Example                           |
| ----------------------------------------- | ----------------------- | --------------------------------- |
| <code>,</code>                            | separates rules         | <code>wts+boost, lod+boost</code> |
| <code>+</code>                            | all terms must match    | <code>guild+latina</code>         |
| <code>\|</code>                           | any of the alternatives | <code>wts\|selling+boost</code>   |
| <code>!</code>                            | term must not match     | <code>recruiting+!pvp</code>      |
| <code>=word</code> or <code>"word"</code> | whole word only         | <code>=boost</code>               |

Matching is case-insensitive. Words of 3 characters or less (`is`, `lf`, `wts`) automatically match whole words only, so `is+recruiting` does not hit "whisper".

![](https://media.forgecdn.net/attachments/description/1871331/description_d2524fe7-744c-4b67-84c3-63e1eab4fc1f.png)


## Settings (Esc > Interface > AddOns > ChatFilterX)

*   **Enable chat filters** - master switch for the global list and buttons.
*   **Global filter list** - **Edit list..** opens a multi-line editor; **Channels** limits the list to All, Trade, Global, General, Say/Yell or Whispers.
*   **Hide opposite faction in Dalaran**, **Never filter friends, guild, party and raid**, **Filter whispers from strangers**.
*   **Chat buttons** - order, name, **Filter..** (rules), channel scope, **Save**. Clear the name and Save to remove a button.
*   **Throttle duplicated messages** + duplicate window slider, **Auto-mute spammers**.
*   **Tools** - test box, **Log**, **Stats**, **Export**, **Import**.
*   **Defaults** - restores default rules and buttons with filters enabled.

## Slash commands

| Command                                                                                               | Action                                    |
| ----------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| <code>/cfx</code> or <code>/chatfilterx</code>                                                        | open the options                          |
| <code>/cfx on</code> / <code>/cfx off</code>                                                          | master filter switch                      |
| <code>/cfx add &lt;rule&gt;</code>                                                                    | add a rule to the global list             |
| <code>/cfx test &lt;text&gt;</code>                                                                   | test a chat line                          |
| <code>/cfx log</code>                                                                                 | show recently hidden lines                |
| <code>/cfx stats</code>                                                                               | session hit counters                      |
| <code>/cfx mutes</code>, <code>/cfx unmute &lt;name&gt;</code>, <code>/cfx ignore &lt;name&gt;</code> | manage session mutes / add to ignore list |
| <code>/cfx reset</code>                                                                               | restore defaults                          |
| <code>/cfx help</code>                                                                                | list commands                             |

## Files

*   `ChatFilterX.toc` - addon metadata
*   `ChatFilterX.lua` - filter engine, whitelist, throttle, auto-mute, chat buttons, slash commands
*   `ChatFilterXOptions.lua` - options panel and editor popups

![](https://media.forgecdn.net/attachments/description/1871331/description_6d591116-18c9-4f51-81ca-b7d3ad06f4a4.png)
