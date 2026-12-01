-- The development reader uses the same canonical document through every
-- index. The catalogue stub isolates the native rows and navigation.
local T = ...
local mock, Section, Check, Eq = T.mock, T.Section, T.Check, T.Eq
local ns = T.Boot()
local History, Pad = ns.LifeHistory, ns.UI.Pad
local stamp = ns.Now() - 86400
local blocks = {}
for i = 1, 24 do
    blocks[i] = { id = "fact:" .. i, at = stamp + i, text = "A cart stopped by the road at " .. i .. "." }
end
blocks[1].heading = "At the bend"
blocks[6].heading = "The long climb"
blocks[6].text = string.rep("The path turned uphill and stones gave way to grass. ", 24)
local original = { id = "road", title = "Back to the road", from = stamp, to = stamp + 25, blocks = blocks }
local earlier = { id = "daybook", title = "An earlier road", from = stamp - 600, to = stamp - 530, blocks = { blocks[1] } }
local keys = { date = ns.DayStart(stamp), adventure = "road", person = "a-companion", place = 1412, keepsake = 42 }

History.Build = function(owner)
    return { owner = owner, documents = { earlier, original }, rejected = 0 }
end
History.Keys = function(_, kind) return { { key = keys[kind], label = "Found by " .. kind } } end
History.Select = function(book, kind, key)
    Eq(key, keys[kind], "the reader uses the stable lens key")
    return kind == "date" and book.documents or { original }
end

Check(History.Open(), "development reader opens")
local reader = History.Reader
local view = reader.view

local function Find(key)
    for i, row in ipairs(view.list.data) do if row.key == key then return i, row end end
end

local function Click(key)
    local index = assert(Find(key), key)
    view.list:SetOffset(index - 1)
    local row = assert(view.list:RowOf(index), key)
    row:Click("LeftButton")
end

Section("every event stays in the same continuous document")
Eq(#view.list.data, #blocks + 1, "every block and the title appear")
for i, row in ipairs(view.list.data) do
    if i > 1 then
        Eq(row.block, blocks[i - 1], "the row uses its original block")
        Eq(row.text, blocks[i - 1].text, "the view did not rewrite the text")
    end
end
for _, kind in ipairs({ "date", "adventure", "person", "place", "keepsake" }) do
    view.index:Click("LeftButton")
    Click(kind)
    Click(kind .. ":" .. tostring(keys[kind]))
    if kind == "date" then Click(original.id) end
    Eq(view.list.data[2].block, blocks[1], kind .. " opens the same document")
    for _ = 1, kind == "date" and 4 or 3 do view.back:Click("LeftButton") end
end

Section("reading position survives choosing a lens and reflowing its text")
-- The general UI mock has no font metrics. Use deterministic changing
-- wrap heights here to exercise text offsets through a width/size change.
function view.measure:GetStringHeight()
    if self:GetText() == "" then return 0 end
    local _, font = self:GetFont()
    font = font or 17
    return math.ceil(#self:GetText() / math.max(1, math.floor(self:GetWidth() / (font * 0.55)))) * (font + 3)
end
mock.fire("DISPLAY_SIZE_CHANGED")
local _, long = Find("fact:6")
view.list:SetPosition(long.top + long.bodyTop + 80)
local anchor = reader.Anchor()
Eq(anchor.blockId, "fact:6", "the bookmark identifies the paragraph")
Check(anchor.tokenOffset > 0, "the bookmark identifies the text within it")
view.index:Click("LeftButton")
view.back:Click("LeftButton")
Eq(reader.Anchor().blockId, anchor.blockId, "back restores the same paragraph")
Eq(reader.Anchor().tokenOffset, anchor.tokenOffset, "back restores the same line")
view.settings:Click("LeftButton")
Click("large")
Eq(reader.Anchor().blockId, anchor.blockId, "larger text preserves the paragraph")
Check(reader.Anchor().tokenOffset > 0, "larger text retains the place inside the paragraph")
view.settings:Click("LeftButton")
Click("narrow")
Eq(reader.Anchor().blockId, anchor.blockId, "narrower lines preserve the paragraph")
UIParent:SetWidth(440)
mock.fire("DISPLAY_SIZE_CHANGED")
Eq(reader.Anchor().blockId, anchor.blockId, "a narrow viewport preserves the paragraph")
local _, narrowed = Find("fact:6")
Check(narrowed.width < 440 and view.list.smooth > 100, "the narrow reader preserves a readable, scrollable column")
view.contents:Click("LeftButton")
Click("fact:1")
Eq(reader.Anchor().blockId, "fact:1", "contents opens the selected passage")

Section("controller chooses and returns through the same actions")
mock.pad.ui, mock.pad.enabled, mock.pad.devices = true, true, { 1 }
mock.fire("GAME_PAD_ACTIVE_CHANGED", true)
local scope = Pad.Scope("lifeHistory")
Eq(Pad.Top(), scope, "the window owns the controller only on its opening path")
local catcher = Pad.Catcher(view)
local function Press(key)
    mock.PadPress(catcher, key, true)
    mock.PadPress(catcher, key, false)
end
Check(scope.focus:Focus("index", "navigation"), "the index is reachable")
Press("PAD1")
Eq(scope.focus:Current().key, "date", "A opens the index and lands on its first choice")
Press("PADDDOWN")
Eq(scope.focus:Current().key, "adventure", "the choices can be walked")
Press("PAD1")
Eq(scope.focus:Current().key, "adventure:road", "A opens the adventure index")
Press("PAD2")
Eq(scope.focus:Current().key, "adventure", "B restores the previous choice")
Press("PAD2")
Eq(scope.focus:Current().key, "index", "B returns to reading")
local longIndex, longRow = Find("fact:6")
view.list:SetOffset(longIndex - 1)
Check(scope.focus:Focus("fact:6", "entry"), "the oversized paragraph is reached")
local start = view.list.pos
Check(longRow.height > view.list.smooth, "the mock paragraph is larger than the viewport")
Press("PADDDOWN")
Eq(scope.focus:Current().key, "fact:6", "down reads the rest of the oversized paragraph first")
Check(view.list.pos > start, "down scrolls within the paragraph")
mock.inCombat = true
mock.fire("PLAYER_REGEN_DISABLED")
Check(not catcher:IsGamePadButtonEnabled(), "combat returns the controller to the game")
mock.inCombat = false
mock.fire("PLAYER_REGEN_ENABLED")
Press("PAD2")
Check(not view:IsShown(), "B closes the reader at its root")
view:Show()
Pad.Refresh()
Check(Pad.Top() ~= scope, "showing the frame outside its opening path never takes the controller")
view:Hide()

Section("forgetting releases the development snapshot")
History.Open()
ns.ForgetEverywhere(nil)
Check(not view:IsShown(), "erasure hides the reader")
Eq(#view.list.data, 0, "erasure clears the visible rows")
Eq(view.measure:GetText(), "", "erasure clears the text measurement buffer")
