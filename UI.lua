local ADDON, ns = ...
local K = ns.K
local C = K.C

local WIDTH, HEIGHT, LIST_W = 880, 560, 500
local TEXT_W = 316

local ui = {} -- the widgets (one table: Lua 5.1 allows a function only 60 upvalues)
local lineRows = {}
local browseRows = {}
local page = 1
local browseProf, browseFilter, browseSource, selected, shownSelected, learnedSet, myRank
local expanded = {}
local itemsPending = false
local browseChar -- whose learned recipes the browser shows; nil = the current character
local requestedItems = {}

local function Saved()
  return ns.db.ui.browse
end

local function Header(parent, cols, y)
  local h = CreateFrame("Frame", nil, parent)
  h:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, y)
  h:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -24, y)
  h:SetHeight(16)
  for _, c in ipairs(cols) do
    local t = K.Text(h, 11, C.dim, c[4] or "LEFT")
    t:SetPoint("LEFT", h, "LEFT", c[2], 0)
    t:SetWidth(c[3])
    t:SetText(c[1])
  end
  return h
end

-- items ---------------------------------------------------------------------------------------
local QUALITY_HEX = {
  [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd",
  [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff", [8] = "00ccff",
}
local QUALITY_NAME = {
  [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare",
  [4] = "Epic", [5] = "Legendary", [6] = "Artifact", [7] = "Heirloom", [8] = "WoW Token",
}

-- name, link, quality for an item id; asks the client to load missing data once and keeps the
-- redraw flag up for as long as something on screen is still missing.
local function ItemData(id)
  if not id then return nil end
  local name, link, quality = K.ItemInfo(id)
  if type(name) == "string" and name ~= "" and not K.Secret(name) then
    return name, link, quality
  end
  itemsPending = true
  if not requestedItems[id] then
    requestedItems[id] = true
    if C_Item and C_Item.RequestLoadItemDataByID then
      pcall(C_Item.RequestLoadItemDataByID, id)
    end
  end
  return nil
end

local function ItemName(id)
  return (ItemData(id)) or ("item #" .. id)
end

local function QualityRGB(q)
  if type(q) ~= "number" then return nil end
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c and c.r then return c.r, c.g, c.b end
  local hex = QUALITY_HEX[q]
  if not hex then return nil end
  return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

-- six hex digits, ready to follow "|cff" (the game's own .hex already starts with "|c")
local function QualityHex(q)
  local r, g, b = QualityRGB(q)
  if not r then return nil end
  return K.Hex(r, g, b):sub(3)
end

local function QualityLabel(q)
  if type(q) ~= "number" then return nil end
  return _G["ITEM_QUALITY" .. q .. "_DESC"] or QUALITY_NAME[q]
end

-- Quality of what the recipe makes (falls back to the recipe item itself).
local function RecipeQuality(r)
  local _, _, q = ItemData(r.item)
  if type(q) ~= "number" then
    local _, _, q2 = ItemData(r.recipe)
    q = q2
  end
  return q
end

local function RecipeName(r)
  local locale = GetLocale and GetLocale() or "enUS"
  if locale ~= "enUS" and locale ~= "enGB" then
    local loc = ns.SpellName(r.spell)
    if loc then return loc end
  end
  return r.name
end

local function ItemLink(id)
  local name, link = ItemData(id)
  if type(link) == "string" and link ~= "" then return link end
  if name then return "|Hitem:" .. id .. "|h[" .. name .. "]|h" end
  return "|Hitem:" .. id .. "|h[item:" .. id .. "]|h"
end

-- The real game tooltip for an item, anchored to a frame.
local function ShowItemTooltip(owner, id, fallbackTitle, fallbackBody)
  if not GameTooltip then return end
  GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
  if id and GameTooltip.SetItemByID then
    GameTooltip:SetItemByID(id)
  elseif id and GameTooltip.SetHyperlink then
    GameTooltip:SetHyperlink("item:" .. id)
  elseif fallbackTitle then
    GameTooltip:SetText(fallbackTitle, C.gold[1], C.gold[2], C.gold[3])
    if fallbackBody then
      GameTooltip:AddLine(fallbackBody, C.text[1], C.text[2], C.text[3], true)
    end
  else
    return
  end
  GameTooltip:Show()
end

local function LinkItem(id)
  if not id then return false end
  if IsShiftKeyDown and IsShiftKeyDown() and ChatEdit_InsertLink then
    return ChatEdit_InsertLink(ItemLink(id)) and true or false
  end
  if IsControlKeyDown and IsControlKeyDown() and DressUpItemLink then
    DressUpItemLink(ItemLink(id))
    return true
  end
  return false
end

local function Say(text)
  if ChatEdit_InsertLink and ChatEdit_InsertLink(text) then return end
  if ChatFrame_OpenChat then ChatFrame_OpenChat(text) end
end

local function ItemCount(id)
  if C_Item and C_Item.GetItemCount then return C_Item.GetItemCount(id, true) or 0 end
  if GetItemCount then return GetItemCount(id, true) or 0 end
end

-- wanted list ----------------------------------------------------------------------------------
local function Wanted(r)
  return ns.db.ui.wanted[r.spell] == true
end

local function ToggleWanted(r)
  if not r then return end
  if Wanted(r) then ns.db.ui.wanted[r.spell] = nil else ns.db.ui.wanted[r.spell] = true end
  ns.Refresh()
end

-- shopping list --------------------------------------------------------------------------------
-- Reagents of one craft of every wanted recipe, added up: { { id, need }, ... }, recipe count.
function ns.ShoppingList()
  local need, order, count = {}, {}, 0
  local profs = {}
  for prof in pairs(ns.vanilla) do profs[#profs + 1] = prof end
  table.sort(profs)
  for _, prof in ipairs(profs) do
    for _, r in ipairs(ns.vanilla[prof]) do
      if Wanted(r) then
        count = count + 1
        for _, reagent in ipairs(r.reagents or {}) do
          local id = reagent[1]
          if not need[id] then order[#order + 1] = id end
          need[id] = (need[id] or 0) + (reagent[2] or 1)
        end
      end
    end
  end
  local out = {}
  for _, id in ipairs(order) do out[#out + 1] = { id, need[id] } end
  return out, count
end

function ns.PrintShopping()
  local list, count = ns.ShoppingList()
  if count == 0 then
    K.Print("nothing wanted yet - right-click a recipe in the window")
    return
  end
  K.Print("reagents for one of each of " .. count .. " wanted recipes (you have / need):")
  for _, e in ipairs(list) do
    K.Print(format("  %s  %d / %d", ItemName(e[1]), ItemCount(e[1]) or 0, e[2]))
  end
end

local DIFFICULTY = {
  orange = { 1, 0.5, 0.25 }, yellow = { 1, 1, 0 }, green = { 0.25, 0.75, 0.25 }, gray = { 0.55, 0.55, 0.55 },
  locked = { 0.95, 0.4, 0.35 },
}

-- map ------------------------------------------------------------------------------------------
local function MarkBest(r)
  if not r then return end
  local best = ns.BestPlace(r, ns.db.opt.bothFactions)
  if best then
    ns.Mark(best, r.name)
  else
    K.Print("no map position for " .. r.name .. " - see 'Where it comes from'")
  end
end

local function MarkEvery(r)
  if not r then return end
  ns.MarkAll(ns.Markable(r, ns.db.opt.bothFactions), r.name, ns.BestPlace(r, ns.db.opt.bothFactions))
end

-- detail pane ----------------------------------------------------------------------------------
local function IsMarked(p)
  for _, m in ipairs(ns.db.ui.marks) do
    if m.mapID == p.mapID and m.x == p.x and m.y == p.y and m.name == p.name then return true end
  end
  return false
end

local function LineRow(i)
  local b = lineRows[i]
  if b then return b end
  b = CreateFrame("Button", nil, ui.detailChild)
  b.hl = K.Tex(b, "HIGHLIGHT", C.hover)
  b.hl:SetAllPoints(b)
  b.pin = K.Tex(b, "ARTWORK", C.gold)
  b.pin:SetSize(6, 6)
  b.pin:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -3)
  b.fs = K.Text(b, 12)
  b.fs:SetWordWrap(true)
  b.fs:SetJustifyV("TOP")
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:SetScript("OnClick", function(self, button) if self.click then self.click(button) end end)
  b:SetScript("OnEnter", function(self)
    if not (self.tip and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(self.tip[1], C.gold[1], C.gold[2], C.gold[3])
    for n = 2, #self.tip do GameTooltip:AddLine(self.tip[n], C.text[1], C.text[2], C.text[3], true) end
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  lineRows[i] = b
  return b
end

-- FontString:GetStringHeight can under-report before layout, so also estimate (in characters,
-- not bytes, for Cyrillic and other scripts).
local function TextHeight(fs, text, width)
  local plain = K.Plain(text)
  local _, chars = plain:gsub("[^\128-\191]", "")
  local estimate = math.max(1, math.ceil(chars * 6.2 / width)) * 14
  return math.max(estimate, fs:GetStringHeight() or 0)
end

local function PlaceLine(p)
  local who = p.name
  if p.title and p.title ~= "" then who = who .. " |cff888888<" .. p.title .. ">|r" end
  if p.object then who = who .. " |cff888888(object)|r" end
  local line = (p.role and ("|cffe6c77a" .. p.role .. ":|r ") or "") .. who
  local where = {}
  if p.zone then
    where[#where + 1] = ns.ZoneName(p.zone)
    if p.x and p.y then where[#where + 1] = format("%.1f, %.1f", p.x, p.y) end
    if not p.mapID then where[#where + 1] = "(inside, no map position)" end
  end
  if p.faction then
    where[#where + 1] = (p.faction == "Alliance" and "|cff7aa7e6" or "|cffe67a7a") .. p.faction .. "|r"
  end
  if p.distance then where[#where + 1] = format("|cff80d080%d yd|r", p.distance) end
  if #where > 0 then line = line .. "\n|cff999999" .. table.concat(where, "  ") .. "|r" end
  if p.note then line = line .. "\n|cff999999" .. p.note .. "|r" end
  return line
end

local function DetailEntries(r)
  local out = {}
  local function add(text, extra)
    local e = extra or {}
    e.text = text
    out[#out + 1] = e
  end
  if not r then
    add("|cff999999Click a recipe to see where it comes from, its skill and its reagents.\n\n"
      .. "Click a person to mark them on the map.\nDouble-click a recipe: mark its best source.\n"
      .. "Right-click a recipe: add it to Wanted.\n\nWith the mouse over this window:\n"
      .. "Up / Down, Page Up / Down, Home / End: select\nEnter: show on map\nTab: next tab\nCtrl+F: search\nEsc: close|r")
    return out
  end
  local learned = ns.IsLearned(learnedSet, browseProf, r)
  local q = RecipeQuality(r)
  local hex = (type(q) == "number" and q >= 2) and QualityHex(q) or "e6c77a"
  add("|cff" .. hex .. RecipeName(r) .. "|r")
  local sub = browseProf
  if r.spec then sub = sub .. " - " .. r.spec end
  if QualityHex(q) and QualityLabel(q) then sub = sub .. "  |cff" .. QualityHex(q) .. QualityLabel(q) .. "|r" end
  add("|cff999999" .. sub .. "|r")
  local skill = "Requires skill " .. (r.skill or 0)
  if myRank then skill = skill .. " (have: " .. myRank .. ")" end
  if myRank and (r.skill or 0) > myRank then skill = "|cfff2a659" .. skill .. "|r" end
  add(skill)
  if r.gray then
    add(format("Skill-up: |cffff8040%d|r  |cffffff00%d|r  |cff40bf40%d|r  |cff8c8c8c%d|r",
      r.skill, r.yellow, math.floor((r.yellow + r.gray) / 2), r.gray))
  end
  if r.train then add("|cff999999Training cost:|r " .. K.Money(r.train)) end
  if r.buy then add("|cff999999Vendor price:|r " .. K.Money(r.buy)) end
  local whose = (browseChar and browseChar ~= ns.me) and K.Plain(ns.Label(browseChar)) or "this character"
  add(learned and ("|cff80d080Learned on " .. whose .. "|r") or ("|cfff28a8aNot learned on " .. whose .. "|r"))
  local who = ns.WhoKnowsRecipe(browseProf, r)
  if #who > 0 then add("|cff999999Known by:|r " .. table.concat(who, ", ")) end

  add(" ")
  add("|cffe6c77aWhere it comes from|r")
  local entries = ns.Sources(r, { both = ns.db.opt.bothFactions, expanded = expanded })
  if #entries == 0 then add("|cff999999unknown|r") end
  for _, e in ipairs(entries) do
    if e.kind == "head" then
      add(" ")
      add("|cffe6c77a" .. e.text .. "|r")
    elseif e.kind == "note" then
      add("|cff999999" .. e.text .. "|r", { indent = e.indent })
    elseif e.kind == "more" then
      add("|cff7aa7e6[" .. e.text .. "]|r", { indent = e.indent, click = function()
        expanded[e.key] = not expanded[e.key]
        ns.Refresh()
      end })
    else
      local p = e.place
      add(PlaceLine(p), {
        indent = e.indent, place = p,
        click = function()
          if IsShiftKeyDown and IsShiftKeyDown() then
            Say(ns.PlaceText(p))
          else
            ns.Mark(p, r.name)
          end
        end,
        tip = { p.name, p.mapID and "Click: mark on the map" or "No map position",
          "Shift-click: put name and position in chat" },
      })
    end
  end

  add(" ")
  if r.item then add("|cff999999Crafts:|r " .. ItemName(r.item)) end
  if r.recipe then add("|cff999999Recipe item:|r " .. ItemName(r.recipe)) end
  if r.reagents and #r.reagents > 0 then
    add(" ")
    add("|cffe6c77aReagents|r |cff999999(you have / needed, bags and bank)|r")
    for _, reagent in ipairs(r.reagents) do
      local need = reagent[2] or 1
      local have = ItemCount(reagent[1])
      local count = have and format("|cff%s%d / %d|r", have >= need and "80d080" or "f28a8a", have, need)
        or ("x" .. need)
      add(ItemName(reagent[1]) .. "  " .. count, { indent = 1, click = function() LinkItem(reagent[1]) end })
    end
  end
  if browseFilter == "wanted" then
    local list, n = ns.ShoppingList()
    if n > 0 then
      add(" ")
      add("|cffe6c77aShopping list|r |cff999999(one of each of " .. n .. " wanted)|r")
      for _, e in ipairs(list) do
        local have = ItemCount(e[1]) or 0
        add(format("%s  |cff%s%d / %d|r", ItemName(e[1]), have >= e[2] and "80d080" or "f28a8a", have, e[2]),
          { indent = 1, click = function() LinkItem(e[1]) end })
      end
    end
  end
  return out
end

local function UpdateItemButtons()
  local r = selected
  local function fill(btn, id)
    btn.itemID = id
    btn:SetShown(id ~= nil)
    if btn.label then btn.label:SetShown(id ~= nil) end
    if id then
      local _, _, _, _, icon = K.ItemInstant(id)
      btn.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      local cr, cg, cb = QualityRGB(select(3, ItemData(id)))
      if cr then
        btn.border:SetColorTexture(cr, cg, cb, 1)
      else
        btn.border:SetColorTexture(C.line[1], C.line[2], C.line[3], C.line[4])
      end
    end
  end
  fill(ui.craftedBtn, r and r.item)
  fill(ui.recipeBtn, r and r.recipe)
  for i, btn in ipairs(ui.reagentBtns) do
    local reagent = r and r.reagents and r.reagents[i]
    fill(btn, reagent and reagent[1])
    btn.count:SetText(reagent and reagent[2] and reagent[2] > 1 and tostring(reagent[2]) or "")
  end
end

local function UpdateDetail()
  if selected ~= shownSelected then
    shownSelected = selected
    wipe(expanded)
    ui.detail:SetVerticalScroll(0)
  end
  UpdateItemButtons()
  local y = 0
  local entries = DetailEntries(selected)
  for i, e in ipairs(entries) do
    local b = LineRow(i)
    local indent = (e.indent or 0) * 10
    local left = indent + (e.place and 11 or 0)
    local width = TEXT_W - left
    b.fs:ClearAllPoints()
    b.fs:SetPoint("TOPLEFT", b, "TOPLEFT", left, 0)
    b.fs:SetWidth(width)
    b.fs:SetText(e.text)
    local h = TextHeight(b.fs, e.text, width)
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", ui.detailChild, "TOPLEFT", 0, -y)
    b:SetSize(TEXT_W, h)
    b.click, b.tip = e.click, e.tip
    b:EnableMouse(e.click ~= nil)
    b.pin:SetShown(e.place ~= nil and e.place.mapID ~= nil)
    if e.place then
      b.pin:ClearAllPoints()
      b.pin:SetPoint("TOPLEFT", b, "TOPLEFT", indent + 1, -4)
      local c = (e.place.mapID and IsMarked(e.place)) and C.good or C.gold
      b.pin:SetColorTexture(c[1], c[2], c[3], 1)
    end
    b:Show()
    y = y + h + 2
  end
  for i = #entries + 1, #lineRows do lineRows[i]:Hide() end
  ui.detailChild:SetHeight(math.max(y, 40))
  local can = selected ~= nil and ns.BestPlace(selected, ns.db.opt.bothFactions) ~= nil
  K.Enable(ui.mapBtn, can)
  K.Enable(ui.allBtn, can)
  K.Enable(ui.wantBtn, selected ~= nil)
  ui.wantBtn.label:SetText((selected and Wanted(selected)) and "Unwant" or "Want")
end

-- browse list ----------------------------------------------------------------------------------
local function SourceSummary(r)
  -- the first source this character's faction can use
  local mine, s = ns.MyFaction(), r.sources and r.sources[1]
  for _, other in ipairs(r.sources or {}) do
    if not other.f or other.f == mine then
      s = other
      break
    end
  end
  if not s then return "" end
  local label = ns.SOURCE_LABEL[s.t] or "Other"
  local name, quest = ns.ParseQuest(s)
  local w = ns.world_recipes[r.spell]
  if s.t == "quest" and w and w.q then
    for _, qid in ipairs(w.q) do
      local q = ns.world_quests[qid]
      if not q.f or q.f == mine then
        quest = q.t
        break
      end
    end
  end
  name = quest or name
  local out = label
  if name then out = out .. ": " .. name end
  if s.z then out = out .. " (" .. s.z .. ")" end
  return out
end

local function Select(r)
  selected = r
  if r then Saved().spell = r.spell end
  ui.browseList.Refresh()
  UpdateDetail()
end

local function ScrollTo(index)
  local n = ui.browseList.visible
  if index <= ui.browseList.offset then
    ui.browseList.offset = index - 1
  elseif index > ui.browseList.offset + n then
    ui.browseList.offset = index - n
  end
end

-- keyboard: move the selection by `delta` rows
local function Move(delta)
  if #browseRows == 0 then return end
  local at
  for i, r in ipairs(browseRows) do
    if r == selected then at = i end
  end
  local to = at and (at + delta) or ((delta > 0) and 1 or #browseRows)
  to = math.max(1, math.min(#browseRows, to))
  ScrollTo(to)
  Select(browseRows[to])
end

local function MakeBrowseRow(parent)
  local r = K.Row(parent)
  r.sel = K.Tex(r, "BACKGROUND", C.hover)
  r.sel:SetAllPoints(r)
  r.sel:Hide()
  r.mark = K.Text(r, 12, C.good, "CENTER")
  r.mark:SetPoint("LEFT", r, "LEFT", 2, 0)
  r.mark:SetWidth(18)
  r.name = K.Text(r, 12)
  r.name:SetPoint("LEFT", r, "LEFT", 24, 0)
  r.name:SetWidth(252)
  r.skill = K.Text(r, 11, C.dim, "RIGHT")
  r.skill:SetPoint("LEFT", r, "LEFT", 282, 0)
  r.skill:SetWidth(36)
  r.source = K.Text(r, 11, C.dim)
  r.source:SetPoint("LEFT", r, "LEFT", 328, 0)
  r.source:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetScript("OnEnter", function(self)
    local item = self.item
    if not item then return end
    ShowItemTooltip(self, item.item or item.recipe, item.name, SourceSummary(item))
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  r:SetScript("OnClick", function(self, button)
    local item = self.item
    if not item then return end
    if button == "RightButton" then
      ToggleWanted(item)
      return
    end
    if LinkItem(item.item or item.recipe) then return end
    ui.browseSearch:ClearFocus()
    Select(item)
  end)
  r:SetScript("OnDoubleClick", function(self, button)
    if button == "LeftButton" and self.item then MarkBest(self.item) end
  end)
  return r
end

local function UpdateBrowseRow(r, item)
  r.item = item
  local learned = ns.IsLearned(learnedSet, browseProf, item)
  local others = not learned and #ns.WhoKnowsRecipe(browseProf, item) > 0
  r.sel:SetShown(item == selected)
  local color = learned and C.good or (others and C.gold or C.bad)
  r.mark:SetText(learned and "+" or (Wanted(item) and "*" or "-"))
  r.mark:SetTextColor(color[1], color[2], color[3], 1)
  local q = RecipeQuality(item)
  local label = RecipeName(item)
  local nameText
  if type(q) == "number" and q >= 2 and QualityHex(q) then
    nameText = "|cff" .. QualityHex(q) .. label .. "|r"
    if q >= 4 then nameText = nameText .. " |cff" .. QualityHex(q) .. "[" .. QualityLabel(q) .. "]|r" end
  else
    nameText = "|cff" .. (learned and "80d080" or (others and "e6c77a" or "a8a8a8")) .. label .. "|r"
  end
  if item.spec then nameText = nameText .. " |cff888888(" .. item.spec .. ")|r" end
  r.name:SetText(nameText)
  r.skill:SetText(tostring(item.skill or 0))
  local c = DIFFICULTY[ns.Difficulty(item, myRank) or ""] or C.dim
  r.skill:SetTextColor(c[1], c[2], c[3], 1)
  r.source:SetText(SourceSummary(item))
end

local function Words(text)
  local words = {}
  for w in strtrim(text or ""):lower():gmatch("%S+") do words[#words + 1] = w end
  return words
end

local function Matches(r, words)
  if #words == 0 then return true end
  local text = ns.SearchText(r) .. "\n" .. RecipeName(r):lower()
  for _, w in ipairs(words) do
    if not text:find(w, 1, true) then return false end
  end
  return true
end

local function BrowseRows()
  local all = (ns.vanilla and ns.vanilla[browseProf]) or {}
  learnedSet, myRank = ns.LearnedHere(browseProf, browseChar)
  local words = Words(ui.browseSearch:GetText())
  local rows, learnedCount = {}, 0
  for _, r in ipairs(all) do
    local learned = ns.IsLearned(learnedSet, browseProf, r)
    if learned then learnedCount = learnedCount + 1 end
    local show = true
    if browseFilter == "learned" then
      show = learned
    elseif browseFilter == "missing" then
      show = not learned
    elseif browseFilter == "can" then
      show = not learned and myRank ~= nil and (r.skill or 0) <= myRank
    elseif browseFilter == "wanted" then
      show = Wanted(r)
    end
    if show and browseSource ~= "any" then show = ns.HasSource(r, browseSource) end
    if show and Matches(r, words) then rows[#rows + 1] = r end
  end
  return rows, learnedCount, #all
end

-- known recipes (search across characters) ----------------------------------------------------
local function FindData(prof, name)
  prof = ns.CanonProf(prof)
  local want = name:lower()
  for _, r in ipairs((ns.vanilla or {})[prof] or {}) do
    local loc = ns.SpellName(r.spell)
    if r.name:lower() == want or (loc and loc:lower() == want) then return prof, r end
  end
end

local function ShowRecipe(prof, r)
  browseProf, browseFilter, browseSource = prof, "all", "any"
  Saved().prof, Saved().filter, Saved().source = prof, "all", "any"
  selected = r
  ui.browseSearch:SetText("")
  ui.profSelect.Refresh()
  ui.filterSelect.Refresh()
  ui.sourceSelect.Refresh()
  ui.tabs.Select(1)
  for i, row in ipairs(browseRows) do
    if row == r then ScrollTo(i) end
  end
  ui.browseList.Refresh()
end

local function OpenKnown(e)
  for _, w in ipairs(e.who) do
    local prof, r = FindData(w.prof, e.name)
    if r then
      ShowRecipe(prof, r)
      return
    end
  end
  K.Print(e.name .. " is not in the Vanilla recipe data")
end

local function MakeRecRow(parent)
  local r = K.Row(parent)
  r.name = K.Text(r, 12)
  r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
  r.name:SetWidth(250)
  r.who = K.Text(r, 11, C.dim)
  r.who:SetPoint("LEFT", r, "LEFT", 262, 0)
  r.who:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  r:SetScript("OnClick", function(self) if self.entry then OpenKnown(self.entry) end end)
  return r
end

local function UpdateRecRow(r, e)
  r.entry = e
  r.name:SetText(e.name)
  local seen, parts = {}, {}
  for _, w in ipairs(e.who) do
    if not seen[w.key] then
      seen[w.key] = true
      parts[#parts + 1] = ns.Label(w.key) .. " |cff888888" .. w.prof .. "|r"
    end
  end
  r.who:SetText(table.concat(parts, ", "))
end

-- professions overview -----------------------------------------------------------------------
local function ProfRows()
  local t = {}
  for key, c in pairs(ns.db.chars) do
    for pname, p in pairs(c.profs or {}) do
      local n = 0
      for _ in pairs(p.recipes or {}) do n = n + 1 end
      t[#t + 1] = { key = key, prof = pname, p = p, count = n }
    end
  end
  table.sort(t, function(a, b)
    if a.key ~= b.key then return a.key < b.key end
    return a.prof < b.prof
  end)
  return t
end

local function MakeProfRow(parent)
  local r = K.Row(parent)
  r.char = K.Text(r, 12)
  r.char:SetPoint("LEFT", r, "LEFT", 6, 0)
  r.char:SetWidth(220)
  r.prof = K.Text(r, 12)
  r.prof:SetPoint("LEFT", r, "LEFT", 232, 0)
  r.prof:SetWidth(240)
  r.rank = K.Text(r, 12, C.gold, "RIGHT")
  r.rank:SetPoint("LEFT", r, "LEFT", 478, 0)
  r.rank:SetWidth(90)
  r.count = K.Text(r, 11, C.dim, "RIGHT")
  r.count:SetPoint("LEFT", r, "LEFT", 576, 0)
  r.count:SetWidth(140)
  r.del = K.Button(r, "x", 18, 16)
  r.del:SetPoint("RIGHT", r, "RIGHT", -2, 0)
  r:SetScript("OnClick", function(self)
    local item = self.item
    local prof = item and ns.CanonProf(item.prof)
    if prof and ns.vanilla[prof] then
      ns.SetBrowseProf(prof)
      ui.tabs.Select(1)
    end
  end)
  return r
end

local function UpdateProfRow(r, item)
  r.item = item
  local p = item.p
  r.char:SetText(ns.Label(item.key))
  r.prof:SetText(item.prof .. ((p.child and p.childRank) and ("  |cff888888" .. p.childRank .. "/" .. (p.childMax or "?") .. "|r") or ""))
  r.rank:SetText(format("%s/%s", tostring(p.rank or "?"), tostring(p.max or "?")))
  if item.count > 0 then
    r.count:SetText(item.count .. " recipes")
  else
    r.count:SetText("|cfff2a659open it once|r")
  end
  r.del:SetScript("OnClick", function()
    K.Confirm("Forget " .. item.prof .. " on " .. K.Plain(ns.Label(item.key)) .. "? It comes back when you open that profession again.", function()
      ns.Forget(item.key, item.prof)
      ns.Refresh()
    end)
  end)
end

-- map marks ------------------------------------------------------------------------------------
local function MakeMarkRow(parent)
  local r = K.Row(parent)
  r.name = K.Text(r, 12)
  r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
  r.name:SetWidth(220)
  r.why = K.Text(r, 11, C.dim)
  r.why:SetPoint("LEFT", r, "LEFT", 232, 0)
  r.why:SetWidth(300)
  r.where = K.Text(r, 11, C.dim)
  r.where:SetPoint("LEFT", r, "LEFT", 538, 0)
  r.where:SetWidth(270)
  r.del = K.Button(r, "x", 18, 16, function() ns.Unmark(r.item) end)
  r.del:SetPoint("RIGHT", r, "RIGHT", -2, 0)
  r:SetScript("OnClick", function(self)
    local m = self.item
    if not m then return end
    if IsShiftKeyDown and IsShiftKeyDown() then
      Say(ns.PlaceText(m))
    else
      ns.Mark(m, m.recipe)
    end
  end)
  return r
end

local function UpdateMarkRow(r, m, i)
  r.item = m
  r.name:SetText(i .. ". " .. m.name)
  r.why:SetText((m.role or "") .. (m.recipe and (" - " .. m.recipe) or ""))
  r.where:SetText(format("%s  %.1f, %.1f", ns.ZoneName(m.zone), m.x, m.y))
end

-- all-recipes browser ---------------------------------------------------------------------------
local function Professions()
  local out = {}
  for prof in pairs(ns.vanilla or {}) do out[#out + 1] = prof end
  table.sort(out)
  return out
end

local function DefaultBrowseProf()
  local saved = ns.db and ns.db.ui and ns.db.ui.browse and ns.db.ui.browse.prof
  if saved and ns.vanilla and ns.vanilla[saved] then return saved end
  for _, prof in ipairs(ns.MyProfessions()) do
    if ns.vanilla and ns.vanilla[prof] then return prof end
  end
  return "Alchemy"
end

-- "enchant", "first aid" or a name in the client's language
local function MatchProf(name)
  local want = strtrim(name):lower()
  if want == "" then return nil end
  local canon = ns.CanonProf(strtrim(name))
  if ns.vanilla[canon] then return canon end
  for _, prof in ipairs(Professions()) do
    if prof:lower():sub(1, #want) == want then return prof end
  end
end

local function Rewind()
  ui.browseList.offset = 0
  ns.Refresh()
end

function ns.SetBrowseProf(name)
  if type(name) ~= "string" or not ns.vanilla then return end
  local prof = MatchProf(name)
  if not prof then
    K.Print("no Vanilla recipes for '" .. name .. "' (try Alchemy, Tailoring, ...)")
    return
  end
  if prof ~= browseProf then selected = nil end
  browseProf = prof
  if ns.db and ns.db.ui and ns.db.ui.browse then ns.db.ui.browse.prof = prof end
  if ui.profSelect then
    ui.profSelect.Refresh()
    Rewind()
  end
end

-- window -------------------------------------------------------------------------------------
function ns.Refresh()
  if not ui.win or not ui.win:IsShown() then return end
  local chars, profs = ns.Recorded()
  local browse = page == 1
  itemsPending = false
  for _, w in ipairs({ ui.browseSearch, ui.profSelect, ui.filterSelect, ui.sourceSelect, ui.charSelect, ui.hdrBrowse, ui.browseList, ui.panel, ui.credit }) do
    w:SetShown(browse)
  end
  ui.search:SetShown(page == 2)
  ui.hdrRec:SetShown(page == 2)
  ui.recList:SetShown(page == 2)
  ui.hdrProf:SetShown(page == 3)
  ui.profList:SetShown(page == 3)
  ui.hdrMark:SetShown(page == 4)
  ui.markList:SetShown(page == 4)
  ui.clearBtn:SetShown(page == 4)
  ui.empty:ClearAllPoints()
  ui.empty:SetPoint("CENTER", browse and ui.browseList or ui.win, "CENTER", 0, 0)
  if browse then
    if not browseProf then browseProf = DefaultBrowseProf() end
    if browseChar and not ns.db.chars[browseChar] then browseChar = nil end
    ui.charSelect.Refresh()
    local rows, learnedCount, total = BrowseRows()
    browseRows = rows
    ui.browseList.SetData(rows)
    UpdateDetail()
    ui.status:SetText(format("%s: %d/%d learned - showing %d", browseProf, learnedCount, total, #rows))
    if browseFilter == "can" and not myRank then
      ui.empty:SetText("Your skill is not known yet.\nOpen your " .. browseProf .. " window once.")
    elseif browseFilter == "wanted" then
      ui.empty:SetText("Nothing wanted here.\nRight-click a recipe to add it.")
    else
      ui.empty:SetText("No recipes match. Clear the search or pick another filter.")
    end
    ui.empty:SetShown(#rows == 0)
  elseif page == 2 then
    ui.status:SetText(format("%d recipes from %d professions on %d characters", ns.index.count or 0, profs, chars))
    local q = strtrim(ui.search:GetText() or "")
    local res = ns.Search(q)
    ui.recList.SetData(res)
    if profs == 0 then
      ui.empty:SetText("No recipes recorded yet.\nOpen your profession window once (on each character)\nand its recipes are saved here.")
    elseif #q < 2 then
      ui.empty:SetText("Type 2 or more letters to search the recipes of all your characters.")
    else
      ui.empty:SetText("No character knows a recipe with that name yet.")
    end
    ui.empty:SetShown(#res == 0)
  elseif page == 3 then
    ui.status:SetText(format("%d recipes from %d professions on %d characters", ns.index.count or 0, profs, chars))
    local rows = ProfRows()
    ui.profList.SetData(rows)
    ui.empty:SetText("No professions yet. Open a profession window to record its recipes.")
    ui.empty:SetShown(#rows == 0)
  else
    local marks = ns.db.ui.marks
    ui.status:SetText(#marks .. " marks on the map")
    ui.markList.SetData(marks)
    K.Enable(ui.clearBtn, #marks > 0)
    ui.empty:SetText("No marks. Click a person under 'Where it comes from' to mark them.")
    ui.empty:SetShown(#marks == 0)
  end
end

-- Keys. Escape always belongs to the window. Everything else only while the mouse is over it,
-- so arrows, Tab and Enter keep working for the game the rest of the time.
local function HandleKey(key)
  if key == "ESCAPE" then
    if K.MenuShown and K.MenuShown() then K.CloseMenu() else ui.win:Hide() end
    return true
  end
  if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() then return false end
  if not (ui.win.IsMouseOver and ui.win:IsMouseOver()) then return false end
  if key == "F" and IsControlKeyDown() then
    ns.FocusSearch()
  elseif key == "TAB" then
    local step = IsShiftKeyDown() and -1 or 1
    ui.tabs.Select((page - 1 + step) % 4 + 1)
  elseif page ~= 1 then
    return false
  elseif key == "UP" then
    Move(-1)
  elseif key == "DOWN" then
    Move(1)
  elseif key == "PAGEUP" then
    Move(-(ui.browseList.visible - 1))
  elseif key == "PAGEDOWN" then
    Move(ui.browseList.visible - 1)
  elseif key == "HOME" then
    Move(-#browseRows)
  elseif key == "END" then
    Move(#browseRows)
  elseif (key == "ENTER" or key == "NUMPADENTER") and selected then
    MarkBest(selected)
  else
    return false
  end
  return true
end

local function SearchKeys(box, onEnter)
  if box.SetAltArrowKeyMode then box:SetAltArrowKeyMode(false) end
  box:SetScript("OnEscapePressed", function(self)
    if self:GetText() ~= "" then
      self:SetText("")
      ns.Refresh()
    else
      self:ClearFocus()
    end
  end)
  box:SetScript("OnEnterPressed", function(self)
    self:ClearFocus()
    onEnter()
  end)
end

local function Build()
  local o = ns.db.opt
  local saved = Saved()
  browseProf = DefaultBrowseProf()
  browseFilter = saved.filter or "all"
  if browseFilter ~= "learned" and browseFilter ~= "missing" and browseFilter ~= "can" and browseFilter ~= "wanted" then
    browseFilter = "all"
  end
  browseSource = saved.source or "any"
  for _, r in ipairs(ns.vanilla[browseProf]) do
    if r.spell == saved.spell then selected = r end
  end
  ui.win = K.Window("AureliaRecipesWindow", "Aurelia  |cff999999Recipe Tracker|r", WIDTH, HEIGHT, ns.db.ui.pos)

  local function Select_(width, options, get, set, x)
    local s = K.Select(ui.win, width, function() return options end, get, set)
    s:SetPoint("TOPLEFT", ui.win, "TOPLEFT", x, -72)
    return s
  end
  local profs = {}
  for _, prof in ipairs(Professions()) do profs[#profs + 1] = { value = prof, text = prof } end
  ui.profSelect = Select_(150, profs, function() return browseProf end, function(v)
    browseProf = v
    selected = nil
    saved.prof = v
    Rewind()
  end, 12)
  ui.filterSelect = Select_(130, {
    { value = "all", text = "All" }, { value = "learned", text = "Learned" }, { value = "missing", text = "Missing" },
    { value = "can", text = "Can learn now" }, { value = "wanted", text = "Wanted" },
  }, function() return browseFilter end, function(v)
    browseFilter = v
    saved.filter = v
    Rewind()
  end, 170)
  ui.sourceSelect = Select_(130, {
    { value = "any", text = "Any source" }, { value = "trainer", text = "Trainer" }, { value = "vendor", text = "Vendor" },
    { value = "quest", text = "Quest" }, { value = "drop", text = "Drop" }, { value = "reputation", text = "Reputation" },
  }, function() return browseSource end, function(v)
    browseSource = v
    saved.source = v
    Rewind()
  end, 308)
  ui.charSelect = K.Select(ui.win, 156, function()
    local out = {}
    for _, c in ipairs(ns.Characters()) do out[#out + 1] = { value = c.key, text = c.label } end
    return out
  end, function() return browseChar or ns.me end, function(v)
    browseChar = v ~= ns.me and v or nil
    Rewind()
  end)
  ui.charSelect:SetPoint("TOPLEFT", ui.win, "TOPLEFT", 712, -72)
  ui.browseSearch = K.Input(ui.win, 250, "Recipe, zone, NPC or quest", function(_, user)
    if user then ui.browseList.offset = 0 end
    ns.Refresh()
  end)
  ui.browseSearch:SetPoint("TOPLEFT", ui.win, "TOPLEFT", 452, -73)
  SearchKeys(ui.browseSearch, function()
    if browseRows[1] then Move(0) end
  end)
  ui.browseSearch:SetScript("OnArrowPressed", function(_, key)
    if key == "UP" then Move(-1) elseif key == "DOWN" then Move(1) end
  end)

  ui.hdrBrowse = Header(ui.win, { { "Recipe", 24, 252 }, { "Skill", 282, 36, "RIGHT" }, { "Source", 328, 110 } }, -104)
  ui.browseList = K.List(ui.win, 22, MakeBrowseRow, UpdateBrowseRow)
  ui.browseList:SetPoint("TOPLEFT", ui.win, "TOPLEFT", 12, -122)
  ui.browseList:SetPoint("BOTTOMLEFT", ui.win, "BOTTOMLEFT", 12, 44)
  ui.browseList:SetWidth(LIST_W)

  -- detail pane
  ui.panel = CreateFrame("Frame", nil, ui.win)
  ui.panel:SetPoint("TOPLEFT", ui.win, "TOPLEFT", LIST_W + 24, -104)
  ui.panel:SetPoint("BOTTOMRIGHT", ui.win, "BOTTOMRIGHT", -12, 44)
  K.Fill(ui.panel, C.panel)
  K.Border(ui.panel, C.line)
  -- Item icon buttons: crafted item, recipe item and reagents. Hover for the
  -- real game tooltip, shift-click to link, ctrl-click to dress up.
  local function ItemButton(x, y, size, label)
    local b = CreateFrame("Button", nil, ui.panel)
    b:SetSize(size, size)
    b:SetPoint("TOPLEFT", ui.panel, "TOPLEFT", x, y)
    b.border = K.Tex(b, "BACKGROUND", C.line)
    b.border:SetAllPoints(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.count = K.Text(b, 10, C.text, "RIGHT")
    b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    if label then
      b.label = K.Text(ui.panel, 9, C.dim, "CENTER")
      b.label:SetPoint("TOP", b, "BOTTOM", 0, -1)
      b.label:SetWidth(size + 14)
      b.label:SetText(label)
    end
    b:SetScript("OnEnter", function(self)
      if self.itemID then ShowItemTooltip(self, self.itemID) end
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b:SetScript("OnClick", function(self) LinkItem(self.itemID) end)
    b:Hide()
    return b
  end
  ui.craftedBtn = ItemButton(10, -8, 36, "Crafts")
  ui.recipeBtn = ItemButton(62, -8, 36, "Recipe")
  ui.reagentBtns = {}
  for i = 1, 8 do
    local col = (i - 1) % 4
    local row = math.floor((i - 1) / 4)
    ui.reagentBtns[i] = ItemButton(116 + col * 27, -8 - row * 27, 24)
  end
  ui.mapBtn = K.Button(ui.panel, "Show on map", 110, 20, function() MarkBest(selected) end)
  ui.mapBtn:SetPoint("TOPLEFT", ui.panel, "TOPLEFT", 10, -66)
  K.Tip(ui.mapBtn, "Show on map", "Marks the quest giver, or the nearest trainer or vendor, and opens the map.")
  ui.allBtn = K.Button(ui.panel, "Mark all", 80, 20, function() MarkEvery(selected) end)
  ui.allBtn:SetPoint("LEFT", ui.mapBtn, "RIGHT", 6, 0)
  K.Tip(ui.allBtn, "Mark all", "Marks every quest giver, turn-in, trainer, vendor and drop place of this recipe.")
  ui.wantBtn = K.Button(ui.panel, "Want", 70, 20, function() ToggleWanted(selected) end)
  ui.wantBtn:SetPoint("LEFT", ui.allBtn, "RIGHT", 6, 0)
  K.Tip(ui.wantBtn, "Wanted list", "Keep the recipes you are after; pick the Wanted filter to see them.")

  ui.detail = CreateFrame("ScrollFrame", nil, ui.panel)
  ui.detail:SetPoint("TOPLEFT", ui.panel, "TOPLEFT", 10, -94)
  ui.detail:SetPoint("BOTTOMRIGHT", ui.panel, "BOTTOMRIGHT", -10, 16)
  -- SetScrollChild only accepts a Frame
  ui.detailChild = CreateFrame("Frame", nil, ui.detail)
  ui.detailChild:SetSize(TEXT_W, 40)
  ui.detail:SetScrollChild(ui.detailChild)
  ui.detail:EnableMouseWheel(true)
  ui.detail:SetScript("OnMouseWheel", function(self, d)
    -- GetVerticalScrollRange can lag one frame behind the new height
    local range = math.max(0, (ui.detailChild:GetHeight() or 0) - (self:GetHeight() or 0))
    local v = self:GetVerticalScroll() - (d or 0) * 40
    self:SetVerticalScroll(math.max(0, math.min(v, range)))
  end)
  ui.detailHint = K.Text(ui.panel, 9, C.dim)
  ui.detailHint:SetPoint("BOTTOMLEFT", ui.panel, "BOTTOMLEFT", 10, 4)
  ui.detailHint:SetText("Click a person: mark on map. Shift-click: chat. Wheel: scroll.")
  ui.credit = K.Text(ui.win, 10, C.dim, "RIGHT")
  ui.credit:SetPoint("TOPRIGHT", ui.win, "TOPRIGHT", -16, -48)
  ui.credit:SetText("Data: CMaNGOS (GPL-3.0), pfQuest (MIT)")

  -- known, professions, marks
  ui.search = K.Input(ui.win, 240, "Recipe name", function() ns.Refresh() end)
  ui.search:SetPoint("TOPRIGHT", ui.win, "TOPRIGHT", -16, -44)
  SearchKeys(ui.search, function()
    local first = ns.Search(ui.search:GetText())[1]
    if first then OpenKnown(first) end
  end)
  ui.hdrRec = Header(ui.win, { { "Recipe", 6, 250 }, { "Known by  |cff777777(click to open)|r", 262, 400 } }, -76)
  ui.hdrProf = Header(ui.win, { { "Character", 6, 220 }, { "Profession", 232, 240 }, { "Skill", 478, 90, "RIGHT" }, { "Recipes", 576, 140, "RIGHT" } }, -76)
  ui.hdrMark = Header(ui.win, { { "Who", 6, 220 }, { "For", 232, 300 }, { "Where", 538, 270 } }, -76)
  local function FullList(makeRow, update, bottom)
    local l = K.List(ui.win, 22, makeRow, update)
    l:SetPoint("TOPLEFT", ui.win, "TOPLEFT", 12, -94)
    l:SetPoint("BOTTOMRIGHT", ui.win, "BOTTOMRIGHT", -12, bottom or 44)
    return l
  end
  ui.recList = FullList(MakeRecRow, UpdateRecRow)
  ui.profList = FullList(MakeProfRow, UpdateProfRow)
  ui.markList = FullList(MakeMarkRow, UpdateMarkRow, 72)
  ui.clearBtn = K.Button(ui.win, "Clear all marks", 130, 22, function() ns.ClearMarks() end)
  ui.clearBtn:SetPoint("BOTTOMRIGHT", ui.win, "BOTTOMRIGHT", -16, 42)

  ui.empty = K.Text(ui.win, 12, C.dim, "CENTER")
  ui.empty:SetWordWrap(true)
  ui.empty:SetWidth(460)
  local tip = K.Check(ui.win, "Tooltip lines", function() return o.tooltip end, function(v) o.tooltip = v end,
    "Recipes: who knows it, who can learn it now, who needs more skill. Crafted items: who can make them.")
  tip:SetPoint("BOTTOMLEFT", ui.win, "BOTTOMLEFT", 16, 16)
  local mm = K.Check(ui.win, "Minimap button", function()
    if ns.mm then return ns.mm:IsShown() end
    return not o.minimap.hide
  end, function(v)
    o.minimap.hide = not v
    ns.UpdateMinimap()
  end)
  mm:SetPoint("LEFT", tip.label, "RIGHT", 16, 0)
  local both = K.Check(ui.win, "Both factions", function() return o.bothFactions end, function(v)
    o.bothFactions = v
    ns.Refresh()
  end, "Also list the trainers, vendors and quests of the other faction.")
  both:SetPoint("LEFT", mm.label, "RIGHT", 16, 0)
  ui.status = K.Text(ui.win, 11, C.dim, "RIGHT")
  ui.status:SetPoint("BOTTOMRIGHT", ui.win, "BOTTOMRIGHT", -16, 17)
  ui.tabs = K.Tabs(ui.win, { "All Recipes", "Known", "Professions", "Map marks" }, function(i)
    page = i
    K.CloseMenu()
    ns.Refresh()
  end)
  ui.win:HookScript("OnShow", function()
    tip.Refresh()
    mm.Refresh()
    both.Refresh()
    ns.Refresh()
  end)
  -- replaces the Escape-only handler of the kit
  ui.win:SetScript("OnKeyDown", function(self, key)
    if InCombatLockdown and InCombatLockdown() then return end
    local used = HandleKey(key)
    if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(not used) end
  end)

  -- Item names arrive asynchronously; redraw when they do (at most a few times a second).
  local watcher = CreateFrame("Frame")
  K.On(watcher, "GET_ITEM_INFO_RECEIVED", "BAG_UPDATE_DELAYED")
  local queued = false
  watcher:SetScript("OnEvent", function(_, event)
    if queued or not (ui.win:IsShown() and page == 1) then return end
    if event == "GET_ITEM_INFO_RECEIVED" and not itemsPending then return end
    queued = true
    C_Timer.After(0.2, function()
      queued = false
      ns.Refresh()
    end)
  end)

  ui.recList.Layout()
  ui.profList.Layout()
  ui.markList.Layout()
  ui.browseList.Layout()
  ui.tabs.Select(1)
  if selected then
    for i, r in ipairs(browseRows) do
      if r == selected then ScrollTo(i) end
    end
    ui.browseList.Refresh()
  end
end

function ns.Show(p, text)
  if not ns.db then
    K.Print("still loading, try /recipes again in a second")
    return false
  end
  if not ui.win then
    local ok, err = pcall(Build)
    if not ok then
      -- never leave a half-built window behind: the next /recipes retries clean
      if ui.win then ui.win:Hide() end
      wipe(ui)
      lineRows = {}
      K.Print("window failed to build: " .. tostring(err))
      return false
    end
  end
  ui.win:Show()
  ui.tabs.Select(p or ui.tabs.current or 1)
  if text and text ~= "" then
    ui.search:SetText(text)
    ns.Refresh()
  end
  return true
end

function ns.Toggle()
  if ui.win and ui.win:IsShown() then ui.win:Hide() else ns.Show() end
end

function ns.FocusSearch()
  if not ns.Show(page == 2 and 2 or 1) then return end
  local box = (page == 2) and ui.search or ui.browseSearch
  -- next frame, or the key that was bound to this gets typed into the box
  C_Timer.After(0, function()
    box:SetFocus()
    box:HighlightText()
  end)
end

-- /recipes where <name>
function ns.Where(name)
  local words = Words(name)
  if #words == 0 then
    K.Print("/recipes where <recipe name>")
    return
  end
  local found, exact = {}, nil
  for _, prof in ipairs(Professions()) do
    for _, r in ipairs(ns.vanilla[prof]) do
      local lname = RecipeName(r):lower() .. "\n" .. r.name:lower()
      local hit = true
      for _, w in ipairs(words) do
        if not lname:find(w, 1, true) then hit = false end
      end
      if hit then
        found[#found + 1] = { prof = prof, r = r }
        local want = table.concat(words, " ")
        if r.name:lower() == want or RecipeName(r):lower() == want then exact = found[#found] end
      end
    end
  end
  local one = exact or (#found == 1 and found[1])
  if one then
    if ns.Show(1) then
      ShowRecipe(one.prof, one.r)
      MarkBest(one.r)
    end
  elseif #found == 0 then
    K.Print("no recipe called '" .. name .. "'")
  else
    local names = {}
    for i = 1, math.min(#found, 8) do names[i] = found[i].r.name end
    K.Print(#found .. " recipes match: " .. table.concat(names, ", ") .. (#found > 8 and ", ..." or ""))
  end
end

function ns.CreateMinimap()
  ns.mm = K.MinimapButton(K.ICON, ns.db.opt.minimap, function() ns.Toggle() end,
    "Aurelia: Recipe Tracker", function()
      local chars, profs = ns.Recorded()
      return format("%d recipes from %d professions on %d characters", ns.index.count or 0, profs, chars)
    end)
end

function ns.UpdateMinimap()
  if ns.mm then ns.mm:SetShown(not ns.db.opt.minimap.hide) end
end
