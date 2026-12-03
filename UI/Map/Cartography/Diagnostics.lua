-- SPDX-License-Identifier: GPL-3.0-or-later
local _, ns = ...
local C, U = ns.Cartography, ns.UI.Cartography
local L, Fmt = ns.L, ns.Fmt
local D = { enabled = false }
U.Diagnostics = D

function D.Clock()
    if D.enabled and type(GetTimePreciseSec) == "function" then return GetTimePreciseSec() * 1000 end
end

function D.Report()
    local preferred = C.Store.Preferred()
    local rows = {
        Fmt(L["Cartography %s"], C.VERSION),
        Fmt(L["Preferred map style %s"], U.StyleName(preferred)),
    }
    local context = U.Client.Current()
    if context then
        rows[#rows + 1] = Fmt(L["Client build %1$s, map %2$d, art %3$d, locale %4$s"],
            context.build, context.mapID, context.artID, context.locale)
    end
    local pack, style, reason = C.Packs.Resolve(context, C.Store.Get(), preferred)
    if pack then
        rows[#rows + 1] = Fmt(L["Approved map artwork %1$s. Available style %2$s."], pack.id, U.StyleName(style))
    else
        rows[#rows + 1] = Fmt(L["Client map style %s."], U.StyleName(U.NativeStyle(preferred)))
        rows[#rows + 1] = U.Reason(reason)
    end
    for view, a in pairs(U.views) do
        if view:IsVisible() then
            if a.reason and a.reason ~= reason then rows[#rows + 1] = U.Reason(a.reason) end
            rows[#rows + 1] = Fmt(L["Sheet regions %1$d, peak %2$d, field builds %3$d, cache hits %4$d"],
                a.paint.active, a.paint.highWater, a.engine.builds, a.engine.hits)
            if D.enabled and a.cpuMs then
                rows[#rows + 1] = Fmt(L["Cartography drawing used %s ms of Lua CPU time."], ns.UI.Format.Decimal(a.cpuMs, 3))
            end
            if a.lastError then
                rows[#rows + 1] = Fmt(L["Last drawing error: %s"], a.lastError)
            end
        end
    end
    for _, text in ipairs(rows) do ns.Print("%s", text) end
end

function D.Command(text)
    text = (text or ""):match("^%s*(.-)%s*$")
    if text == "review" then
        U.Review.Open()
    elseif text == "profile on" then
        D.enabled = true
        ns.Print(L["cartography profiling is on. Reopen a map sheet, then use /sdcart status."])
    elseif text == "profile off" then
        D.enabled = false
        ns.Print(L["cartography profiling is off."])
    elseif text:match("^style ") then
        local style = text:match("^style (%a+)$")
        if style == "auto" or C.Style(style) then
            U.SetStyle(style)
        else
            ns.Print(L["use /sdcart style with auto, ivory, blocks or finish."])
        end
    elseif text == "" or text == "status" then
        D.Report()
    else
        ns.Print(L["use /sdcart status, review, profile on, profile off, or style auto, ivory, blocks or finish."])
    end
end

_G.SLASH_ADVENTURERSDIARYCARTOGRAPHY1 = "/sdcart"
SlashCmdList.ADVENTURERSDIARYCARTOGRAPHY = D.Command
