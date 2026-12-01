local _, ns = ...

ns.TestData.Register("route", function(c)
    local stop = c.Stop(11, "Valley of Strength")
    local where = { mapID = 1454, x = 0.54, y = 0.67, zone = "Orgrimmar", subZone = "Valley of Strength" }
    local made = ns.Workmanship.Add(c.j, {
        t = stop.to - 240, level = 11, kind = "craft", name = "Linen Cloak", itemID = 2570,
        recipeID = 2387, recipeName = "Linen Cloak", profession = "Tailoring",
        quantity = 1, itemGUID = "Item-Test-Workmanship",
    }, where)
    ns.Workmanship.Wear(c.j, made.itemGUID, 11, stop.to - 120)
    local lake = c.Stop(12, "Windshear Crag")
    ns.Workmanship.Add(c.j, { t = lake.to - 300, level = 12, kind = "fish", name = "Raw Longjaw Mud Snapper",
        itemID = 6289, quantity = 3 }, { mapID = 1442, x = 0.73, y = 0.59, subZone = "Windshear Crag" })
end)

-- An opt-in, short trace for the real Forever client. The chat output
-- keeps operation and recipe numbers, quantities, and field availability.
-- Item GUIDs and links are inspected for the comparison and never printed.
local probeEnd, limit, token = 0, 0, nil
local function Trace(words, ...)
    if limit <= 0 or ns.Now() > probeEnd then return end
    limit = limit - 1
    ns.Print("craft probe: " .. words, ...)
end

local function Field(value)
    if ns.IsSecret(value) then return "secret" end
    local kind = type(value)
    if kind == "number" or kind == "boolean" then return tostring(value) end
    return value == nil and "missing" or "present"
end

local function Register(event, callback)
    if not C_EventUtils or not C_EventUtils.IsEventValid or ns.Plain(C_EventUtils.IsEventValid(event)) ~= false then
        ns.On(event, callback)
    end
end

Register("TRADE_SKILL_CRAFT_BEGIN", function(_, recipe) Trace("begin spell=%s", Field(recipe)) end)
Register("UPDATE_TRADESKILL_CAST_STOPPED", function() Trace("cast stopped") end)
Register("TRADE_SKILL_CLOSE", function() Trace("profession closed") end)
Register("NEW_RECIPE_LEARNED", function(_, recipe) Trace("new recipe=%s", Field(recipe)) end)
Register("LEARNED_SPELL_IN_SKILL_LINE", function(_, spell, _, guild)
    Trace("learned spell=%s guild=%s", Field(spell), Field(guild))
end)
Register("TRADE_SKILL_ITEM_CRAFTED_RESULT", function(_, payload)
    if limit <= 0 or ns.Now() > probeEnd then return end
    local data = ns.Plain(payload)
    if type(data) ~= "table" then Trace("result payload=%s", Field(payload)); return end
    Trace("result operation=%s item=%s quantity=%s multicraft=%s enchant=%s reward=%s guid=%s link=%s",
        Field(data.operationID), Field(data.itemID), Field(data.quantity), Field(data.multicraft),
        Field(data.isEnchant), Field(data.firstCraftReward), Field(data.itemGUID), Field(data.hyperlink))
    local guid, link = ns.Plain(data.itemGUID), ns.Plain(data.hyperlink)
    if ns.Plain(data.isEnchant) ~= true or type(guid) ~= "string" or not guid:match("^Item%-")
        or type(link) ~= "string" or not C_Item or not C_Item.GetItemLinkByGUID then return end
    local step, expected = token, link:match("|H(item:%d+:%d+):")
    local function Result(when)
        local observed = ns.Plain(C_Item.GetItemLinkByGUID(guid))
        local matched = expected ~= nil and type(observed) == "string" and observed:match("|H(item:%d+:%d+):") == expected
        Trace("enchant target %s matches=%s", when, Field(matched))
    end
    Result("at result")
    ns.After(0.5, function() if token == step then Result("after settling") end end)
end)
ns.OnChat("CHAT_MSG_LOOT", function(text)
    if limit <= 0 or ns.Now() > probeEnd then return end
    text = ns.Plain(text)
    local multiple = ns.ReadString(LOOT_ITEM_CREATED_SELF_MULTIPLE, text)
    local parts = multiple or ns.ReadString(LOOT_ITEM_CREATED_SELF, text)
    if parts then Trace("created receipt item=%s quantity=%s", Field(ns.Workmanship.ItemID(parts[1])), Field(multiple and tonumber(parts[2]) or 1)) end
end)

ns.Slash.Register("craftprobe", function(rest)
    token = {}
    if rest == "off" then
        limit = 0
        ns.Print("Craft probe stopped.")
    else
        probeEnd, limit = ns.Now() + 180, 60
        ns.Print("Craft probe started for three minutes. Use /sd craftprobe off to stop it.")
    end
end, "trace craft results and created-item receipts", { dev = true, usage = "craftprobe [off]" })
