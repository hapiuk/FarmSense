-- FarmSense: optional OpenMap adapter (public API only).
-- Used only to project our route onto OpenMap's stitched world map when it is
-- installed and active. No OpenMap settings, frames or data providers are mutated.
local ADDON, ns = ...
local O = { available = false, stitched = false, reason = "not detected" }
ns.OpenMap = O

function O:Refresh()
  local api = _G.OpenMapAPI
  self.api = type(api) == "table" and api or nil
  self.available = self.api ~= nil
  self.reason = self.available and "OpenMapAPI detected" or "OpenMap not installed"
  return self.available
end

function O:IsStitched()
  if not self.api and not self:Refresh() then return false end
  if type(self.api.IsStitched) ~= "function" then return false end
  local ok, v = pcall(self.api.IsStitched)
  self.stitched = ok and v == true
  return self.stitched
end

function O:ArtTopLevel()
  if not self.api or type(self.api.ArtTopLevel) ~= "function" then return nil end
  local ok, v = pcall(self.api.ArtTopLevel)
  return ok and tonumber(v) or nil
end

-- Convert a FarmSense map-percent point to OpenMap canvas coordinates in pixels.
-- Returns x, y where y is negative from the canvas TOPLEFT, matching MapOverlay.
function O:ToCanvas(point, hostMap, width, height)
  if not (point and point.map and point.x and point.y and hostMap and width and height) then return nil end
  if not self.api and not self:Refresh() then return nil end
  if not self:IsStitched() then return nil end
  if type(self.api.WorldFromMap) ~= "function" or type(self.api.MapFromWorld) ~= "function" then return nil end
  local okU, u, v = pcall(self.api.WorldFromMap, point.map, point.x / 100, point.y / 100)
  if not okU or not u or not v then return nil end
  local okM, hx, hy = pcall(self.api.MapFromWorld, hostMap, u, v)
  if not okM or not hx or not hy then return nil end
  return hx * width, -hy * height
end

function O:GetStatus()
  return { available = self.available, stitched = self.stitched, reason = self.reason }
end
