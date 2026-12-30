# Last Hit Trainer player guide

[Home](../README.md) · [简体中文指南](guide.zh-CN.md) · [Contributing](../CONTRIBUTING.md)

Practice last hits and denies on **Last Hit Island** in a *Don't Starve Together* surface world. Play solo, face one of three AI difficulties, or challenge another player in a 1v1 duel. Choose melee or ranged attacks and a round length of **1–60 minutes** (default 10). You can use an existing world and leave world PvP off. Each surface world supports one session at a time.

**Back up your world before enabling the mod.** The mod creates a permanent island measuring 11 × 7 tiles in open ocean. Version 1.7.0 reuses islands created by earlier versions. Disabling the mod removes the portals, fence and lights. The island stays in your save.

[First round](#your-first-round) · [Scoring](#attack-styles-and-scoring) · [PvP](#pvp-duels) · [Commands](#chat-commands) · [AI](#playing-against-the-ai) · [Troubleshooting](#world-saves-multiplayer-and-troubleshooting)

## Installation

The host and everyone joining need the same version of this local mod. Install it in the game's `mods/` folder using either method.

- **From a package**, extract the top-level `last_hit_simulation/` folder from `last_hit_simulation.zip` directly into `mods/`.
- **From source**, create `mods/last_hit_simulation/` and copy `modinfo.lua`, `modmain.lua`, `modicon.xml`, `modicon.tex`, the entire `scripts/` folder and `LICENSE` into it. The icon is already compiled. You can skip the source PNG.

Check that the path is `mods/last_hit_simulation/modinfo.lua`. An extra enclosing folder can prevent the game from finding the mod. Leave the original game files untouched.

When creating or editing a world, the host opens **Server Mods** and enables **Last Hit Trainer**. Look for a crossed sword and arrow over a low health bar. The name and description in the mod list follow the game's menu language. The Chinese name is **补刀训练场**.

## Language

**The training interface defaults to English**, including on older saves. Before starting the world, the host can select the mod in **Server Mods**, click the gear and set **Language / 语言** to **English** or **简体中文**. Apply the change and restart the world. This setting applies to everyone in that world. This guide uses the English button names. Chat commands work in both languages.

On a dedicated server, add this entry inside the existing `return { ... }` table in the surface shard's `modoverrides.lua`. If the entry already exists, update `language` and leave the other settings intact. Use `"en"` for English or `"zh"` for Simplified Chinese.

```lua
last_hit_simulation = { enabled = true, configuration_options = { language = "en" } },
```

## Your first round

1. Start the world. Stand on safe, solid ground on the surface. Put down any heavy load, dismount and wait until your character is awake and idle.
2. **Right-click the blue portal near the Florid Postern.** Your character walks over and teleports to the island. You can also press **Y** to open chat and type `/lh`. If someone is waiting for a duel, you'll see an invitation first.
3. Choose **Melee** or **Ranged** and set the duration. Click **Solo Practice** or **PvP Duel**, or choose a difficulty and click **Play vs AI**. The initial defaults are **Melee** and **Normal** difficulty. Once everyone is ready, a three-second countdown begins.
4. **Left-click a red enemy creep** or its health bar to attack. Deal the killing blow for a **last hit**. Kill a blue allied creep marked **D** for a **deny**. Use the movement keys or click open ground to reposition. Moving during the windup cancels the attack.
5. To go back to your starting location, right-click the **Return Portal** on the island or type `/lh exit`. Leaving during a PvP countdown or round forfeits the duel.

## Round length, restarts and results

**Choose a duration** of 1, 3, 5, 10 or 15 minutes, or use **−** and **+** to adjust by one minute. You can also type `/lh time 7` in the mode menu for a seven-minute round. The menu shows the total wave count. In PvP, the player who starts the duel sets the duration. It locks when they start waiting for an opponent.

**The first wave spawns** on both sides as the three-second countdown ends and the timer starts. A new wave spawns every 30 seconds. A one-minute round has 2 waves, a ten-minute round has 20 and a 60-minute round has 120. The scoreboard shows **Final wave** after the last spawn. Shots still in flight when time runs out score nothing.

**To restart** during the countdown or a live solo or AI round, click **Restart** at the bottom right of the scoreboard. This clears the lane, projectiles, attack cooldowns and scores, returns you to your starting position and begins a fresh three-second countdown. In PvP, **Restart Vote** asks your opponent to agree to a restart and side swap.

**To end early**, click **End** in solo or AI mode, **Forfeit** in PvP, or type `/lh end`. Play continues while you decide. Click **Continue** to cancel. Confirming ends the round immediately and clears shots still in flight. Solo shows your results so far. An AI round uses the current scores to decide the winner. **Confirming a PvP forfeit gives your opponent the win even if you're ahead.** You still have 30 seconds to agree to a rematch.

**Restarts and rematches keep your settings** for duration, attack styles, AI difficulty and catch-up. Scores and earned bonuses reset. Use `/lh menu` to change settings in solo or AI mode, or **Stop Waiting** in the PvP lobby. Starting a new session after leaving the island restores a ten-minute round, melee attacks, **Match Mine** for the AI and **Catch-up On**.

## Attack styles and scoring

Choose your own style in solo practice. Against the AI, you can set both styles independently. In PvP, each player chooses their own. Styles lock when the countdown starts and stay with each player after a side swap.

| Attack style | Range | Base damage | When damage lands | Last hit | Deny |
| --- | ---: | ---: | --- | ---: | ---: |
| Melee | 2.4 | 50 | On frame 8 | 10 points | 5 points |
| Ranged | 6 | 50 | Fires on frame 8 and hits on arrival | 15 points | 8 points |

**Your attack style sets the base points.** Melee and ranged creeps are worth the same to you. Misses cost no points. Solo practice shows your total score. Against another player or the AI, the higher score wins, including catch-up bonuses. Each side keeps its own scoring values in mixed-style matches. Ties go to the side with more last hits, then more denies. If both counts are equal, the result is a draw.

For example, with catch-up off, a ranged player with 18 last hits and 6 denies scores 318 points. A ranged opponent with 17 last hits and 8 denies scores 319 and wins by one point.

Ranged players and AI fire shots that travel at 12 world units per second. Against a stationary target 6 units away, allow 8 frames for the windup and 15 for flight, about 0.77 seconds in total. Moving targets change the flight time. Player and AI shots are larger and brighter than creep shots. Watch for allied projectiles already in flight to judge when to start your attack.

## Catch-up bonuses

The mode menu starts with **Catch-up On**. Click it to switch the bonus off. Solo practice has no catch-up bonus. Against the AI, only the human player can receive it. In PvP, either player can qualify when behind. The player who starts the duel chooses the setting, and the invitation shows it.

| Points behind | Damage and one-hit kill threshold | Extra points per last hit | Extra points per deny |
| --- | ---: | ---: | ---: |
| 0–29 | 50 | 0 | 0 |
| 30–59 | 55 | +2 | +1 |
| 60 or more | 60 | +4 | +2 |

The server uses the score gap **at the start of the frame when the attack lands**. All hits in that frame use the same gap. If the score changes while a shot is in flight, the tier at impact determines damage and bonus points.

Extra damage applies to every attack on a creep, including attacks on allies. Only killing blows earn points. As the gap closes, damage and extra points fall back to the lower tier. You keep points already earned. Windup, range, deny eligibility and wave timing stay the same.

For example, a ranged player 60 points behind earns 19 points for a last hit, including a 4-point bonus. If the opponent scores nothing, the gap drops to 41. A deny now earns 9 points, including a 1-point bonus.

## PvP duels

1. **Start a duel.** Enter the island, select your style, duration and catch-up setting, then click **PvP Duel**. You can wait up to 120 seconds. **Stop Waiting** or a timeout takes you back to the mode menu.
2. **Join a duel.** In the same surface world, right-click the portal near the Florid Postern or type `/lh`. Review the opponent and rules, then choose **Melee** or **Ranged**. Your selection initially matches the first player's. **Join** teleports you to the island. **Decline** leaves you where you are. If several people open invitations, their choices are independent. The first to confirm gets the spot.
3. **Play from your perspective.** Each player sees blue allies, red enemies and their own stats in the first row. Both players move at 6 world units per second, can walk through each other and cannot attack each other. Compete for the higher score.
4. **Agree to restart or play again.** Click **Restart Vote** during the round. The other player has 15 seconds to choose **Restart** or **Decline**. The requester can **Withdraw**. Play continues during voting. After a round, the results stay up for 30 seconds. Either player can choose **Rematch**. The other must click **Play Again** before the results timer expires. Both restarts and rematches swap starting sides, clear the score and start a fresh countdown.
5. **Leave or disconnect.** If either player leaves or disconnects during the countdown or round, the remaining player wins immediately. The session ends and both players return to their own starting locations. After the results appear, choosing **Return** or letting the 30-second window expire without agreement sends both players back and preserves the outcome.

The server resolves attacks on the frame they land. A shot fired first may arrive later. If both players' attacks could kill the same creep on the same frame, only one scores. The creep's **spawn wave** determines whose attack resolves first. Side 1 has priority on odd waves and side 2 on even waves. The player who started the duel begins on side 1. Swapping sides also swaps priority.

## Chat commands

| Command | Effect |
| --- | --- |
| `/lh` | Visit the island, or open an invitation if someone is waiting for a duel. |
| `/lh melee`, `/lh ranged` | Choose your attack style in the mode menu or PvP invitation. |
| `/lh ai_melee`, `/lh ai_ranged`, `/lh ai_follow` | In the mode menu, set the AI to melee, ranged or **Match Mine**. |
| `/lh assist_on`, `/lh assist_off` | Enable or disable catch-up bonuses in the mode menu. |
| `/lh time 5` | Set a five-minute round in the mode menu. Use any whole number from 1 to 60. |
| `/lh solo` | Start solo practice on the island. |
| `/lh easy`, `/lh normal`, `/lh hard` | Start an AI round on the island at the chosen difficulty. |
| `/lh pvp` | Wait for another player on the island. |
| `/lh join` | Join with the style selected in the invitation. Joining directly uses the first player's style. |
| `/lh restart` | Restart solo or AI practice immediately. In PvP, request or accept a restart or rematch with a side swap. |
| `/lh end` | Open the early finish prompt. In PvP, confirming forfeits the round and leaves the rematch option open. |
| `/lh decline` | Close an invitation, decline a restart or rematch, or withdraw your own request. |
| `/lh menu` | Stop waiting or end solo or AI practice and return to mode selection. |
| `/lh exit` | Return to your starting location. Leaving an active PvP duel counts as a loss. |

## Playing against the AI

The red opponent has an **AI** label and its difficulty above its head. It moves around the lane and competes for the same creeps. You and the AI cannot attack each other. Your blue allies are its enemies, and your red enemies are its allies.

**Match Mine** is the default AI style. You can also set it to **Melee** or **Ranged**. The AI uses its own range and projectile timing and follows the same deny threshold as you. It has no access to your attack commands.

| Difficulty | Decision interval | How it chooses when to attack |
| --- | ---: | --- |
| Easy | 0.4 s | Checks current HP and waits until the target has 30 HP or less. |
| Normal | 0.2 s | Predicts incoming creep shots already in flight. A ranged AI also accounts for its own shot's travel time. |
| Hard | 0.1 s | Also considers creep windups, time to move into range and the AI's own attack cooldown. |

The scoreboard updates both sides' last hits, denies, misses, last-hit percentages, bonuses, scores and lead. If you and the AI contest the same kill on the same frame, you have priority for creeps from odd waves. The AI has priority for creeps from even waves.

## Selecting a creep

Hover over a creep to highlight its model and give its health bar a gold border. If one creep obscures another, click the target's health bar. When bars overlap, the game selects the bar whose center is nearest the cursor. To move, point at open ground until the gold border disappears, then click.

Larger creep models and extra spacing between melee creeps make targets easier to pick. The clickable area scales with camera zoom. Attack range, damage and windup stay the same. Creeps do not block your movement.

## Reading health bars and timing attacks

Each bar shows current and maximum HP. The gold tick marks your current damage per hit and moves between 50, 55 and 60 as your catch-up tier changes. **Gold HP numbers mean one hit can kill the creep at your current damage.** Check for incoming projectiles before committing to a ranged shot.

You can attack an allied creep only **below half health**. The **D** marker appears at 149 HP or less for a melee creep and 99 HP or less for a ranged creep. It indicates that you can attack the ally. You still need the killing blow to score a deny.

If another source kills an enemy creep, it counts as a miss for you. Creeps that reach the end of the lane or survive until the round ends do not count. The scoreboard calculates **LH %** as last hits divided by the sum of last hits and misses.

Each click orders one attack on one target. If the target is too far away, you walk into range first. Moving during the windup, losing the target to another hit or being out of range at release cancels the attack without spending the cooldown. You can move immediately after melee contact or ranged release. The earliest next attack starts 30 frames after the previous attack began.

A shot already in flight tracks its original target even outside attack range. If that target dies first, the shot disappears and cannot switch targets. Ending, restarting or leaving a round clears all shots in flight.

| Unit | HP | Base damage | Range | Windup | Attack interval |
| --- | ---: | ---: | ---: | ---: | ---: |
| Melee player or AI | Protected | 50 | 2.4 | 8 frames | 30 frames |
| Ranged player or AI | Protected | 50 | 6 | 8 frames | 30 frames |
| Melee creep | 300 | 20 | 1.8 | 14 frames | 36 frames |
| Ranged creep | 200 | 30 | 6 | 24 frames | 45 frames |

The simulation runs at **30 frames per second**. Each side sends three melee creeps and one ranged creep down the lane every 30 seconds. Creeps only attack enemy creeps. Taking a hit never interrupts an attack in the arena. Training uses its own attack values, independent of equipment and character bonuses to normal attacks.

## World saves, multiplayer and troubleshooting

- **The island needs open ocean.** On first load, the mod looks for space clear of boats, existing objects and special areas. The fenced checkerboard arena measures 28 × 12 world units. Reloading the world reuses the island. If the turf changes, the arena closes and preserves your edits. Keep the lane clear of dropped items and buildings.
- **Can't enter?** Training is unavailable if the world lacks enough clear ocean. If the Florid Postern is too crowded for the entrance portal, try `/lh`. When a return point is blocked, the mod looks for a safe spot nearby.
- **Stuck inside the fence?** If you sailed to the island and logged out there while the mod was disabled, re-enabling it can put you inside the rebuilt fence. Type `/lh exit` to move outside it.
- **The world keeps running.** The arena supplies light and protects your health, hunger, sanity and temperature during training. Food can still spoil, world events can continue and character-specific mechanics may remain active.
- **Saving during training** records a safe return position at or near your pre-entry location. Restarting clears the lane and scores. Matches do not resume after a disconnect or world reload.
- **For local multiplayer**, check that all players and the host installed the same version and that the mod folder has only one `last_hit_simulation/` level.

## Development and verification

See [Contributing](../CONTRIBUTING.md) for the project layout, test commands and verification steps.
