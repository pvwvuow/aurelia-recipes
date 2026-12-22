local ADDON, ns = ...
local K = ns.K
local C = K.C

local win, tabs, search, recList, profList, empty, hdrRec, hdrProf, status
local browseSearch, profSelect, filterSelect, browseList, hdrBrowse, detail, detailText, detailChild
local craftedBtn, recipeBtn, reagentBtns, detailHint
local page = 1
local browseProf, browseFilter, selected, learnedSet, myRank
local detailPending, listPending = false, false
local requestedItems = {}

local SOURCE_LABEL = {
  trainer = "Trainer", vendor = "Vendor", drop = "Drop", rare_drop = "Rare drop",
  world_drop = "World drop", quest = "Quest", reputation = "Reputation", other = "Other",
}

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

-- known recipes (search across characters) ---------------------------------------------------
local function MakeRecRow(parent)
  local r = K.Row(parent)
  r.name = K.Text(r, 12)
  r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
  r.name:SetWidth(250)
  r.who = K.Text(r, 11, C.dim)
  r.who:SetPoint("LEFT", r, "LEFT", 262, 0)
  r.who:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  return r
end

local function UpdateRecRow(r, e)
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
  r.char:SetWidth(180)
  r.prof = K.Text(r, 12)
  r.prof:SetPoint("LEFT", r, "LEFT", 192, 0)
  r.prof:SetWidth(200)
  r.rank = K.Text(r, 12, C.gold, "RIGHT")
  r.rank:SetPoint("LEFT", r, "LEFT", 398, 0)
  r.rank:SetWidth(70)
  r.count = K.Text(r, 11, C.dim, "RIGHT")
  r.count:SetPoint("LEFT", r, "LEFT", 476, 0)
  r.count:SetWidth(140)
  r.del = K.Button(r, "x", 18, 16)
  r.del:SetPoint("RIGHT", r, "RIGHT", -2, 0)
  return r
end

local function UpdateProfRow(r, item)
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

-- all-recipes browser (Vanilla database) -----------------------------------------------------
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

function ns.SetBrowseProf(name)
  if type(name) ~= "string" or not ns.vanilla then return end
  for prof in pairs(ns.vanilla) do
    if prof:lower() == strtrim(name):lower() then
      browseProf = prof
      selected = nil
      if ns.db and ns.db.ui and ns.db.ui.browse then ns.db.ui.browse.prof = prof end
      if profSelect then profSelect.Refresh() end
      ns.Refresh()
      return
    end
  end
  K.Print("no Vanilla recipes for '" .. name .. "' (try Alchemy, Tailoring, ...)")
end

local QUALITY_HEX = {
  [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd",
  [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff", [8] = "00ccff",
}
local QUALITY_NAME = {
  [0] = "Poor", [1] = "Common", [2] = "Uncommon", [3] = "Rare",
  [4] = "Epic", [5] = "Legendary", [6] = "Artifact", [7] = "Heirloom", [8] = "WoW Token",
}

-- name, link, quality for an item id; asks the client to load missing data once
-- and flags the detail/list for a redraw when it arrives.
local function ItemData(id)
  if not id then return nil end
  local name, link, quality = K.ItemInfo(id)
  if type(name) == "string" and name ~= "" and not K.Secret(name) then
    return name, link, quality
  end
  if not requestedItems[id] then
    requestedItems[id] = true
    if C_Item and C_Item.RequestLoadItemDataByID then
      pcall(C_Item.RequestLoadItemDataByID, id)
    end
    detailPending, listPending = true, true
  end
  return nil
end

local function ItemName(id)
  local name = ItemData(id)
  return name
end

local function QualityHex(q)
  if type(q) ~= "number" then return nil end
  local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
  if c and c.hex then return (c.hex:gsub("^ff", "")) end
  if c and c.r then return K.Hex(c.r, c.g, c.b):sub(3) end
  return QUALITY_HEX[q]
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
  if id then
    GameTooltip:AddLine("Shift-click: link in chat", C.dim[1], C.dim[2], C.dim[3])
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

-- One source as complete lines: who/which quest first, then zone, coordinates,
-- faction and the extra note (limited supply, reputation standing, drop chance).
local function SourceLines(out, s)
  local label = SOURCE_LABEL[s.t] or s.t or "Other"
  local name, extra = s.n, s.e
  local quest
  if type(name) == "string" then
    local giver, q = name:match("^(.-) — quest: (.+)$")
    if q then name, quest = giver, q end
  end
  if not quest and type(extra) == "string" then
    quest = extra:match("^Quest: (.+)$")
    if quest then extra = nil end
  end
  if quest then
    out[#out + 1] = "|cffe6c77aQuest:|r " .. quest
    if name then out[#out + 1] = "    from " .. name end
  elseif name then
    out[#out + 1] = "|cffe6c77a" .. label .. ":|r " .. name
  elseif s.t == "trainer" then
    out[#out + 1] = "|cffe6c77aTrainer:|r any trainer"
  elseif s.t == "world_drop" then
    out[#out + 1] = "|cffe6c77aWorld drop|r"
  else
    out[#out + 1] = "|cffe6c77a" .. label .. "|r"
  end
  local where = {}
  if s.z then where[#where + 1] = s.z end
  if s.x and s.y then where[#where + 1] = format("(%.1f, %.1f)", s.x, s.y) end
  if s.f then
    local col = (s.f == "Alliance") and "7aa7e6" or "e67a7a"
    where[#where + 1] = "|cff" .. col .. "[" .. s.f .. "]|r"
  end
  if extra then where[#where + 1] = extra end
  if #where > 0 then
    out[#out + 1] = "    |cff999999" .. table.concat(where, " ") .. "|r"
  end
end

-- Short form for the list's Source column: type plus who/quest and zone.
local function SourceSummary(s)
  if not s then return "" end
  local label = SOURCE_LABEL[s.t] or s.t or "Other"
  local name = s.n
  if type(name) == "string" then
    local _, q = name:match("^(.-) — quest: (.+)$")
    if q then name = q end
  end
  if not name and type(s.e) == "string" then name = s.e:match("^Quest: (.+)$") end
  local out = label
  if name then out = out .. ": " .. name end
  if s.z then out = out .. " (" .. s.z .. ")" end
  return out
end

-- FontString:GetStringHeight can under-report before layout, which clipped the
-- source lines at the bottom. Estimate wrapped height generously instead.
local function DetailHeight(text)
  local plain = K.Plain(text)
  local lines = 0
  for line in (plain .. "\n"):gmatch("(.-)\n") do
    lines = lines + math.max(1, math.ceil(#line / 36))
  end
  local est = lines * 15 + 24
  local real = detailText and detailText:GetStringHeight() or 0
  return math.max(est, real or 0, 40)
end

local function SetDetailText(text)
  detailText:SetText(text)
  local h = DetailHeight(text)
  detailText:SetHeight(h)
  if detailChild then detailChild:SetHeight(h) end
  if detail and detail.SetVerticalScroll then detail:SetVerticalScroll(0) end
end

local function UpdateItemButtons()
  if not craftedBtn then return end
  local r = selected
  local function fill(btn, id)
    btn.itemID = id
    btn:SetShown(id ~= nil)
    if id then
      local _, _, _, _, icon = K.ItemInstant(id)
      btn.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
      local q = select(3, ItemData(id))
      local hex = QualityHex(q)
      if hex then
        btn.border:SetColorTexture(tonumber(hex:sub(1, 2), 16) / 255,
          tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255, 1)
      end
    end
  end
  fill(craftedBtn, r and r.item)
  fill(recipeBtn, r and r.recipe)
  for i, btn in ipairs(reagentBtns or {}) do
    local reagent = r and r.reagents and r.reagents[i]
    fill(btn, reagent and reagent[1])
    if reagent then btn.count:SetText(reagent[2] and reagent[2] > 1 and tostring(reagent[2]) or "") end
  end
  if detailHint then detailHint:SetShown(r ~= nil) end
end

local function UpdateDetail()
  if not detailText then return end
  detailPending = false
  UpdateItemButtons()
  if not selected then
    SetDetailText("|cff999999Click a recipe to see where it comes from,\nits skill and its reagents.\n\nHover a recipe for the item tooltip;\nshift-click links it in chat.|r")
    return
  end
  local r = selected
  local learned = learnedSet and learnedSet[r.name:lower()] or false
  local q = RecipeQuality(r)
  local qhex = QualityHex(q)
  local lines = {}
  if qhex and type(q) == "number" and q >= 2 then
    lines[#lines + 1] = "|cff" .. qhex .. r.name .. "|r"
  else
    lines[#lines + 1] = "|cffe6c77a" .. r.name .. "|r"
  end
  local sub = browseProf
  if r.spec then sub = sub .. " - " .. r.spec end
  if qhex and QualityLabel(q) then
    sub = sub .. "  |cff" .. qhex .. QualityLabel(q) .. "|r"
  end
  lines[#lines + 1] = "|cff999999" .. sub .. "|r"
  lines[#lines + 1] = " "
  -- Where it comes from first, complete, before reagents push it off-screen.
  lines[#lines + 1] = "|cffe6c77aWhere it comes from|r"
  if r.sources and #r.sources > 0 then
    for _, s in ipairs(r.sources) do SourceLines(lines, s) end
  else
    lines[#lines + 1] = "    |cff999999unknown|r"
  end
  lines[#lines + 1] = " "
  local skill = "Requires skill " .. (r.skill or 0)
  if myRank then skill = skill .. " (yours: " .. myRank .. ")" end
  if myRank and (r.skill or 0) > myRank then
    lines[#lines + 1] = "|cfff2a659" .. skill .. "|r"
  else
    lines[#lines + 1] = skill
  end
  if learned then
    lines[#lines + 1] = "|cff80d080Learned on this character|r"
  else
    lines[#lines + 1] = "|cfff28a8aNot learned on this character|r"
  end
  local who = ns.WhoKnows(r.name)
  if #who > 0 then
    lines[#lines + 1] = "|cff999999Known by:|r " .. table.concat(who, ", ")
  end
  if r.item then
    lines[#lines + 1] = " "
    lines[#lines + 1] = "|cff999999Crafts:|r " .. (ItemName(r.item) or ("item #" .. r.item))
  end
  if r.recipe then
    lines[#lines + 1] = "|cff999999Recipe item:|r " .. (ItemName(r.recipe) or ("item #" .. r.recipe))
  end
  if r.reagents and #r.reagents > 0 then
    lines[#lines + 1] = " "
    lines[#lines + 1] = "|cffe6c77aReagents|r"
    for _, reagent in ipairs(r.reagents) do
      local name = ItemName(reagent[1]) or ("item #" .. reagent[1])
      lines[#lines + 1] = "  " .. name .. " |cff999999x" .. (reagent[2] or 1) .. "|r"
    end
  end
  SetDetailText(table.concat(lines, "\n"))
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
  r.skill:SetWidth(44)
  r.source = K.Text(r, 11, C.dim)
  r.source:SetPoint("LEFT", r, "LEFT", 334, 0)
  r.source:SetPoint("RIGHT", r, "RIGHT", -4, 0)
  -- Hovering a recipe shows the real tooltip of what it crafts (or the recipe
  -- item itself); shift-click links it, ctrl-click dresses it up.
  r:SetScript("OnEnter", function(self)
    local item = self.item
    if not item then return end
    ShowItemTooltip(self, item.item or item.recipe, item.name,
      SourceSummary(item.sources and item.sources[1]))
  end)
  r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return r
end

local function UpdateBrowseRow(r, item)
  r.item = item
  local learned = learnedSet and learnedSet[item.name:lower()] or false
  r.sel:SetShown(item == selected)
  if learned then
    r.mark:SetText("+")
    r.mark:SetTextColor(C.good[1], C.good[2], C.good[3], 1)
  elseif #ns.WhoKnows(item.name) > 0 then
    r.mark:SetText("-")
    r.mark:SetTextColor(C.gold[1], C.gold[2], C.gold[3], 1)
  else
    r.mark:SetText("-")
    r.mark:SetTextColor(C.bad[1], C.bad[2], C.bad[3], 1)
  end
  -- Name in quality colour when the crafted item is uncommon or better
  -- (Epic recipes read purple at a glance); otherwise learned/missing colour.
  local q = RecipeQuality(item)
  local qhex = QualityHex(q)
  local nameText
  if qhex and type(q) == "number" and q >= 2 then
    nameText = "|cff" .. qhex .. item.name .. "|r"
    if q >= 4 and QualityLabel(q) then
      nameText = nameText .. " |cff" .. qhex .. "[" .. QualityLabel(q) .. "]|r"
    end
  elseif learned then
    nameText = "|cff80d080" .. item.name .. "|r"
  elseif #ns.WhoKnows(item.name) > 0 then
    nameText = "|cffe6c77a" .. item.name .. "|r"
  else
    nameText = "|cffa8a8a8" .. item.name .. "|r"
  end
  if item.spec then
    nameText = nameText .. " |cff888888(" .. item.spec .. ")|r"
  end
  r.name:SetText(nameText)
  r.skill:SetText(tostring(item.skill or 0))
  if myRank and (item.skill or 0) > myRank and not learned then
    r.skill:SetTextColor(0.95, 0.65, 0.4, 1)
  else
    r.skill:SetTextColor(C.dim[1], C.dim[2], C.dim[3], 1)
  end
  r.source:SetText(SourceSummary(item.sources and item.sources[1]))
  r:SetScript("OnClick", function()
    if LinkItem(item.item or item.recipe) then return end
    selected = item
    browseList.Refresh()
    UpdateDetail()
  end)
end

local function BrowseRows()
  local all = (ns.vanilla and ns.vanilla[browseProf]) or {}
  learnedSet, myRank = ns.LearnedHere(browseProf)
  local q = strtrim(browseSearch and browseSearch:GetText() or ""):lower()
  local words = {}
  for w in q:gmatch("%S+") do words[#words + 1] = w end
  local rows, learnedCount = {}, 0
  for _, r in ipairs(all) do
    local learned = learnedSet[r.name:lower()] or false
    if learned then learnedCount = learnedCount + 1 end
    local show = true
    if browseFilter == "learned" and not learned then show = false end
    if browseFilter == "missing" and learned then show = false end
    if show and #words > 0 then
      local lname = r.name:lower()
      for _, w in ipairs(words) do
        if not lname:find(w, 1, true) then
          show = false
          break
        end
      end
    end
    if show then rows[#rows + 1] = r end
  end
  return rows, learnedCount, #all
end

-- window -------------------------------------------------------------------------------------
function ns.Refresh()
  if not win or not win:IsShown() then return end
  local chars, profs = ns.Recorded()
  local browse = page == 1
  browseSearch:SetShown(browse)
  profSelect:SetShown(browse)
  filterSelect:SetShown(browse)
  hdrBrowse:SetShown(browse)
  browseList:SetShown(browse)
  detail:SetShown(browse)
  search:SetShown(page == 2)
  hdrRec:SetShown(page == 2)
  recList:SetShown(page == 2)
  hdrProf:SetShown(page == 3)
  profList:SetShown(page == 3)
  empty:ClearAllPoints()
  if browse then
    if not browseProf then browseProf = DefaultBrowseProf() end
    local rows, learnedCount, total = BrowseRows()
    browseList.SetData(rows)
    UpdateDetail()
    status:SetText(format("%s: %d/%d learned on this character - showing %d",
      browseProf, learnedCount, total, #rows))
    empty:SetPoint("CENTER", browseList, "CENTER", 0, 0)
    empty:SetText("No recipes match. Clear the search or pick another filter.")
    empty:SetShown(#rows == 0)
  elseif page == 2 then
    status:SetText(format("%d recipes from %d professions on %d characters", ns.index.count or 0, profs, chars))
    local q = strtrim(search:GetText() or "")
    local res = ns.Search(q)
    recList.SetData(res)
    if profs == 0 then
      empty:SetText("No recipes recorded yet.\nOpen your profession window once (on each character)\nand its recipes are saved here.")
    elseif #q < 2 then
      empty:SetText("Type 2 or more letters to search the recipes of all your characters.")
    else
      empty:SetText("No character knows a recipe with that name yet.")
    end
    empty:SetPoint("CENTER", win, "CENTER", 0, 0)
    empty:SetShown(#res == 0)
  else
    status:SetText(format("%d recipes from %d professions on %d characters", ns.index.count or 0, profs, chars))
    local rows = ProfRows()
    profList.SetData(rows)
    empty:SetText("No professions yet. Open a profession window to record its recipes.")
    empty:SetPoint("CENTER", win, "CENTER", 0, 0)
    empty:SetShown(#rows == 0)
  end
end

local function Build()
  local o = ns.db.opt
  ns.db.ui.browse = ns.db.ui.browse or {}
  browseProf = DefaultBrowseProf()
  browseFilter = ns.db.ui.browse.filter or "all"
  if browseFilter ~= "learned" and browseFilter ~= "missing" then browseFilter = "all" end
  win = K.Window("AureliaRecipesWindow", "Aurelia  |cff999999Recipe Tracker|r", 740, 520, ns.db.ui.pos)

  -- browse controls
  profSelect = K.Select(win, 170, function()
    local opts = {}
    for _, prof in ipairs(Professions()) do
      opts[#opts + 1] = { value = prof, text = prof }
    end
    return opts
  end, function() return browseProf end, function(v)
    browseProf = v
    selected = nil
    ns.db.ui.browse.prof = v
    ns.Refresh()
  end)
  profSelect:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -72)
  filterSelect = K.Select(win, 120, function()
    return {
      { value = "all", text = "All" },
      { value = "learned", text = "Learned" },
      { value = "missing", text = "Missing" },
    }
  end, function() return browseFilter end, function(v)
    browseFilter = v
    ns.db.ui.browse.filter = v
    ns.Refresh()
  end)
  filterSelect:SetPoint("LEFT", profSelect, "RIGHT", 8, 0)
  browseSearch = K.Input(win, 200, "Search recipes", function() ns.Refresh() end)
  browseSearch:SetPoint("LEFT", filterSelect, "RIGHT", 12, 0)
  hdrBrowse = Header(win, { { "Recipe", 24, 252 }, { "Skill", 282, 44, "RIGHT" }, { "Source", 334, 110 } }, -104)
  browseList = K.List(win, 22, MakeBrowseRow, UpdateBrowseRow)
  browseList:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -122)
  browseList:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 12, 44)
  browseList:SetWidth(452)

  -- detail pane
  local panel = CreateFrame("Frame", nil, win)
  panel:SetPoint("TOPLEFT", win, "TOPLEFT", 476, -104)
  panel:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 64)
  K.Fill(panel, C.panel)
  K.Border(panel, C.line)
  -- Item icon buttons: crafted item, recipe item and reagents. Hover for the
  -- real game tooltip, shift-click to link, ctrl-click to dress up.
  local function ItemButton(x, y, size, label)
    local b = CreateFrame("Button", nil, panel)
    b:SetSize(size, size)
    b:SetPoint("TOPLEFT", panel, "TOPLEFT", x, y)
    b.border = K.Tex(b, "BACKGROUND", C.line)
    b.border:SetAllPoints(b)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -1)
    b.icon:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    b.count = K.Text(b, 10, C.text, "RIGHT")
    b.count:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -1, 1)
    if label then
      b.label = K.Text(panel, 9, C.dim, "CENTER")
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
  craftedBtn = ItemButton(10, -8, 36, "Crafts")
  recipeBtn = ItemButton(62, -8, 36, "Recipe")
  local reagentLabel = K.Text(panel, 9, C.dim)
  reagentLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 112, -8)
  reagentLabel:SetText("Reagents")
  reagentBtns = {}
  for i = 1, 8 do
    local col = (i - 1) % 4
    local row = math.floor((i - 1) / 4)
    reagentBtns[i] = ItemButton(112 + col * 27, -20 - row * 27, 24)
  end
  detailHint = K.Text(panel, 9, C.dim)
  detailHint:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 4)
  detailHint:SetText("Hover icons/rows: tooltip. Shift-click: link. Scroll: more.")
  detail = CreateFrame("ScrollFrame", nil, panel)
  detail:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -84)
  detail:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -10, 16)
  -- SetScrollChild only accepts a Frame; a FontString there errors and kills
  -- Build() halfway, leaving a half-built window that never opens again.
  detailChild = CreateFrame("Frame", nil, detail)
  detailChild:SetWidth(232)
  detailChild:SetHeight(40)
  detailText = K.Text(detailChild, 12)
  detailText:SetPoint("TOPLEFT", detailChild, "TOPLEFT", 0, 0)
  detailText:SetWidth(232)
  detailText:SetWordWrap(true)
  detailText:SetJustifyH("LEFT")
  detailText:SetJustifyV("TOP")
  detail:SetScrollChild(detailChild)
  detail:EnableMouseWheel(true)
  detail:SetScript("OnMouseWheel", function(self, d)
    local v = self:GetVerticalScroll() - (d or 0) * 40
    v = math.max(0, math.min(v, self:GetVerticalScrollRange() or 0))
    self:SetVerticalScroll(v)
  end)
  local credit = K.Text(win, 10, C.dim, "RIGHT")
  credit:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -16, 36)
  credit:SetText("Vanilla recipe data: CMaNGOS (GPL-3.0), pfQuest (MIT)")
  detail.panel, detail.credit = panel, credit
  local origSetShown = detail.SetShown
  detail.SetShown = function(self, shown)
    origSetShown(self, shown)
    panel:SetShown(shown)
    credit:SetShown(shown)
  end

  -- known + professions
  search = K.Input(win, 240, "Recipe name", function() ns.Refresh() end)
  search:SetPoint("TOPRIGHT", win, "TOPRIGHT", -16, -44)
  hdrRec = Header(win, { { "Recipe", 6, 250 }, { "Known by", 262, 260 } }, -76)
  hdrProf = Header(win, { { "Character", 6, 180 }, { "Profession", 192, 200 }, { "Skill", 398, 70, "RIGHT" }, { "Recipes", 476, 140, "RIGHT" } }, -76)
  recList = K.List(win, 22, MakeRecRow, UpdateRecRow)
  recList:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -94)
  recList:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 44)
  profList = K.List(win, 22, MakeProfRow, UpdateProfRow)
  profList:SetPoint("TOPLEFT", win, "TOPLEFT", 12, -94)
  profList:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -12, 44)

  empty = K.Text(win, 12, C.dim, "CENTER")
  empty:SetPoint("CENTER", win, "CENTER", 0, 0)
  empty:SetWordWrap(true)
  empty:SetWidth(480)
  local tip = K.Check(win, "Tooltip lines", function() return o.tooltip end, function(v) o.tooltip = v end,
    "Recipes: who knows it, who can learn it now, who needs more skill. Crafted items: who can make them.")
  tip:SetPoint("BOTTOMLEFT", win, "BOTTOMLEFT", 16, 16)
  local mm = K.Check(win, "Minimap button", function() return not o.minimap.hide end, function(v)
    o.minimap.hide = not v
    ns.UpdateMinimap()
  end)
  mm:SetPoint("LEFT", tip.label, "RIGHT", 16, 0)
  status = K.Text(win, 11, C.dim, "RIGHT")
  status:SetPoint("BOTTOMRIGHT", win, "BOTTOMRIGHT", -16, 17)
  tabs = K.Tabs(win, { "All Recipes", "Known", "Professions" }, function(i)
    page = i
    ns.Refresh()
  end)
  win:SetScript("OnShow", function() ns.Refresh() end)

  -- Item names arrive asynchronously; redraw the detail pane when they do.
  local watcher = CreateFrame("Frame")
  K.On(watcher, "GET_ITEM_INFO_RECEIVED")
  watcher:SetScript("OnEvent", function()
    if not (win:IsShown() and page == 1) then return end
    if listPending then
      listPending = false
      browseList.Refresh()
    end
    if detailPending then UpdateDetail() end
  end)

  recList.Layout()
  profList.Layout()
  browseList.Layout()
  tabs.Select(1)
end

function ns.Show(p, text)
  if not ns.db then
    K.Print("still loading, try /recipes again in a second")
    return
  end
  if not win then
    local ok, err = pcall(Build)
    if not ok then
      -- never leave a half-built window behind: the next /recipes retries clean
      if win then win:Hide() end
      win, tabs, search, recList, profList, empty, hdrRec, hdrProf, status = nil, nil, nil, nil, nil, nil, nil, nil, nil
      browseSearch, profSelect, filterSelect, browseList, hdrBrowse, detail, detailText, detailChild = nil, nil, nil, nil, nil, nil, nil, nil
      craftedBtn, recipeBtn, reagentBtns, detailHint = nil, nil, nil, nil
      K.Print("window failed to build: " .. tostring(err))
      return
    end
  end
  win:Show()
  tabs.Select(p or tabs.current or 1)
  if text and text ~= "" then
    search:SetText(text)
    ns.Refresh()
  end
end

function ns.Toggle()
  if win and win:IsShown() then win:Hide() else ns.Show() end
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
