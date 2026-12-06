-- The reader links only names that its own evidence identifies. Copy and
-- published text still use the plain words from the writer.
local _, ns = ...
local Text, Style = ns.UI.JourneyText, ns.Style
local ItemLinks = {}
Text.ItemLinks = ItemLinks

function ItemLinks.Payload(link)
    link = ns.Plain(link)
    if type(link) ~= "string" then return end
    local payload = link:match("|H(item:[%d:%-]+)|h") or link
    local id, fields = payload:match("^item:(%d+)([:%d%-]*)$")
    id = ns.JourneyID(tonumber(id))
    if id and (fields == "" or fields:sub(1, 1) == ":") then return payload, id end
end

local function String(value)
    value = ns.Plain(value)
    return type(value) == "string" and value ~= "" and value or nil
end

local function ExactID(name)
    if not (name and C_Item) then return end
    if C_Item.GetItemInfo then
        local ok, label, link = pcall(C_Item.GetItemInfo, name)
        if ok and String(label) == name then
            local _, id = ItemLinks.Payload(link)
            if id then return id end
        end
    end
    if not (C_Item.GetItemInfoInstant and C_Item.GetItemNameByID) then return end
    local ok, id = pcall(C_Item.GetItemInfoInstant, name)
    id = ok and ns.JourneyID(ns.Plain(id))
    if not id then return end
    local read, label = pcall(C_Item.GetItemNameByID, id)
    if read and String(label) == name then return id end
end

local function Names(records)
    local labels, lookedUp = {}, {}
    local function Label(name, id, payload)
        name = String(name)
        if not name then return end
        name = Text.Written(name)
        if name == "" or name:find("|", 1, true) then return end
        local function Keep(label)
            local old = labels[label]
            if old == nil then
                labels[label] = { id = id, label = label, payload = payload }
            elseif old and old.id ~= id then
                labels[label] = false
            elseif old and old.payload ~= payload then
                local base = "item:" .. id
                if old.payload == base then old.payload = payload
                elseif payload ~= base then old.payload, old.variants = base, true end
                if old.variants then old.payload = base end
            end
        end
        Keep(name)
        Keep(Text.ItemWord(2, name))
    end
    local function Add(link, id, name, lookUp)
        local payload, fromLink = ItemLinks.Payload(link)
        local native = String(link)
        native = native and (native:match("|h%[(.-)%]|h") or native:match("^%[(.-)%]$"))
        name = name or native
        id = ns.JourneyID(ns.Plain(id))
        if id and fromLink and id ~= fromLink then return end
        id = id or fromLink
        if not id and lookUp and name then
            if lookedUp[name] == nil then lookedUp[name] = ExactID(name) or false end
            id = lookedUp[name]
        end
        if not id then return end
        payload = payload or ("item:" .. id)
        Label(native, id, payload)
        Label(name, id, payload)
        if not native and not name and C_Item and C_Item.GetItemNameByID then
            local ok, label = pcall(C_Item.GetItemNameByID, id)
            if ok then Label(label, id, payload) end
        end
    end
    local function One(rec, typed)
        if type(rec) ~= "table" then return end
        local item = String(rec.item)
        local itemName = item and not ItemLinks.Payload(item) and item or nil
        local id = rec.itemID
        if not id and itemName and rec.need and rec.questID and ns.QuestieBridge then
            id = ns.QuestieBridge.ItemFor(rec.questID, itemName)
        end
        Add(rec.link or rec.itemLink or item, id, String(rec.itemName) or itemName
            or (typed or rec.itemID or rec.link or rec.itemLink) and String(rec.name),
            itemName ~= nil or typed)
    end
    local function List(values)
        if type(values) ~= "table" then return end
        for _, rec in ipairs(values) do One(rec, true) end
    end
    for rec in pairs(records) do
        local read = not rec.hidden and (type(rec.custom) == "table" and ns.Custom.Read(rec) or not rec.custom and rec)
        if read then
            local kind = read.kind
            One(read, kind == "craft" or kind == "fish")
            if kind == "learn" and read.recipeID and ns.Workmanship then
                local output = ns.JourneyID(ns.Plain(read.outputItemID)) or ns.Workmanship.RecipeOutputID(read.recipeID)
                Add(nil, output, String(read.name) or String(read.recipeName))
            end
            if type(read.was) == "table" then One(read.was) else Add(read.was) end
            List(read.yield)
            List(read.loot)
            List(read.given)
            List(read.received)
            if type(read.context) == "table" then
                One(read.context)
                List(read.context.given)
                List(read.context.received)
            end
        end
    end
    return labels
end

local function WordByte(char)
    return char:match("[%w_]") ~= nil
end

function ItemLinks.Render(line, records)
    if not (line and records and next(records)) then return end
    local labels, items, seen = Names(records), {}, {}
    if next(labels) == nil then return end
    local color = "|cff" .. Style.HEX.accent
    local function LinkWords(words)
        local matches = {}
        for label, item in pairs(labels) do
            if item then
                local at = 1
                while true do
                    local first, last = words:find(label, at, true)
                    if not first then break end
                    if not WordByte(words:sub(first - 1, first - 1)) and not WordByte(words:sub(last + 1, last + 1)) then
                        matches[#matches + 1] = { first = first, last = last, item = item }
                    end
                    at = last + 1
                end
            end
        end
        table.sort(matches, function(a, b)
            if a.first ~= b.first then return a.first < b.first end
            return a.last > b.last
        end)
        local parts, from = {}, 1
        for _, match in ipairs(matches) do
            if match.first >= from then
                local item = match.item
                parts[#parts + 1] = words:sub(from, match.first - 1)
                parts[#parts + 1] = "|Hsditem:" .. item.payload .. "|h" .. color .. item.label .. "|r|h"
                from = match.last + 1
                if not seen[item.payload] then items[#items + 1], seen[item.payload] = item, true end
            end
        end
        parts[#parts + 1] = words:sub(from)
        return table.concat(parts)
    end
    local function Plain(words)
        local parts, from = {}, 1
        for first, after in words:gmatch("()“.-”()") do
            parts[#parts + 1] = LinkWords(words:sub(from, first - 1))
            parts[#parts + 1] = words:sub(first, after - 1)
            from = after
        end
        parts[#parts + 1] = LinkWords(words:sub(from))
        return table.concat(parts)
    end
    local parts, from = {}, 1
    for first, after in line:gmatch("()|H[^|]*|h.-|h()") do
        parts[#parts + 1] = Plain(line:sub(from, first - 1))
        parts[#parts + 1] = line:sub(first, after - 1)
        from = after
    end
    parts[#parts + 1] = Plain(line:sub(from))
    if #items > 0 then return table.concat(parts), items end
end

function ItemLinks.FromBlock(owner, block, resolve)
    local records, versions = {}, {}
    for _, claim in ipairs(block.claims or {}) do
        for _, binding in ipairs(claim.sources or {}) do
            if binding.ref then versions[binding.ref] = claim.knowledge end
        end
    end
    for ref, signature in pairs(block.support or {}) do
        if not ns.History.IsErased(owner, ref) then
            local live = resolve(ref)
            if not (live and (live.hidden or live.visible)) then
                local row = live
                if not row or ns.PublishedBook.Signature(row.record) ~= signature then
                    row = versions[ref] and ns.History.ResolveAt(owner, ref, versions[ref])
                end
                if row and ns.PublishedBook.Signature(row.record) == signature then records[row.record] = true end
            end
        end
    end
    return records
end

function ItemLinks.Existing(line)
    if type(line) ~= "string" then return end
    local items, seen = {}, {}
    for link, label in line:gmatch("|Hsditem:([^|]*)|h(.-)|h") do
        local payload = ItemLinks.Payload(link)
        if payload and not seen[payload] then
            label = label:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            items[#items + 1], seen[payload] = { payload = payload, label = label }, true
        end
    end
    if #items > 0 then return items end
end

local shown, onPad
function ItemLinks.Hide(row)
    if not shown or shown ~= row then return end
    shown, onPad = nil, nil
    if not GameTooltip.GetOwner or GameTooltip:GetOwner() == row then GameTooltip:Hide() end
end

function ItemLinks.PadFocus(row)
    if onPad and shown ~= row then ItemLinks.Hide(shown) end
end

function ItemLinks.ClosePad()
    if onPad then ItemLinks.Hide(shown); return true end
end

function ItemLinks.Show(row, item, controller)
    if not (row and item and ItemLinks.Payload(item.payload)) then return end
    if shown then ItemLinks.Hide(shown) end
    GameTooltip:SetOwner(row, controller and "ANCHOR_RIGHT" or "ANCHOR_CURSOR")
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, item.payload) then
        if not item.label or item.label == "" then return end
        GameTooltip:SetText(item.label)
    end
    shown, onPad = row, controller
    GameTooltip:Show()
end

function ItemLinks.Choose(row, items, actions)
    if not row then return end
    local count = #(items or {}) + #(actions or {})
    if count == 1 then
        if items and items[1] then return ItemLinks.Show(row, items[1], true) end
        return actions[1].press()
    end
    if count == 0 then return end
    local menu = ns.UI.Pad.Menu
    return menu.Open(row, function(_, list)
        for _, action in ipairs(actions or {}) do list:CreateButton(action.label, action.press) end
        for _, item in ipairs(items or {}) do
            list:CreateButton(item.label, function() ItemLinks.Show(row, item, true) end)
        end
    end)
end
