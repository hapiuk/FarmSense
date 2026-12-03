-- FarmSense: small dependency-free utilities.
-- Lua 5.1 / WoW Forever. No external libraries.
local ADDON, ns = ...

local U = {}
ns.Util = U

local floor, ceil, max, min = math.floor, math.ceil, math.max, math.min
local tinsert, tremove, tsort = table.insert, table.remove, table.sort

function U.copy(value)
  if type(value) ~= "table" then return value end
  local out = {}
  for k, v in pairs(value) do out[k] = U.copy(v) end
  return out
end

-- Fill missing keys from a defaults table. Existing saved values win; a value
-- of the wrong type is replaced by the default so a corrupt save cannot crash
-- the addon. Tables are merged recursively; array defaults are only used when
-- the saved array is empty.
function U.mergeDefaults(target, defaults)
  if type(target) ~= "table" then target = {} end
  for k, d in pairs(defaults or {}) do
    local t = target[k]
    if t == nil then
      target[k] = U.copy(d)
    elseif type(d) == "table" then
      if type(t) ~= "table" then
        target[k] = U.copy(d)
      elseif #d > 0 and #t == 0 then
        target[k] = U.copy(d)
      else
        U.mergeDefaults(t, d)
      end
    elseif type(t) ~= type(d) then
      target[k] = d
    end
  end
  return target
end

function U.clamp(v, lo, hi)
  if type(v) ~= "number" then return lo end
  if lo and v < lo then return lo end
  if hi and v > hi then return hi end
  return v
end

function U.round(v, places)
  if type(v) ~= "number" then return 0 end
  local m = 10 ^ (places or 0)
  return floor(v * m + 0.5) / m
end

-- Secret-safe number conversion. Some values on the Forever client are
-- "secret" in combat: type() says number, but arithmetic and comparison throw.
-- Returning nil lets callers degrade instead of erroring.
function U.safeNum(v)
  if type(v) ~= "number" then return nil end
  if issecretvalue then
    local ok, secret = pcall(issecretvalue, v)
    if ok and secret then return nil end
  end
  local ok, n = pcall(function() return v + 0 end)
  if ok and type(n) == "number" then return n end
  return nil
end

function U.now() return time() end
function U.clock() return GetTime and GetTime() or 0 end

function U.fmtNumber(n)
  n = U.safeNum(n) or 0
  if n >= 1000000 then return ("%.1fM"):format(n / 1000000) end
  if n >= 10000 then return ("%.1fk"):format(n / 1000) end
  return tostring(floor(n + 0.5))
end

function U.fmtMoney(c)
  c = floor((U.safeNum(c) or 0) + 0.5)
  if c < 0 then c = 0 end
  local g = floor(c / 10000)
  local s = floor((c % 10000) / 100)
  local co = c % 100
  if g > 0 then return ("%dg %ds %dc"):format(g, s, co) end
  if s > 0 then return ("%ds %dc"):format(s, co) end
  return ("%dc"):format(co)
end

function U.fmtMoneyRate(copper)
  copper = floor((U.safeNum(copper) or 0) + 0.5)
  if copper <= 0 then return "0c/h" end
  if copper >= 10000 then return ("%.1fg/h"):format(copper / 10000) end
  if copper >= 100 then return ("%.0fs/h"):format(copper / 100) end
  return ("%dc/h"):format(copper)
end

-- Editable money field: "1g 20s 5c" (omit zero parts; "0c" for empty).
function U.fmtMoneyInput(c)
  c = floor((U.safeNum(c) or 0) + 0.5)
  if c < 0 then c = 0 end
  local g = floor(c / 10000)
  local s = floor((c % 10000) / 100)
  local co = c % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = g .. "g" end
  if s > 0 then parts[#parts + 1] = s .. "s" end
  if co > 0 or #parts == 0 then parts[#parts + 1] = co .. "c" end
  return table.concat(parts, " ")
end

-- Parse a player-entered amount into copper. Accepts "1g 20s 5c", "1g20s",
-- "1.5g", "20s", "5c" or a bare number (gold). Returns nil for garbage.
function U.parseMoney(text)
  if type(text) == "number" then
    if text < 0 then return nil end
    return floor(text * 10000 + 0.5)
  end
  text = U.lower(U.trim(text))
  if text == "" then return nil end
  if text:match("^%d+%.?%d*$") then
    return floor((tonumber(text) or 0) * 10000 + 0.5)
  end
  local total = 0
  local any = false
  for num, unit in text:gmatch("(%d+%.?%d*)%s*([gsc])") do
    local n = tonumber(num)
    if not n then return nil end
    any = true
    if unit == "g" then total = total + n * 10000
    elseif unit == "s" then total = total + n * 100
    else total = total + n end
  end
  if not any then return nil end
  -- Reject trailing garbage so "1g of stuff" is not silently a price.
  local rest = text:gsub("%d+%.?%d*%s*[gsc]", "")
  rest = U.trim(rest:gsub("%s+", " "))
  if rest ~= "" then return nil end
  return floor(total + 0.5)
end

function U.fmtDuration(seconds)
  seconds = max(0, floor((U.safeNum(seconds) or 0) + 0.5))
  local h = floor(seconds / 3600)
  local m = floor((seconds % 3600) / 60)
  local s = seconds % 60
  if h > 0 then return ("%dh %02dm"):format(h, m) end
  if m > 0 then return ("%dm %02ds"):format(m, s) end
  return ("%ds"):format(s)
end

function U.fmtDate(ts, withTime)
  ts = U.safeNum(ts)
  if not ts or ts <= 0 then return "never" end
  local fmt = withTime and "%Y-%m-%d %H:%M" or "%Y-%m-%d"
  return date(fmt, ts)
end

function U.fmtAgo(ts)
  ts = U.safeNum(ts)
  if not ts or ts <= 0 then return "never" end
  local d = max(0, time() - ts)
  if d < 60 then return "just now" end
  if d < 3600 then return ("%dm ago"):format(floor(d / 60)) end
  if d < 86400 then return ("%dh ago"):format(floor(d / 3600)) end
  return ("%dd ago"):format(floor(d / 86400))
end

function U.mean(values)
  local sum, n = 0, 0
  for _, v in ipairs(values or {}) do
    v = U.safeNum(v)
    if v then sum = sum + v; n = n + 1 end
  end
  return n > 0 and sum / n or nil
end

function U.median(values)
  local t = {}
  for _, v in ipairs(values or {}) do
    v = U.safeNum(v)
    if v then t[#t + 1] = v end
  end
  if #t == 0 then return nil end
  tsort(t)
  local n = #t
  if n % 2 == 1 then return t[(n + 1) / 2] end
  return (t[n / 2] + t[n / 2 + 1]) / 2
end

function U.count(t)
  local n = 0
  for _ in pairs(t or {}) do n = n + 1 end
  return n
end

function U.sortedKeys(t, cmp)
  local keys = {}
  for k in pairs(t or {}) do keys[#keys + 1] = k end
  tsort(keys, cmp or function(a, b) return tostring(a) < tostring(b) end)
  return keys
end

function U.distance2(x1, y1, x2, y2)
  local dx, dy = (x2 or 0) - (x1 or 0), (y2 or 0) - (y1 or 0)
  return dx * dx + dy * dy
end

function U.distance(x1, y1, x2, y2)
  return math.sqrt(U.distance2(x1, y1, x2, y2))
end

function U.trim(s)
  if type(s) ~= "string" then return "" end
  return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

function U.lower(s) return tostring(s or ""):lower() end

function U.split(s, sep)
  local out = {}
  if type(s) ~= "string" or s == "" then return out end
  sep = sep or ","
  local pattern = "([^" .. sep .. "]+)"
  for part in s:gmatch(pattern) do out[#out + 1] = part end
  return out
end

function U.startsWith(s, prefix)
  return type(s) == "string" and s:sub(1, #prefix) == prefix
end

function U.round2(v) return U.round(v, 2) end

function U.normaliseName(s)
  return U.lower(U.trim(s)):gsub("%s+", " ")
end

-- Deterministic, non-cryptographic hash for ids/keys.
function U.hash(s)
  s = tostring(s or "")
  local h = 5381
  for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
  return h
end

function U.bool(v)
  return v == true
end

-- Compact, human-readable data-quality labels used everywhere in the UI.
U.QUALITY = {
  OBSERVED = "OBSERVED",
  REFERENCE = "REFERENCE",
  ESTIMATED = "ESTIMATE",
  CALCULATED = "CALCULATED",
  MARKET = "MARKET",
  UNKNOWN = "UNKNOWN",
}

function U.qualityText(q)
  if q == U.QUALITY.OBSERVED then return "Observed by you" end
  if q == U.QUALITY.REFERENCE then return "Imported reference" end
  if q == U.QUALITY.ESTIMATED then return "Estimated model" end
  if q == U.QUALITY.CALCULATED then return "Calculated from data" end
  if q == U.QUALITY.MARKET then return "Market estimate" end
  return "Unknown"
end
