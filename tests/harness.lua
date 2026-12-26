-- A small fake WoW client, enough to run the whole addon in plain Lua 5.1.
-- A widget method that is not listed here raises, so API typos fail the tests.
local W = { retail = FLAVOR == "retail", checks = 0, fails = {}, chat = {}, timers = {}, frames = {}, now = 100 }
W.ns = {}

function W.ok(v, msg)
  W.checks = W.checks + 1
  if not v then W.fails[#W.fails + 1] = msg end
end
function W.eq(a, b, msg) W.ok(a == b, msg .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
format = string.format
tinsert = table.insert
wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
time = os.time
GetTime = function() return W.now end

local Frame = {}
local function new(kind, parent)
  local f = setmetatable({ kind = kind, parent = parent, scripts = {}, hooks = {}, events = {}, shown = true,
    w = 0, h = 0, text = "", scroll = 0, value = 0, enabled = true, keyboard = false, kids = {} }, { __index = Frame })
  if parent and parent.kids then parent.kids[#parent.kids + 1] = f end
  W.frames[#W.frames + 1] = f
  return f
end
local noop = function() end
for _, m in ipairs({ "SetFrameStrata", "SetToplevel", "SetClampedToScreen", "EnableMouse", "SetMovable",
  "RegisterForDrag", "StartMoving", "StopMovingOrSizing", "EnableMouseWheel", "SetOrientation", "SetValueStep",
  "SetObeyStepOnDrag", "SetThumbTexture", "RegisterForClicks", "SetHitRectInsets", "SetAutoFocus", "SetFont",
  "SetTextColor", "SetTextInsets", "SetMaxLetters", "SetColorTexture", "SetTexture", "SetBlendMode", "SetAlpha",
  "SetAllPoints", "SetJustifyH", "SetJustifyV", "SetWordWrap", "SetMultiLine", "HighlightText", "SetFrameLevel",
  "SetScale", "SetAltArrowKeyMode", "SetScrollChild" }) do Frame[m] = noop end
function Frame:SetScript(n, fn) self.scripts[n] = fn; self.hooks[n] = nil end
function Frame:HookScript(n, fn) self.hooks[n] = self.hooks[n] or {}; table.insert(self.hooks[n], fn) end
function Frame:Run(n, ...)
  if self.scripts[n] then self.scripts[n](self, ...) end
  for _, fn in ipairs(self.hooks[n] or {}) do fn(self, ...) end
end
function Frame:RegisterEvent(e) self.events[e] = true end
function Frame:UnregisterEvent(e) self.events[e] = nil end
function Frame:CreateTexture() return new("Texture", self) end
function Frame:CreateFontString() return new("FontString", self) end
function Frame:SetSize(w, h) self.w, self.h = w, h end
function Frame:SetWidth(w) self.w = w end
function Frame:SetHeight(h) self.h = h end
function Frame:GetWidth() return self.w end
function Frame:GetHeight() return self.h > 0 and self.h or 300 end
function Frame:SetPoint(p, rel, rp, x, y) self.point = { p, rel, rp, x, y } end
function Frame:GetPoint() return unpack(self.point or { "CENTER" }) end
function Frame:ClearAllPoints() self.point = nil end
function Frame:IsShown() return self.shown end
function Frame:Show() if not self.shown then self.shown = true; self:Run("OnShow") end end
function Frame:Hide() if self.shown then self.shown = false; self:Run("OnHide") end end
function Frame:SetShown(v) if v then self:Show() else self:Hide() end end
function Frame:SetText(t) self.text = tostring(t or ""); if self.kind == "EditBox" then self:Run("OnTextChanged", false) end end
function Frame:GetText() return self.text end
function Frame:GetStringWidth() return #self.text * 6 end
function Frame:GetStringHeight() return 14 end
function Frame:SetVerticalScroll(v) self.scroll = v end
function Frame:GetVerticalScroll() return self.scroll end
function Frame:GetVerticalScrollRange() return 1000 end
function Frame:SetMinMaxValues(a, b) self.min, self.max = a, b end
function Frame:SetValue(v) if v ~= self.value then self.value = v; self:Run("OnValueChanged", v) end end
function Frame:Enable() self.enabled = true end
function Frame:Disable() self.enabled = false end
function Frame:EnableKeyboard(v) self.keyboard = v end
function Frame:SetPropagateKeyboardInput(v) assert(not W.combat, "SetPropagateKeyboardInput in combat"); self.propagate = v end
function Frame:IsMouseOver() return W.mouseOver end
function Frame:SetFocus() W.focus = self end
function Frame:ClearFocus() if W.focus == self then W.focus = nil end end
function Frame:GetEffectiveScale() return 1 end
function Frame:GetCenter() return 0, 0 end
function Frame:GetName() return self.name end
function Frame:Click(button)
  if self.enabled then self:Run("OnClick", button or "LeftButton") end
end

CreateFrame = function(kind, name, parent)
  local f = new(kind, parent)
  f.name = name
  if name then _G[name] = f end
  return f
end
UIParent = new("Frame")
Minimap = new("Frame"); Minimap.w = 140
DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) W.chat[#W.chat + 1] = m end }
STANDARD_TEXT_FONT = "font"
UISpecialFrames, StaticPopupDialogs, SlashCmdList = {}, {}, {}
ITEM_MIN_SKILL = "Requires %s (%d)"
RAID_CLASS_COLORS = { MAGE = { r = 0.2, g = 0.7, b = 0.9 } }
-- like the real client, .hex already carries the "|c" prefix
ITEM_QUALITY_COLORS = {}
for q = 0, 8 do ITEM_QUALITY_COLORS[q] = { r = 0.1, g = 0.8, b = 0.2, hex = "|cff1acc33" } end
C_Timer = { After = function(t, fn) W.timers[#W.timers + 1] = { at = W.now + t, fn = fn } end }
function W.flush()
  local guard = 0
  while #W.timers > 0 do
    table.sort(W.timers, function(a, b) return a.at < b.at end)
    local t = table.remove(W.timers, 1)
    W.now = math.max(W.now, t.at)
    t.fn()
    guard = guard + 1
    if guard > 200 then W.ok(false, "timers never settle (scan loop)"); W.timers = {} end
  end
end
function W.fire(ev, ...)
  for _, f in ipairs(W.frames) do
    if f.events[ev] then f:Run("OnEvent", ev, ...) end
  end
end

UnitName = function() return "Testchar" end
GetRealmName = function() return "Testrealm" end
UnitClass = function() return "Mage", "MAGE" end
UnitFactionGroup = function() return W.faction or "Alliance" end
GetBuildInfo = function() return "x", "1", "", W.retail and 120105 or (W.interface or 11509) end
GetLocale = function() return LOCALE or "enUS" end
InCombatLockdown = function() return W.combat end
IsShiftKeyDown = function() return W.shift end
IsControlKeyDown = function() return W.ctrl end
hooksecurefunc = function(t, name, fn)
  local old = t[name]
  t[name] = function(...) local r = old(...); fn(...); return r end
end
local DE = { [2259] = "Alchimie", [3908] = "Schneiderei", [2575] = "Bergbau" }
GetSpellInfo = function(id) if LOCALE == "deDE" then return DE[id] end end

local ITEMS = { [14468] = { "Pattern: Runecloth Bag", 9 }, [14046] = { "Runecloth Bag", 1 } }
C_Item = {
  GetItemInfo = function(id)
    if W.noItems then return nil end
    local i = ITEMS[id]
    return i and i[1] or ("Item " .. tostring(id)), nil, 3
  end,
  GetItemInfoInstant = function(id) return id, "", "", "", "icon", ITEMS[id] and ITEMS[id][2] or 0 end,
  RequestLoadItemDataByID = noop,
  GetItemCount = function() return 1 end,
}

local tipLines = {}
GameTooltip = new("GameTooltip")
function GameTooltip:SetOwner() tipLines = {} end
function GameTooltip:AddLine(l) tipLines[#tipLines + 1] = l end
function GameTooltip:SetItemByID() end
function GameTooltip:GetItem() return "x", W.tipLink end
ItemRefTooltip = new("GameTooltip")
function W.showItem(tt, id)
  tipLines = {}
  W.tipLink = "|Hitem:" .. id .. "|h[x]|h"
  local text = id == 14468 and { "Pattern: Runecloth Bag", "Requires Tailoring (260)" } or { "Item" }
  for i, t in ipairs(text) do _G["GameTooltipTextLeft" .. i] = { GetText = function() return t end } end
  tt.name, tt.NumLines = "GameTooltip", function() return #text end
  tt:Run("OnTooltipSetItem")
  tt:Run("OnTooltipCleared")
  return tipLines
end

-- maps
C_Map = {
  GetMapInfo = function(id) return { name = "Map" .. id, mapType = (id == 1414 or id == 1415) and 2 or 3 } end,
  GetBestMapForUnit = function() return 1429 end,
  GetPlayerMapPosition = function() return CreateVector2D(0.5, 0.5) end,
  GetWorldPosFromMapPos = function(id, p)
    local x, y = p:GetXY()
    return 0, CreateVector2D(id * 10 + x * 1000, y * 1000)
  end,
  GetMapRectOnMap = function() return 0.2, 0.4, 0.2, 0.4 end,
}
CreateVector2D = function(x, y) return { GetXY = function() return x, y end } end
WorldMapFrame = new("Frame")
WorldMapFrame.shown = false
WorldMapFrame.ScrollContainer = { Child = new("Frame") }
WorldMapFrame.ScrollContainer.Child:SetSize(1000, 700)
function WorldMapFrame:GetMapID() return self.mapID end
function WorldMapFrame:SetMapID(id) self.mapID = id; self:OnMapChanged() end
function WorldMapFrame:OnMapChanged() end
ShowUIPanel = function(f) f:Show() end

-- professions: a classic trade window with a collapsed header, or the retail API
local TAILORING = {
  { "Bags", "header" }, { "Runecloth Bag", "optimal", 14046 }, { "Linen Cloak", "easy", 2570 },
}
W.collapsed = true
if W.retail then
  WOW_PROJECT_ID, WOW_PROJECT_MAINLINE = 1, 1
  C_TradeSkillUI = {
    GetBaseProfessionInfo = function() return { professionName = "Tailoring", skillLevel = 265, maxSkillLevel = 300 } end,
    GetChildProfessionInfo = function() return { professionName = "Midnight Tailoring", skillLevel = 10, maxSkillLevel = 100 } end,
    GetAllRecipeIDs = function() return { 18405, 1 } end,
    GetRecipeInfo = function(id)
      if id == 18405 then return { name = "Runecloth Bag", learned = true } end
      return { name = "Not Learned Yet", learned = false }
    end,
    GetRecipeOutputItemData = function() return { itemID = 14046 } end,
  }
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Tailoring", nil, 265, 300 end
else
  -- every change of the list fires an update, as in the game
  local function update() W.updates = (W.updates or 0) + 1; if W.updates < 500 then W.fire("TRADE_SKILL_UPDATE") end end
  GetTradeSkillLine = function() return W.tradeName or "Tailoring", 265, 300 end
  GetNumTradeSkills = function() return W.collapsed and 1 or #TAILORING end
  GetTradeSkillInfo = function(i)
    local r = TAILORING[i]
    return r[1], r[2], 0, not (r[2] == "header" and W.collapsed)
  end
  GetTradeSkillItemLink = function(i) return TAILORING[i][3] and ("|Hitem:" .. TAILORING[i][3] .. "|h[x]|h") end
  ExpandTradeSkillSubClass = function() W.collapsed = false; update() end
  CollapseTradeSkillSubClass = function() W.collapsed = true; update() end
  TradeSkillOnlyShowMakeable = update
  GetCraftDisplaySkillLine = function() return "Enchanting", 100, 150 end
  GetNumCrafts = function() return 1 end
  GetCraftInfo = function() return "Enchant Bracer - Minor Health", nil, "optimal", 0, true end
  GetCraftItemLink = function() return "|Henchant:7418|h[x]|h" end
  GetNumSkillLines = function() return 2 end
  GetSkillLineInfo = function(i)
    local n = i == 1 and "Professions" or (LOCALE == "deDE" and "Alchimie" or "Alchemy")
    return n, i == 1, nil, 42, nil, nil, 75
  end
end

function W.slash(s)
  local msg = s:match("^/recipes%s*(.*)$")
  SlashCmdList.AURELIARECIPES(msg)
end
-- is the text on screen somewhere?
local function visible(f)
  while f do
    if not f.shown then return false end
    f = f.parent
  end
  return true
end
function W.find(text)
  for _, f in ipairs(W.frames) do
    if f.kind == "FontString" and f.text:find(text, 1, true) and visible(f) then return f end
  end
end
function W.findText(text) return W.find(text) ~= nil end
-- click the button that carries this text
function W.click(text, button)
  local f = W.find(text)
  W.ok(f ~= nil, "on screen: " .. text)
  while f and f.kind == "FontString" do f = f.parent end
  if f then f:Click(button) end
end
function W.key(k)
  local win = AureliaRecipesWindow
  if not (win.shown and win.keyboard) then return "ignored" end
  win:Run("OnKeyDown", k)
  return win.propagate and "passed" or "used"
end

function W.load(dir)
  for line in io.lines(dir .. "/AureliaRecipes.toc") do
    local file = line:match("^(%S+%.lua)%s*$")
    if file then assert(loadfile(dir .. "/" .. file))("AureliaRecipes", W.ns) end
  end
  W.fire("ADDON_LOADED", "AureliaRecipes")
  W.fire("PLAYER_LOGIN")
  W.flush()
end
return W
