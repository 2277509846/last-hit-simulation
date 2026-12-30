-- modmain selects the server setting before actions, prefabs or widgets load.
-- Older worlds have no saved value. Unknown values also use English.
local I18n = {}
local chinese = false

function I18n.SetLanguage(language)
    chinese = language == "zh"
end

function I18n.Text(en, zh)
    if chinese then return zh end
    return en
end

return I18n
