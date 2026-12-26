-- Recipe Tracker: marks on the world map. Own pins, so it works on every client without
-- libraries; also sets the game's waypoint and a TomTom arrow where those exist.
local ADDON, ns = ...
local K = ns.K
local C = K.C

local MAX_MARKS = 60
local pins, tomtom = {}, {}
local hooked = false

local function Marks()
  return ns.db and ns.db.ui.marks
end

local function Same(a, b)
  return a.mapID == b.mapID and a.x == b.x and a.y == b.y and a.name == b.name
end

-- position of a mark on the map being shown (also on the continent that holds its zone)
local function OnShownMap(m, shown)
  local x, y = m.x / 100, m.y / 100
  if m.mapID == shown then return x, y end
  if C_Map and C_Map.GetMapRectOnMap then
    local info = C_Map.GetMapInfo and C_Map.GetMapInfo(shown)
    -- continents only: neighbouring zones have overlapping rectangles
    if info and info.mapType == 2 then
      local minX, maxX, minY, maxY = C_Map.GetMapRectOnMap(m.mapID, shown)
      if minX and maxX and maxX > minX and maxY > minY then
        return minX + x * (maxX - minX), minY + y * (maxY - minY)
      end
    end
  end
end

local function MakePin(canvas)
  local p = CreateFrame("Button", nil, canvas)
  p:SetSize(18, 18)
  if p.SetFrameStrata then p:SetFrameStrata("HIGH") end
  if p.SetFrameLevel then p:SetFrameLevel(2200) end
  p.edge = K.Tex(p, "BACKGROUND", { 0, 0, 0, 1 })
  p.edge:SetAllPoints(p)
  p.fill = K.Tex(p, "ARTWORK", C.gold)
  p.fill:SetPoint("TOPLEFT", p, "TOPLEFT", 3, -3)
  p.fill:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -3, 3)
  p.num = K.Text(p, 9, { 0, 0, 0, 1 }, "CENTER")
  p.num:SetPoint("CENTER", p, "CENTER", 0, 0)
  p:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  p:SetScript("OnEnter", function(self)
    local m = self.mark
    if not (m and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(m.name, C.gold[1], C.gold[2], C.gold[3])
    GameTooltip:AddLine((m.role or "") .. (m.recipe and (" - " .. m.recipe) or ""), 1, 1, 1, true)
    if m.note then GameTooltip:AddLine(m.note, C.dim[1], C.dim[2], C.dim[3], true) end
    GameTooltip:AddLine(format("%s %.1f, %.1f", ns.ZoneName(m.zone), m.x, m.y), 1, 1, 1)
    GameTooltip:AddLine("Right-click: remove this mark", C.dim[1], C.dim[2], C.dim[3])
    GameTooltip:Show()
  end)
  p:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  p:SetScript("OnClick", function(self, button)
    if button == "RightButton" then
      if GameTooltip then GameTooltip:Hide() end
      ns.Unmark(self.mark)
    end
  end)
  return p
end

function ns.UpdatePins()
  local marks = Marks()
  local map = WorldMapFrame
  if not (marks and map and map.GetMapID) then return end
  local canvas = (map.ScrollContainer and map.ScrollContainer.Child) or (map.GetCanvas and map:GetCanvas())
  if not canvas then return end
  local shown = map:GetMapID()
  if not shown then return end
  local w, h = canvas:GetWidth(), canvas:GetHeight()
  local zoom = (map.GetCanvasScale and map:GetCanvasScale()) or 1
  local scale = (zoom > 0) and (1 / zoom) or 1
  local used = 0
  for i, m in ipairs(marks) do
    local x, y = OnShownMap(m, shown)
    if x then
      used = used + 1
      local p = pins[used] or MakePin(canvas)
      pins[used] = p
      p.mark = m
      p.num:SetText(tostring(i))
      p:SetScale(scale)
      p:ClearAllPoints()
      p:SetPoint("CENTER", canvas, "TOPLEFT", x * w / scale, -y * h / scale)
      p:Show()
    end
  end
  for i = used + 1, #pins do pins[i]:Hide() end
end

local function HookMap()
  if hooked or not WorldMapFrame then return end
  hooked = true
  for _, method in ipairs({ "OnMapChanged", "OnCanvasScaleChanged", "OnCanvasSizeChanged" }) do
    if WorldMapFrame[method] then hooksecurefunc(WorldMapFrame, method, function() ns.UpdatePins() end) end
  end
  WorldMapFrame:HookScript("OnShow", function() ns.UpdatePins() end)
end

local function SetArrow(m)
  if C_Map and C_Map.SetUserWaypoint and C_Map.CanSetUserWaypointOnMap and UiMapPoint
    and C_Map.CanSetUserWaypointOnMap(m.mapID) then
    local ok = pcall(function()
      C_Map.SetUserWaypoint(UiMapPoint.CreateFromCoordinates(m.mapID, m.x / 100, m.y / 100))
      if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then
        C_SuperTrack.SetSuperTrackedUserWaypoint(true)
      end
    end)
    if ok then ns.waypointMark = m end
  end
end

local function AddTomTom(m)
  if not (TomTom and TomTom.AddWaypoint) then return end
  local ok, uid = pcall(TomTom.AddWaypoint, TomTom, m.mapID, m.x / 100, m.y / 100,
    { title = m.name .. (m.recipe and (" - " .. m.recipe) or ""), from = "Aurelia Recipes", persistent = false })
  if ok and uid then tomtom[m] = uid end
end

local function DropExtras(m)
  if tomtom[m] then
    if TomTom and TomTom.RemoveWaypoint then pcall(TomTom.RemoveWaypoint, TomTom, tomtom[m]) end
    tomtom[m] = nil
  end
  if ns.waypointMark == m then
    if C_Map and C_Map.ClearUserWaypoint then pcall(C_Map.ClearUserWaypoint) end
    ns.waypointMark = nil
  end
end

function ns.OpenMap(mapID)
  if not mapID then return end
  if InCombatLockdown and InCombatLockdown() then
    K.Print("marked - open the map after combat")
    return
  end
  if OpenWorldMap then
    OpenWorldMap(mapID)
  elseif WorldMapFrame then
    if ShowUIPanel then ShowUIPanel(WorldMapFrame) else WorldMapFrame:Show() end
    if WorldMapFrame.SetMapID then WorldMapFrame:SetMapID(mapID) end
  end
  HookMap()
  ns.UpdatePins()
end

local function Add(place, recipe)
  local marks = Marks()
  local m = {
    name = place.name, zone = place.zone, x = place.x, y = place.y, mapID = place.mapID,
    role = place.role, note = place.note, recipe = recipe,
  }
  for _, old in ipairs(marks) do
    if Same(old, m) then return old, false end
  end
  while #marks >= MAX_MARKS do DropExtras(table.remove(marks, 1)) end
  marks[#marks + 1] = m
  return m, true
end

-- Marks one place, points the arrow at it and opens its map.
function ns.Mark(place, recipe)
  if not Marks() then return false end
  if not place.mapID then
    K.Print(place.zone and (place.name .. " has no map position (inside " .. ns.ZoneName(place.zone) .. ")")
      or (place.name .. " has no map position"))
    return false
  end
  local m, new = Add(place, recipe)
  if new then AddTomTom(m) end
  SetArrow(m)
  K.Print("marked " .. ns.PlaceText(place))
  HookMap()
  ns.OpenMap(m.mapID)
  if ns.Refresh then ns.Refresh() end
  return true
end

-- Marks every place of a recipe; the map opens at `best`.
function ns.MarkAll(places, recipe, best)
  if not Marks() or #places == 0 then
    K.Print("no map positions for " .. (recipe or "this recipe"))
    return 0
  end
  local n = math.min(#places, MAX_MARKS)
  for i = 1, n do
    local m, new = Add(places[i], recipe)
    if new then AddTomTom(m) end
  end
  best = best or places[1]
  SetArrow((Add(best, recipe)))
  K.Print(n .. " places marked for " .. (recipe or "?"))
  HookMap()
  ns.OpenMap(best.mapID)
  if ns.Refresh then ns.Refresh() end
  return n
end

function ns.Unmark(m)
  local marks = Marks()
  if not marks then return end
  for i, old in ipairs(marks) do
    if old == m then
      table.remove(marks, i)
      DropExtras(m)
      break
    end
  end
  ns.UpdatePins()
  if ns.Refresh then ns.Refresh() end
end

function ns.ClearMarks()
  local marks = Marks()
  if not marks then return end
  local n = #marks
  for i = n, 1, -1 do DropExtras(table.remove(marks, i)) end
  ns.UpdatePins()
  if ns.Refresh then ns.Refresh() end
  K.Print(n == 0 and "there are no marks" or (n .. " marks removed"))
end

-- called at login: saved marks show up as soon as the map is opened
function ns.InitMap()
  HookMap()
end
