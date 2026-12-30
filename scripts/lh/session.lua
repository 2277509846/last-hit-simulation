local L = require("lh/i18n").Text

-- Shared IDs for the private HUD and the opponent's local nameplate.
return {
    OFF = 0, PREP = 1, PLAY = 2, RESULT = 3, MENU = 4, WAIT = 5, OFFER = 6,
    modes = { solo = 1, easy = 2, normal = 3, hard = 4, pvp = 5 },
    labels = L({ "Solo", "Easy", "Normal", "Hard", "PvP" }, { "单人练习", "简单", "普通", "困难", "真人对抗" }),
    results = { player = 1, bot = 2, draw = 3 },
    EARLY = 1, RESIGNED = 2, OPPONENT_RESIGNED = 3,
    WAIT_SECONDS = 120, VOTE_SECONDS = 15, RESULT_SECONDS = 30,
    REQUESTED = 1, RECEIVED = 2,
}
