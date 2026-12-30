-- Exercise the frontend and world scripts in separate Lua 5.1 sandboxes.
package.path = "./scripts/?.lua;" .. package.path

local passed = 0
local function test(name, fn)
    fn()
    passed = passed + 1
    print("OK  " .. name)
end

local function info(locale)
    local env = { locale = locale }
    setfenv(assert(loadfile("modinfo.lua")), env)()
    return env
end

test("the mod list follows the game locale but every world defaults to English", function()
    for _, locale in ipairs({ "en", "zh", "zhr", "fr" }) do
        local mod = info(locale)
        local zh = locale == "zh" or locale == "zhr"
        assert(mod.name == (zh and "补刀训练场" or "Last Hit Trainer"))
        assert(mod.description:find("/lh", 1, true))
        local option = mod.configuration_options[1]
        assert(option.name == "language" and option.default == "en")
        assert(option.options[1].data == "en" and option.options[2].data == "zh")
    end
end)

local function read(path)
    local file = assert(io.open(path, "rb"))
    local data = file:read("*a")
    file:close()
    return data
end

test("mod selection atlas points to a complete KTEX icon", function()
    local mod = info("en")
    local atlas, tex = read(mod.icon_atlas), read(mod.icon)
    assert(atlas:find('filename="' .. mod.icon .. '"', 1, true))
    assert(atlas:find('name="' .. mod.icon .. '"', 1, true))
    assert(tex:sub(1, 4) == "KTEX")
    local function u16(i) return tex:byte(i) + 256 * tex:byte(i + 1) end
    local levels = math.floor(u16(6) / 32) % 32
    assert(levels == 9)
    local total = 8 + 10 * levels
    for level = 0, levels - 1 do
        local i, size = 9 + 10 * level, 256 / 2^level
        assert(u16(i) == size and u16(i + 2) == size)
        local bytes = u16(i + 6) + 65536 * u16(i + 8)
        assert(bytes == 16 * math.ceil(size / 4)^2)
        total = total + bytes
    end
    assert(total == #tex)
end)

local function startup(setting, dedicated, zh)
    for _, module in ipairs({ "lh/tuning", "lh/session", "lh/panelstrings" }) do
        package.loaded[module] = nil
    end
    local command, style, mode, hud
    local env = {
        GLOBAL = {
            TheWorld = { components = {} },
            TheNet = { IsDedicated = function() return dedicated end },
            COMMAND_PERMISSION = { USER = 1 },
        },
        GetModConfigData = function(key, use_local)
            assert(key == "language" and not use_local)
            return setting
        end,
        require = require,
        modimport = function()
            -- actions.lua loads tuning immediately. It must already be localized.
            style = require("lh/tuning").STYLES.ranged.name
            mode = require("lh/session").labels[3]
        end,
        AddUserCommand = function(key, spec)
            assert(key == "lh")
            command = spec
        end,
        AddPrefabPostInit = function() end,
        AddClassPostConstruct = function(key) hud = key end,
    }
    setfenv(assert(loadfile("modmain.lua")), env)()
    assert(style == (zh and "远程" or "Ranged") and mode == (zh and "普通" or "Normal"))
    assert(command.prettyname == (zh and "补刀训练场" or "Last Hit Trainer"))
    assert(command.desc:find(zh and "重开" or "restart", 1, true))
    assert((hud == "widgets/controls") == not dedicated)
    local said
    local player = {
        IsValid = function() return true end,
        components = { talker = { Say = function(_, text) said = text end } },
    }
    command.serverfn({}, player)
    assert(said:find(zh and "地表" or "surface", 1, true))
    local panel = require("lh/panelstrings")
    assert(panel.title == (zh and "补刀训练岛" or "Last Hit Island"))
end

test("host language applies before loading actions on both the server and clients", function()
    for _, dedicated in ipairs({ true, false }) do
        startup("en", dedicated, false)
        startup("zh", dedicated, true)
    end
end)

test("old worlds and malformed settings fall back to English", function()
    startup(nil, false, false)
    startup("zh", true, true)
    startup("unknown", true, false)
end)

print(passed .. " localization and icon tests passed")
