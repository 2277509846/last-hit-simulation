-- Run from the project root with Lua 5.1. Exercise the real manager, arena,
-- match and bots with a private DST environment and a deterministic clock.
package.path = "./scripts/?.lua;" .. package.path
require("lh/i18n").SetLanguage("zh")
local T = require("lh/tuning")
local S = require("lh/session")
local now, passed = 0, 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print("OK  " .. name)
end

local function yes() return true end
local function no() return false end
local function noop() end
local function events(obj)
    obj.handlers = {}
    function obj:ListenForEvent(k, fn) assert(not self.handlers[k]); self.handlers[k] = fn end
    function obj:RemoveEventCallback(k, fn) assert(self.handlers[k] == fn); self.handlers[k] = nil end
    function obj:PushEvent(k, data) if self.handlers[k] then self.handlers[k](self, data) end end
    return obj
end

local site = { x = 100, z = 100, fence = { IsValid = yes } }
local View = {}
function View.new(_, first, mode, second, style, otherStyle)
    assert((mode == "pvp") == (second ~= nil))
    return setmetatable({ players = { first, second }, style = style, otherStyle = otherStyle }, { __index = View })
end
function View:Origin(team) return self.players[team].ox, self.players[team].oz end
function View:Clear() assert(not self.cleared); self.cleared = true end
function View:Spawn(u) u.inst = { _lh_unit = u, IsValid = yes } end
function View:InRange(target, team) return team ~= target.outOfRange end
function View:Strike(a)
    local p = self.players[a.team]
    assert(not p.manager:Hit(self.players[3 - a.team], a.target.inst, a.action))
    assert(p.manager:Hit(p, a.target.inst, a.action))
end

local modules = {
    ["lh/island"] = { Ensure = function(_, cb) cb(site) end, IsIntact = yes },
    ["lh/laneview"] = View,
}
local env = setmetatable({
    require = function(name) return modules[name] or require(name) end,
    Class = function(init)
        local cls = {}
        cls.__index = cls
        return setmetatable(cls, { __call = function(_, ...)
            local obj = setmetatable({}, cls)
            init(obj, ...)
            return obj
        end })
    end,
    GetTick = function() return now end,
    WORLD_TILES = { CHECKER = 1 }, COLLISION = { CHARACTERS = 1 },
    bit = { band = function(a, b) assert(b == 1); return a % 2 end },
    TheSim = { FindEntities = function() return {} end },
    IsTeleportingPermittedFromPointToPoint = yes,
}, { __index = _G })
local function loadModule(name)
    return setfenv(assert(loadfile("scripts/" .. name .. ".lua")), env)()
end
modules["lh/arena"] = loadModule("lh/arena")
local Manager = loadModule("components/lh_manager")

local function net(v)
    return { set = function(_, value)
        if type(v) == "number" then
            assert(type(value) == "number" and value >= 0 and value < 65536 and value % 1 == 0)
        else
            assert(type(value) == "string")
        end
        v = value
    end, value = function() return v end }
end
-- Use the mod's registered private fields so missing netvars fail here too.
local initHUD, command
local registration = setmetatable({
    GLOBAL = env, modimport = noop,
    AddPrefabPostInit = function(name, fn) if name == "player_classified" then initHUD = fn end end,
    AddUserCommand = function(name, spec) if name == "lh" then command = spec end end,
}, { __index = env })
env.COMMAND_PERMISSION = { USER = 1 }
env.TheNet = { IsDedicated = yes }
env.net_string = function() return net("") end
env.net_ushortint = function() return net(0) end
local function register(language)
    registration.GetModConfigData = function(key)
        if key == "language" then return language end
    end
    setfenv(assert(loadfile("modmain.lua")), registration)()
end
register("zh")

local function save(p) return { x = p.x, z = p.z } end
local function player(m, name, home, protected)
    local classified = {}
    initHUD(classified)
    local h = classified._lh
    local p = events({
        manager = m, name = name, home = home, x = home, z = -home, protected = protected,
        h = h, player_classified = classified, sg = { currentstate = { name = "idle" }, HasAnyStateTag = no },
        tags = { notarget = protected, noplayertarget = protected }, mask = protected and 4 or 5,
        GetCurrentPlatform = noop, GetSaveRecord = save, FacePoint = noop, ClearBufferedAction = noop, SnapCamera = noop,
        components = {
            health = { IsDead = no, invincible = protected, SetInvincible = function(c, v) c.invincible = v end },
            inventory = { IsHeavyLifting = no, ignorecombat = protected }, sanity = { ignore = protected },
            hunger = { paused = protected, IsPaused = function(c) return c.paused end,
                Pause = function(c) c.paused = true end, Resume = function(c) c.paused = false end },
        },
    })
    function p:IsValid() return not self.removed end
    function p:GetDisplayName() return name end
    function p:GetPosition() return { x = self.x, z = self.z } end
    function p:AddTag(tag) self.tags[tag] = true end
    function p:RemoveTag(tag) self.tags[tag] = nil end
    function p:HasTag(tag) return self.tags[tag] == true end
    function p:click(cmd, minutes) return m:Command(self, cmd, h.revision:value(), minutes) end
    p.components.talker = { Say = function(_, text) p.last = text end }
    p.Transform = { GetWorldPosition = function() return p.x, 0, p.z end }
    p.Physics = {
        Teleport = function(_, x, _, z) p.x, p.z = x, z end,
        GetCollisionMask = function() return p.mask end,
        ClearCollidesWith = function(_, bit) assert(p.mask == 5); p.mask = p.mask - bit end,
        CollidesWith = function(_, bit) assert(p.mask == 4); p.mask = p.mask + bit end,
    }
    return p
end

local function restored(...)
    for _, p in ipairs({...}) do
        assert(p.x == p.home and p.z == -p.home and p.GetSaveRecord == save)
        assert(p.h.phase:value() == S.OFF and p.h.minutes:value() == 0 and not next(p.handlers))
        assert(p.h.style:value() == 0 and p.h.points:value() == 0 and p.h.other_points:value() == 0)
        assert(p.h.confirm:value() == 0 and p.h.assist:value() == 0 and p.h.other_style:value() == 0)
        assert(p.h.tier:value() == 0 and p.h.bonus:value() == 0 and p.h.reason:value() == 0)
        for _, tag in ipairs({ "lh_training", "lh_playing", "lh_duel", "lh_team2", "lh_ranged" }) do assert(not p:HasTag(tag)) end
        local v, c = p.protected, p.components
        assert(c.health.invincible == v and c.hunger.paused == v and c.sanity.ignore == v and c.inventory.ignorecombat == v)
        assert(p:HasTag("notarget") == v and p:HasTag("noplayertarget") == v and p.mask == (v and 4 or 5))
    end
end

local function fresh()
    now = 0
    local loop = {}
    function loop:AddPostUpdateFn(fn) assert(not self.fn); self.fn = fn end
    function loop:RemovePostUpdateFn(fn) assert(self.fn == fn); self.fn = nil end
    env.TheWorld = events({
        ismastersim = true, HasTag = yes, components = { updatelooper = loop },
        DoTaskInTime = function(_, delay, fn) assert(delay == 0); fn() end,
        Map = { IsLandTileNoDocksAtPoint = yes, IsTemporaryTileAtPoint = no, IsPointInSharkBoiArena = no,
            IsPointInWagPunkArena = no, GetVirtualRoomSetNameAtPoint = noop, IsGroundTargetBlocked = no,
            IsDeployPointClear = yes, GetTileAtPoint = function() return 1 end },
    })
    local m = Manager(env.TheWorld)
    env.TheWorld.components.lh_manager = m
    local a, b, c = player(m, "A", 10, false), player(m, "B", 20, true), player(m, "C", 30, false)
    assert(m:Command(a) and a.h.phase:value() == S.MENU and loop.fn)
    assert(m.minutes == 10 and a.h.minutes:value() == 10)
    return m, a, b, c
end
local function advance(tick)
    assert(tick >= now)
    now = tick
    env.TheWorld.components.updatelooper.fn()
end
local function enemy(match)
    for _, u in ipairs(match.units) do
        if u.team == 2 then return u.inst end
    end
    error("expected a living red creep")
end
local function duel()
    local m, a, b, c = fresh()
    assert(a:click("pvp") and m:Command(b, "join"))
    assert(a.h.left:value() == 3 and b.h.left:value() == 3)
    advance(m.start)
    assert(m.phase == S.PLAY and a:HasTag("lh_playing") and b:HasTag("lh_playing"))
    assert(a.h.left:value() == 600 and b.h.left:value() == 600 and b.h.nextwave:value() == 30)
    return m, a, b, c
end

test("missing language defaults to English and a Chinese host localizes commands and prompts", function()
    register(nil)
    assert(command.prettyname == "Last Hit Trainer")
    local m, a, b = fresh()
    assert(not m:Command(b) and b.last:find("Last Hit Island"))
    assert(not a:click("time", 61) and a.last:find("1 to 60") and a.last:find("/lh time 5"))
    assert(a:click("pvp") and not a:click("ranged") and a.last:find("locked"))
    b.sg.HasAnyStateTag = yes
    assert(not m:Command(b, "join") and b.last:find("on foot"))
    b.sg.HasAnyStateTag = no
    assert(m:Command(b, "join") and a:click("exit"))
    assert(a.last:find("forfeited") and b.last:find("You win"))
    restored(a, b)
    assert(not m:Command(b, "join") and b.last:find("/lh") and b.last:find("Last Hit Island"))
    register("zh")
    assert(command.prettyname == "补刀训练场")
    assert(not m:Command(b, "join") and b.last:find("前往训练岛"))
end)

test("the menu validates whole minutes and processes rapid clicks without a network round trip", function()
    local m, a, b = fresh()
    assert(T.DURATION == 600 * T.FPS and T.Duration(10) == T.DURATION and T.Waves(10) == 20)
    local menu = a.h.revision:value()
    assert(m:Command(a, "time", nil, "17") and a.h.minutes:value() == 17)
    assert(not m:Command(b, "time", nil, 5) and not a:click("time"))
    for _, value in ipairs({ -1, 0, 1.5, 61, math.huge, 0/0, "", "abc", "0", "2.5", "61",
        "1e1", "0x10", true, {} }) do
        assert(not a:click("time", value))
        assert(a.h.minutes:value() == 17 and m.minutes == 17 and not m.match)
    end
    assert(a:click("time", 1))
    a:click("shorter")
    assert(a.h.minutes:value() == 1 and m.minutes == 1)
    for _, cmd in ipairs({ "longer", "longer", "shorter", "longer", "ranged" }) do
        assert(m:Command(a, cmd, menu))
    end
    assert(m.minutes == 3 and a.h.minutes:value() == 3 and a.h.revision:value() == menu)
    assert(m:Command(a, "easy", menu) and m.match.duration == 180 * T.FPS)
    assert(m.match.style == T.STYLES.ranged and not m:Command(a, "longer", menu))
    assert(not a:click("time", 7) and not a:click("shorter"))
    advance(m.start)
    assert(a.h.left:value() == 180 and not a:click("longer"))
    assert(a:click("restart") and m.match.duration == T.Duration(3))
    assert(a:click("menu") and m.minutes == 3 and a.h.minutes:value() == 3)
    assert(not m:Command(a, "time", menu, 8) and a:click("time", "60"))
    a:click("longer")
    assert(m.minutes == 60 and a.h.minutes:value() == 60)
    assert(a:click("exit") and m.minutes == nil)
    restored(a)
    assert(m:Command(a) and m.minutes == 10 and a.h.minutes:value() == 10 and a:click("exit"))
end)

test("one-minute duels keep the wait, invitation, result and rematch clocks separate", function()
    local m, a, b = fresh()
    assert(a:click("time", 1) and a:click("pvp") and m:Command(b))
    assert(a.h.left:value() == 120 and b.h.phase:value() == S.OFFER and b.h.minutes:value() == 1)
    assert(not a:click("longer") and not b:click("time", 10))
    advance(m.deadline - 1)
    assert(b.h.left:value() == 1 and b.h.minutes:value() == 1 and m.minutes == 1)
    advance(m.deadline)
    assert(m.phase == S.MENU and a.h.minutes:value() == 1)
    restored(b)
    assert(a:click("pvp") and m:Command(b) and b:click("join"))
    local first = m.match
    assert(first.duration == 60 * T.FPS and first.duration == T.Duration(1))
    for _, p in ipairs({a, b}) do
        assert(p.h.minutes:value() == 1 and p.h.left:value() == 3)
        assert(not p:click("time", 8) and not p:click("longer"))
    end
    advance(m.start)
    local finish = m.start + first.duration
    assert(m.deadline == finish and a.h.left:value() == 60 and b.h.nextwave:value() == 30)
    assert(not m:Command(a, "time", nil, "20") and not b:click("longer"))
    advance(m.start + T.INTERVAL)
    assert(a.h.wave:value() == 2 and a.h.nextwave:value() == 0 and b.h.left:value() == 30)
    advance(finish - 1)
    assert(m.phase == S.PLAY and a.h.left:value() == 1 and first.last == first.duration - 1)
    local target = enemy(first)
    assert(m:CanAttack(a, target))
    now = finish -- A click can reach the server before its post-update callback.
    assert(not m:CanAttack(a, target))
    advance(finish)
    assert(m.phase == S.RESULT and not m.match and first.view.cleared and first.wave == T.Waves(1))
    assert(b.h.left:value() == 30 and b.h.minutes:value() == 1 and not a:click("time", 9))
    assert(a:click("restart") and b:click("restart") and m:Team(a) == 2)
    assert(m.match.duration == first.duration and m.minutes == 1 and a.h.minutes:value() == 1)
    advance(m.start)
    assert(b.h.left:value() == 60 and b:click("exit") and m.minutes == nil)
    restored(a, b)
    assert(m:Command(b) and b.h.minutes:value() == 10 and b:click("exit"))
end)

test("a sixty-minute round continues past ten minutes and stops after exactly 120 waves", function()
    local m, a = fresh()
    assert(a:click("time", 60) and a:click("solo"))
    local match = m.match
    assert(match.duration == 3600 * T.FPS and T.Waves(60) == 120)
    advance(m.start)
    assert(a.h.left:value() == 3600)
    advance(m.start + T.DURATION)
    assert(m.phase == S.PLAY and a.h.left:value() == 3000)
    assert(a.h.wave:value() == 21 and a.h.nextwave:value() == 30)
    local attack = assert(m:BeginAttack(a, enemy(match), {}))
    m:CancelAttack(a, attack)
    advance(m.start + match.duration - 1)
    assert(a.h.left:value() == 1 and a.h.wave:value() == 120 and a.h.nextwave:value() == 0)
    advance(m.start + match.duration)
    assert(m.phase == S.RESULT and match.last == match.duration - 1 and match.view.cleared)
    assert(a.h.wave:value() == 120 and a.h.minutes:value() == 60 and not a:click("shorter"))
    assert(a:click("restart") and m.match.duration == T.Duration(60) and a:click("exit"))
    restored(a)
end)

test("joining requires confirmation, cancellation closes offers, stale joins cannot bypass the wait limit", function()
    local m, a, b = fresh()
    assert(a:click("pvp") and a.h.left:value() == 120 and not a:click("solo"))
    assert(not m:Command(b, "join", a.h.revision:value()))
    assert(m:Command(b) and b.h.phase:value() == S.OFFER and b.x == b.home and b.h.opponent:value() == a.name)
    local old = b.h.revision:value()
    assert(b:click("decline") and not m:Command(b, "join", old))
    restored(b)
    assert(m:Command(b) and not m:Command(b, "join", old) and a:click("menu") and m.phase == S.MENU)
    restored(b)
    assert(a:click("pvp") and m:Command(b) and not m:Command(b, "join", old))
    advance(m.deadline - 1)
    assert(a.h.left:value() == 1 and b.h.left:value() == 1)
    now = m.deadline -- The RPC arrives before this tick's post-update callback.
    assert(not b:click("join") and m.phase == S.MENU and not m.match)
    assert(a:click("exit"))
    restored(a, b)
end)

test("first confirmed guest reserves both seats and closes competing offers", function()
    local m, a, b, c = fresh()
    assert(a:click("pvp") and m:Command(b) and m:Command(c))
    local invite = b.h.revision:value()
    assert(c:click("decline") and m:Command(c) and b.h.revision:value() == invite)
    assert(b:click("join") and m.phase == S.PREP and not m.match.bot)
    assert(not c:click("join") and not m:Command(c, "join") and not m:Command(c))
    assert(not a:click("menu") and not b:click("solo"))
    assert(a.h.opponent:value() == b.name and b.h.opponent:value() == a.name)
    for team, p in ipairs({a, b}) do
        assert(p.h.team:value() == team and p:HasTag("lh_team2") == (team == 2))
        assert(p:HasTag("lh_duel") and p:HasTag("noplayertarget") and p.mask == 4)
        assert(p.components.health.invincible and p.components.hunger.paused and not p:HasTag("lh_playing"))
        local record = p:GetSaveRecord()
        assert(record.x == p.home and record.z == -p.home and p.x ~= p.home)
    end
    restored(c)
    assert(a:click("exit") and b.last:find("获胜") and a.last:find("判负"))
    restored(a, b)
end)

test("pending votes allow both attacks, reject stale answers and expire before late acceptance", function()
    local m, a, b, c = duel()
    local match = m.match
    local blue, red = match.units[1], match.units[2]
    blue.hp, red.hp = T.PLAYER_DAMAGE, T.PLAYER_DAMAGE
    red.inst.outOfRange = 2
    assert(not m:BeginAttack(c, red.inst, {}) and not m:BeginAttack(b, red.inst, {}))
    assert(a:click("restart") and a:click("restart") and m.match == match)
    assert(a.h.vote:value() == S.REQUESTED and b.h.vote:value() == S.RECEIVED and b.h.vote_left:value() == 15)
    local old = b.h.revision:value()
    local attack = assert(m:BeginAttack(a, red.inst, {}))
    m:CancelAttack(b, attack)
    assert(m:BeginAttack(b, blue.inst, {}))
    advance(m.start + T.PLAYER_WINDUP)
    assert(a.h.hits:value() == 1 and b.h.hits:value() == 1 and match.last == T.PLAYER_WINDUP)
    assert(b:click("decline") and not m.vote and a.h.vote:value() == 0)
    assert(a:click("restart") and not m:Command(b, "restart", old))
    advance(m.vote.deadline - 1)
    assert(b.h.vote_left:value() == 1)
    now = m.vote.deadline
    assert(not b:click("restart") and not m.vote and m.match == match and m.phase == S.PLAY)
    assert(a:click("exit"))
    restored(a, b)
end)

test("two approvals swap sides and clear the old round without losing either return point", function()
    local m, a, b = duel()
    local prev = m.match
    prev.hits = 4
    assert(b:click("restart") and a:click("restart"))
    assert(m.phase == S.PREP and prev.view.cleared and m.match ~= prev and not m.vote)
    assert(m:Team(a) == 2 and m:Team(b) == 1 and a:HasTag("lh_team2") and not b:HasTag("lh_team2"))
    assert(a.x > site.x and b.x < site.x and not a:HasTag("lh_playing"))
    assert(a.h.hits:value() == 0 and b.h.other_hits:value() == 0)
    advance(m.start)
    assert(not m:CanAttack(a, prev.units[1].inst) and m:CanAttack(a, m.match.units[1].inst))
    assert(a:click("exit") and b.last:find("获胜"))
    restored(a, b)
end)

test("disconnects and player events release both seats once and leave the arena reusable", function()
    for _, event in ipairs({ "ms_playerleft", "player_despawn", "death", "ms_becameghost", "onremove" }) do
        local m, a, b, c = duel()
        assert(b:click("restart"))
        if event == "ms_playerleft" then m.inst:PushEvent(event, b) else b:PushEvent(event) end
        m.inst:PushEvent("ms_playerleft", b)
        assert(m.phase == S.OFF and not m.vote and not m.inst.components.updatelooper.fn)
        assert(a.last:find("获胜") and b.last:find("判负"))
        restored(a, b)
        assert(m:Command(c) and c:click("exit"))
        restored(c)
    end
end)

test("a lost entity still frees the lane and a failed arena check cancels without a forfeit", function()
    local m, a, b, c = duel()
    local record = a:GetSaveRecord()
    a.removed = true
    advance(now + 1)
    assert(record.x == a.home and record.z == -a.home and b.last:find("获胜"))
    restored(b)
    assert(m:Command(c) and c:click("pvp") and m:Command(b, "join"))
    advance(m.start)
    b.x = site.x + 30
    advance(now + 1)
    assert(m.phase == S.OFF and c.last == b.last and not c.last:find("判负"))
    restored(b, c)
end)

test("both perspectives retain scores and the correct outcome for exactly 30 seconds", function()
    for _, result in ipairs({ {5, 4, 1, 2}, {4, 4, 2, 1}, {4, 4, 3, 3} }) do
        local m, a, b = duel()
        advance(m.start + T.DURATION - 1)
        local first, second = m.match, m.match:Side(2)
        first.hits, second.hits = result[1], result[2]
        first.denies, second.denies = 2, result[3] == 3 and 2 or 3
        first.misses, second.misses = 8, 9
        advance(m.start + T.DURATION)
        assert(not m.match and first.view.cleared and m.phase == S.RESULT and a.h.left:value() == 30)
        assert(a.h.winner:value() == result[3] and b.h.winner:value() == result[4])
        assert(a:click("restart") and b.h.vote_left:value() == 30)
        advance(now + 30 * T.FPS - 1)
        assert(b.h.left:value() == 1 and b.h.winner:value() == result[4])
        assert(a.h.other_hits:value() == second.hits and b.h.other_hits:value() == first.hits)
        assert(a.h.other_denies:value() == second.denies and b.h.other_misses:value() == first.misses)
        if result[3] == 3 then
            assert(b:click("restart") and m.phase == S.PREP and m:Team(b) == 1)
            advance(now + 1)
            assert(m.phase == S.PREP and b:click("exit"))
        else
            advance(now + 1)
            assert(m.phase == S.OFF and not b:click("restart") and not b.last)
        end
        restored(a, b)
    end
end)

test("an expired result cannot be extended by a last-tick rematch confirmation", function()
    local m, a, b = duel()
    advance(m.start + T.DURATION - 1)
    assert(a:click("restart"))
    local previous = b.h.revision:value()
    advance(m.start + T.DURATION)
    assert(not m.vote and not m:Command(b, "restart", previous))
    advance(now + 29 * T.FPS)
    assert(a:click("restart") and b.h.vote_left:value() == 1)
    now = now + T.FPS
    assert(not b:click("restart") and m.phase == S.OFF)
    restored(a, b)
end)

test("solo and AI retain instant restart, mode selection and unrestricted result time", function()
    local m, a, b = fresh()
    for _, mode in ipairs({ "solo", "easy", "normal", "hard" }) do
        assert(a:click(mode) and m.mode == mode and a.h.mode:value() == S.modes[mode])
        assert((m.match.bot == nil) == (mode == "solo") and not a:HasTag("lh_duel"))
        advance(m.start)
        local prev = m.match
        assert(a:click("restart") and m.match ~= prev and prev.view.cleared and not m.vote)
        advance(m.start + T.DURATION)
        advance(now + 31 * T.FPS)
        assert(m.phase == S.RESULT and a.h.winner:value() == (mode == "solo" and 0 or 2))
        assert(a:click("menu") and m.phase == S.MENU)
    end
    assert(a:click("exit"))
    restored(a, b)
end)

test("invitations default to the host style and both choices lock at the start", function()
    local m, a, b = fresh()
    assert(m.seats[1].style == T.STYLES.melee and a.h.style:value() == 1)
    local menu = a.h.revision:value()
    assert(a:click("ranged") and a.h.style:value() == 2)
    assert(m:Command(a, "pvp", menu) and m:Command(b))
    assert(b.h.style:value() == 2 and not b:HasTag("lh_ranged"))
    assert(not a:click("melee") and b:click("melee") and b:click("ranged"))
    assert(b:click("join") and m.match.style == T.STYLES.ranged and m.match.view.style == m.match.style)
    assert(a:HasTag("lh_ranged") and b:HasTag("lh_ranged"))
    assert(not a:click("melee") and not b:click("melee"))
    advance(m.start)
    assert(not m:Command(a, "melee", menu) and not m:Command(b, "melee"))
    assert(a:click("restart") and b:click("restart") and m:Team(a) == 2)
    assert(m.match.style == T.STYLES.ranged and a:HasTag("lh_ranged") and b:HasTag("lh_ranged"))
    assert(a:click("exit"))
    restored(a, b)
    assert(m:Command(b) and b.h.style:value() == 1 and b:click("exit"))
end)

test("the server scores a released projectile on arrival and clears flights on restart", function()
    local m, a, b = fresh()
    assert(a:click("ranged") and a:click("pvp") and m:Command(b, "join"))
    local function fire(p, team)
        local u = m.match.units[2]
        u.hp = T.PLAYER_DAMAGE
        p.ox, p.oz = u.x - 5, u.z
        local shot = assert(m:BeginAttack(p, u.inst, {}))
        assert(shot.team == team)
        advance(m.start + T.PLAYER_WINDUP)
        assert(shot.flying and u.hp == T.PLAYER_DAMAGE and p.h.points:value() == 0)
        m:CancelAttack(p, shot)
        p.ox = -10
        return u
    end
    advance(m.start)
    local target = fire(a, 1)
    advance(m.start + 25)
    assert(target.dead and a.h.points:value() == 15 and b.h.other_points:value() == 15)
    assert(b:click("restart") and a:click("restart"))
    advance(m.start)
    target = fire(a, 2)
    advance(m.start + 25)
    assert(target.dead and a.h.points:value() == 8 and b.h.other_points:value() == 8)
    assert(b.h.misses:value() == 1 and b.h.points:value() == 0)
    assert(b:click("restart") and a:click("restart"))
    advance(m.start)
    local old = m.match
    target = fire(b, 2)
    assert(b:click("restart") and a:click("restart") and old.view.cleared)
    advance(m.start + 25)
    assert(not target.dead and a.h.points:value() == 0 and b.h.points:value() == 0)
    assert(a:click("exit"))
    restored(a, b)
end)

test("ranged result prioritizes points, preserves snapshots and swaps cleanly on rematch", function()
    local m, a, b = fresh()
    assert(a:click("ranged") and a:click("pvp") and m:Command(b, "join"))
    advance(m.start + T.DURATION - 1)
    m.match.hits, m.match.denies = 18, 6
    m.match.guest.hits, m.match.guest.denies = 17, 8
    advance(m.start + T.DURATION)
    assert(a.h.winner:value() == 2 and b.h.winner:value() == 1)
    assert(a.h.points:value() == 318 and b.h.points:value() == 319)
    assert(a.h.other_points:value() == 319 and b.h.other_points:value() == 318)
    assert(not a:HasTag("lh_ranged") and a.h.style:value() == 2 and not a:click("melee"))
    assert(b:click("restart"))
    advance(now + T.FPS)
    assert(b.h.points:value() == 319 and a.h.points:value() == 318)
    assert(a:click("restart") and m:Team(b) == 1 and m.match.style == T.STYLES.ranged)
    assert(a.h.points:value() == 0 and b.h.points:value() == 0 and a:HasTag("lh_ranged"))
    assert(b:click("exit"))
    restored(a, b)
end)

test("both styles run full solo and all AI rounds with matching published scores", function()
    local m, a = fresh()
    for _, key in ipairs({ "ranged", "melee" }) do
        local style = T.STYLES[key]
        assert(a:click(key))
        for _, mode in ipairs({ "solo", "easy", "normal", "hard" }) do
            assert(a:click(mode) and m.match.style == style and m.match.view.style == style)
            assert(a:HasTag("lh_ranged") == (key == "ranged"))
            assert(not a:click(key == "ranged" and "melee" or "ranged"))
            assert(a:click("restart") and m.match.style == style)
            local bot = m.match.bot
            assert(mode == "solo" and not bot or bot and bot.style == style)
            advance(m.start + T.DURATION)
            assert(a.h.style:value() == style.id and a.h.wave:value() == 20)
            assert(a.h.other_points:value() == (bot and T.Points(style, bot.hits, bot.denies) or 0))
            assert(not a:HasTag("lh_ranged") and a:click("menu") and m.seats[1].style == style)
        end
    end
    assert(a:click("exit"))
    restored(a)
end)

test("registered slash commands route mixed settings and require confirmation before ending", function()
    local m, p = fresh()
    local function send(...)
        local params = {}
        for i, value in ipairs({...}) do params[command.params[i]] = tostring(value) end
        command.serverfn(params, p)
    end
    send("time", 5)
    send("ai_ranged")
    send("assist_off")
    send("easy")
    assert(m.match.bot.style == T.STYLES.ranged and m.match.duration == T.Duration(5) and not m.match.assist)
    send("end")
    assert(m.phase == S.PREP and p.h.confirm:value() == 1)
    send("end_confirm", 0, p.h.revision:value())
    assert(m.phase == S.RESULT and p.h.reason:value() == S.EARLY)
    send("exit")
    restored(p)
end)

test("multiple visitors choose independently and their settings follow them through side swaps", function()
    local m, a, b, c = fresh()
    assert(a:click("ranged") and a:click("assist_off") and a:click("pvp"))
    assert(a.h.other_style:value() == 0 and not a:click("assist_on"))
    assert(m:Command(b) and m:Command(c))
    local token = b.h.revision:value()
    assert(b.h.style:value() == 2 and b.h.other_style:value() == 2 and b.h.assist:value() == 0)
    assert(b:click("melee") and not b:click("ai_ranged") and not b:click("assist_on"))
    assert(m:Command(b) and b.h.style:value() == 1 and c.h.style:value() == 2)
    assert(c:click("decline") and m:Command(c) and c.h.style:value() == 2)
    assert(m:Command(b, "join", token) and not m:Command(b, "ranged", token))
    restored(c)
    for i = 1, 3 do
        assert(m:Team(a) == (i % 2 == 1 and 1 or 2))
        assert(a.h.style:value() == 2 and a.h.other_style:value() == 1 and a:HasTag("lh_ranged"))
        assert(b.h.style:value() == 1 and b.h.other_style:value() == 2 and not b:HasTag("lh_ranged"))
        assert(m.match:Side(m:Team(a)).style == T.STYLES.ranged)
        assert(m.match:Side(m:Team(b)).style == T.STYLES.melee)
        assert(m.match.style == m.match.view.style and m.match.guest.style == m.match.view.otherStyle)
        assert(not m.match.assist and a.h.assist:value() == 0 and b.h.assist:value() == 0)
        assert(not b:click("assist_on") and not a:click("ai_melee"))
        advance(m.start)
        if i ~= 3 then assert(a:click("restart") and b:click("restart")) end
    end
    assert(b:click("exit") and m:Command(b) and b.h.assist:value() == 1)
    assert(b:click("exit"))
    restored(a, b)
end)

test("AI follows by default, manual style persists until reset and solo never has an assist", function()
    local m, p = fresh()
    assert(p.h.assist:value() == 1 and p.h.ai_follow:value() == 1)
    assert(p:click("ranged") and p.h.other_style:value() == 2)
    assert(p:click("ai_melee") and p.h.ai_follow:value() == 0 and p.h.other_style:value() == 1)
    assert(p:click("solo") and p.h.assist:value() == 0 and p.h.other_style:value() == 0)
    assert(not m.match.assist and p:click("menu") and p.h.assist:value() == 1)
    for _, mode in ipairs({"easy", "normal", "hard"}) do
        assert(p:click("ranged") and p:click("ai_melee") and p:click(mode))
        assert(m.match.bot.style == T.STYLES.melee and p.h.other_style:value() == 1)
        assert(not p:click("ai_ranged") and not p:click("assist_off"))
        assert(p:click("restart") and p.h.style:value() == 2 and m.match.bot.style == T.STYLES.melee)
        assert(p:click("menu") and p:click("ai_ranged") and p:click("melee") and p:click(mode))
        assert(p.h.other_style:value() == 2 and m.match.bot.style == T.STYLES.ranged)
        assert(p:click("menu") and p:click("ai_follow") and p.h.other_style:value() == 1)
    end
    assert(p:click("assist_off") and p:click("normal") and not m.match.assist)
    assert(p:click("menu") and p:click("assist_on") and p:click("normal") and m.match.assist)
    assert(p:click("exit"))
    restored(p)
end)

test("solo and AI ending requires a current confirmation, freezes results and clears all entities", function()
    local m, p = fresh()
    assert(not p:click("end") and p:click("time", 3) and p:click("solo"))
    assert(not p:click("end_confirm") and p:click("end") and p.h.confirm:value() == 1)
    local old = p.h.revision:value()
    assert(p:click("end_cancel") and p.h.confirm:value() == 0 and not p:click("end_confirm"))
    assert(p:click("end") and not m:Command(p, "end_confirm", old) and p:click("end_confirm"))
    assert(m.phase == S.RESULT and p.h.reason:value() == S.EARLY and p.h.winner:value() == 0)
    assert(p.h.elapsed:value() == 0 and p.h.wave:value() == 0 and not p:click("end"))
    assert(p:click("menu") and p:click("ranged") and p:click("ai_melee") and p:click("hard"))
    local match = m.match
    advance(m.start)
    assert(p:click("end") and not p:click("restart"))
    advance(m.start + T.FPS * 3)
    assert(p.h.left:value() == 177 and p.h.confirm:value() == 1)
    match.bot.hits = 6
    local target = enemy(match)._lh_unit
    match:Damage(target, target.hp, true, false)
    assert(p:click("end_confirm") and match.view.cleared and m.match == nil)
    assert(p.h.elapsed:value() == 3 and p.h.wave:value() == 1 and p.h.reason:value() == S.EARLY)
    assert(p.h.winner:value() == 2 and p.h.points:value() == 19 and p.h.bonus:value() == 4)
    assert(p.h.other_points:value() == 60 and p.h.other_bonus:value() == 0)
    assert(not p:HasTag("lh_playing") and not p:click("end_confirm"))
    advance(now + 60 * T.FPS)
    assert(p.h.points:value() == 19 and p.h.elapsed:value() == 3 and p.h.reason:value() == S.EARLY)
    assert(p:click("restart") and p.h.confirm:value() == 0 and p.h.reason:value() == 0)
    assert(p.h.elapsed:value() == 0 and p.h.bonus:value() == 0 and p.h.other_points:value() == 0)
    assert(m.match.bot.style == T.STYLES.melee and p.h.style:value() == 2 and m.minutes == 3)
    assert(p:click("exit"))
    restored(p)
end)

test("PvP surrender overrides a lead, preserves both perspectives and permits rematch", function()
    local m, a, b = fresh()
    assert(a:click("pvp") and m:Command(b) and b:click("ranged") and b:click("join"))
    advance(m.start + T.FPS)
    local match = m.match
    match.hits = 6
    m:Publish()
    assert(b.h.tier:value() == 2 and a.h.other_tier:value() == 2 and a.h.tier:value() == 0)
    local target = match.units[1]
    match:Damage(target, target.hp, false, true)
    m:Publish()
    assert(b.h.points:value() == 19 and a.h.other_points:value() == 19)
    assert(a.h.other_bonus:value() == 4 and b.h.bonus:value() == 4 and b.h.tier:value() == 1)
    assert(b:click("restart"))
    local other = b.h.revision:value()
    assert(a:click("end") and b.h.confirm:value() == 0 and b.h.revision:value() == other)
    assert(b:click("end") and a:click("end_confirm") and not b:click("end_confirm"))
    assert(m.phase == S.RESULT and match.view.cleared and not m.vote and not m.match)
    assert(a.h.winner:value() == 2 and b.h.winner:value() == 1 and b.h.left:value() == 30)
    assert(a.h.reason:value() == S.RESIGNED and b.h.reason:value() == S.OPPONENT_RESIGNED)
    assert(b.h.tier:value() == 0 and b.h.confirm:value() == 0 and b.h.bonus:value() == 4)
    advance(now + 10 * T.FPS)
    assert(a.h.reason:value() == S.RESIGNED and a.h.elapsed:value() == 1 and b.h.points:value() == 19)
    assert(a:click("restart") and b:click("restart") and m:Team(a) == 2 and m:Team(b) == 1)
    assert(b:HasTag("lh_ranged") and b.h.bonus:value() == 0 and a.h.reason:value() == 0)
    assert(a:click("end") and a:click("end_confirm") and b.h.winner:value() == 1)
    advance(m.deadline)
    restored(a, b)
end)

test("a vote accepted or time expiring first invalidates a pending surrender", function()
    local m, a, b = duel()
    assert(a:click("restart") and a:click("end"))
    local old = a.h.revision:value()
    assert(b:click("restart") and not m:Command(a, "end_confirm", old))
    assert(m.phase == S.PREP and a.h.confirm:value() == 0)
    advance(m.start + m.match.duration - 1)
    assert(a:click("end"))
    now = m.deadline
    assert(not a:click("end_confirm") and m.phase == S.RESULT and a.h.reason:value() == 0)
    assert(a.h.winner:value() == 3 and b.h.winner:value() == 3 and a.h.elapsed:value() == 600)
    assert(a:click("exit"))
    restored(a, b)
end)

test("live lethal threshold and score tier move together after a mixed PvP hit and reset on swap", function()
    local m, a, b = fresh()
    assert(a:click("pvp") and m:Command(b) and b:click("ranged") and b:click("join"))
    advance(m.start)
    local match = m.match
    match.guest.hits = 4
    local red = match.units[2]
    red.hp = 60
    m:Publish()
    assert(T.Damage(a.h.tier:value()) == 60 and T.Damage(b.h.tier:value()) == 50)
    assert(m:BeginAttack(a, red.inst, {}))
    advance(m.start + T.PLAYER_WINDUP)
    assert(red.dead and a.h.points:value() == 14 and b.h.other_bonus:value() == 4)
    assert(T.Damage(a.h.tier:value()) == 55 and b.h.other_tier:value() == 1)
    assert(a:click("restart") and b:click("restart"))
    assert(T.Damage(a.h.tier:value()) == 50 and b.h.other_tier:value() == 0)
    assert(a.h.bonus:value() == 0 and a.h.points:value() == 0 and b:click("exit"))
    restored(a, b)
end)

print(string.format("%d session tests passed", passed))
