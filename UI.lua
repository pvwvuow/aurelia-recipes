local ADDON, ns = ...
local K = ns.K
local C = K.C

local win, tabs, search, recList, profList, empty, hdrRec, hdrProf, status
local page = 1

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
  r.char:SetWidth(150)
  r.prof = K.Text(r, 12)
  r.prof:SetPoint("LEFT", r, "LEFT", 160, 0)
  r.prof:SetWidth(160)
  r.rank = K.Text(r, 12, C.gold, "RIGHT")
  r.rank:SetPoint("LEFT", r, "LEFT", 324, 0)
  r.rank:SetWidth(70)
  r.count = K.Text(r, 11, C.dim, "RIGHT")
  r.count:SetPoint("LEFT", r, "LEFT", 398, 0)
  r.count:SetWidth(110)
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

function ns.Refresh()
  if not win or not win:IsShown() then return end
  local chars, profs = ns.Recorded()
  status:SetText(format("%d recipes from %d professions on %d characters", ns.index.count or 0, profs, chars))
  if page == 1 then
    profList:Hide()
    hdrProf:Hide()
    search:Show()
    hdrRec:Show()
    recList:Show()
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
    empty:SetShown(#res == 0)
  else
    search:Hide()
    recList:Hide()
    hdrRec:Hide()
    hdrProf:Show()
    profList:Show()
    local rows = ProfRows()
    profList.SetData(rows)
    empty:SetText("No professions yet. Open a profession window to record its recipes.")
    empty:SetShown(#rows == 0)
  end
end

local function Build()
  local o = ns.db.opt
  win = K.Window("AureliaRecipesWindow", "Aurelia  |cff999999Recipe Tracker|r", 600, 460, ns.db.ui.pos)
  search = K.Input(win, 240, "Recipe name", function() ns.Refresh() end)
  search:SetPoint("TOPRIGHT", win, "TOPRIGHT", -16, -44)
  hdrRec = Header(win, { { "Recipe", 6, 250 }, { "Known by", 262, 260 } }, -76)
  hdrProf = Header(win, { { "Character", 6, 150 }, { "Profession", 160, 160 }, { "Skill", 324, 70, "RIGHT" }, { "Recipes", 398, 110, "RIGHT" } }, -76)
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
  tabs = K.Tabs(win, { "Recipes", "Professions" }, function(i)
    page = i
    ns.Refresh()
  end)
  win:SetScript("OnShow", function() ns.Refresh() end)
  recList.Layout()
  profList.Layout()
  tabs.Select(1)
end

function ns.Show(p, text)
  if not ns.db then return end
  if not win then Build() end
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
