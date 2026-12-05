-- FarmSense: small pure helpers (formatting, time buckets, tables).
local ADDON, ns = ...
local U = ns:Module("Util")

local floor, abs, max, min = math.floor, math.abs, math.max, math.min

function U.now() return time() end
function U.clamp(v, lo, hi) if v < lo then return lo elseif v > hi then return hi end return v end
function U.round(v, places) local m = 10 ^ (places or 0); return floor(v * m + 0.5) / m end

-- ---------------------------------------------------------------- money ---
local GOLD = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:1:0|t"
local SILVER = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:1:0|t"
local COPPER = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:1:0|t"

-- Coloured "12g 34s 56c" text; compact drops copper once over 10g and silver
-- once over 1000g so HUD numbers stay short.
function U.money(copper, compact)
  copper = floor(tonumber(copper) or 0)
  local neg = copper < 0
  copper = abs(copper)
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local parts = {}
  if g > 0 then parts[#parts + 1] = "|cffffd24a" .. U.number(g, true) .. "g|r" end
  if s > 0 and not (compact and g >= 1000) then parts[#parts + 1] = "|cffd0d4dc" .. s .. "s|r" end
  if (c > 0 or #parts == 0) and not (compact and g >= 10) then parts[#parts + 1] = "|cffd59a5f" .. c .. "c|r" end
  return (neg and "-" or "") .. table.concat(parts, " ")
end

-- Plain text money (no colour codes) for widths/sorting labels.
function U.moneyPlain(copper)
  copper = floor(tonumber(copper) or 0)
  local neg = copper < 0
  copper = abs(copper)
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local out
  if g > 0 then out = ("%dg %ds"):format(g, s) elseif s > 0 then out = ("%ds %dc"):format(s, c) else out = ("%dc"):format(c) end
  return (neg and "-" or "") .. out
end

-- Parse typed money: "1g 20s 5c", "1g20s", "120s", "35c", "1.5" (gold).
function U.parseMoney(text)
  text = tostring(text or ""):lower():gsub(",", ".")
  if text:match("^%s*$") then return nil end
  local plain = tonumber(text:match("^%s*([%d%.]+)%s*$"))
  if plain then return floor(plain * 10000 + 0.5) end
  local total, found = 0, false
  for n, unit in text:gmatch("([%d%.]+)%s*([gsc])") do
    local v = tonumber(n)
    if v then
      found = true
      total = total + v * (unit == "g" and 10000 or unit == "s" and 100 or 1)
    end
  end
  if not found then return nil end
  return floor(total + 0.5)
end

-- Coin-icon money, used in tooltips.
function U.moneyIcons(copper)
  copper = floor(tonumber(copper) or 0)
  local neg = copper < 0
  copper = abs(copper)
  local g, s, c = floor(copper / 10000), floor(copper / 100) % 100, copper % 100
  local out = {}
  if g > 0 then out[#out + 1] = U.number(g, true) .. GOLD end
  if s > 0 then out[#out + 1] = s .. SILVER end
  if c > 0 or #out == 0 then out[#out + 1] = c .. COPPER end
  return (neg and "-" or "") .. table.concat(out, " ")
end

-- 1234 -> "1,234"; with short=true 18200 -> "18.2k"
function U.number(n, groupOnly)
  n = tonumber(n) or 0
  if not groupOnly and abs(n) >= 1e6 then return ("%.1fm"):format(n / 1e6) end
  if not groupOnly and abs(n) >= 1e4 then return ("%.1fk"):format(n / 1e3) end
  local s = tostring(floor(n + 0.5))
  local sign, int = s:match("^(-?)(%d+)$")
  if not int then return s end
  int = int:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
  return sign .. int
end

function U.pct(v, places)
  if not v then return "-" end
  return ("%." .. (places or 0) .. "f%%"):format(v * 100)
end

function U.signedPct(v)
  if not v then return "-" end
  local s = ("%+.0f%%"):format(v * 100)
  if v > 0.005 then return "|cff4ade80" .. s .. "|r" elseif v < -0.005 then return "|cfff87171" .. s .. "|r" end
  return "|cffa0a6b0" .. s .. "|r"
end

-- -------------------------------------------------------------- time ------
function U.duration(sec, long)
  sec = floor(tonumber(sec) or 0)
  if sec < 0 then sec = 0 end
  local h, m, s = floor(sec / 3600), floor(sec / 60) % 60, sec % 60
  if long then
    if h > 0 then return ("%d:%02d:%02d"):format(h, m, s) end
    return ("%d:%02d"):format(m, s)
  end
  if h >= 24 then return ("%dd %dh"):format(floor(h / 24), h % 24) end
  if h > 0 then return ("%dh %dm"):format(h, m) end
  if m > 0 then return ("%dm %ds"):format(m, s) end
  return ("%ds"):format(s)
end

function U.ago(t)
  if not t or t <= 0 then return "never" end
  local d = U.now() - t
  if d < 60 then return "just now" end
  if d < 3600 then return ("%dm ago"):format(floor(d / 60)) end
  if d < 86400 then return ("%dh ago"):format(floor(d / 3600)) end
  return ("%dd ago"):format(floor(d / 86400))
end

-- Local-time day index (days since epoch in the player's timezone). Used as
-- the bucket key for ledgers, price history and charts.
local tzOffset
local function tz()
  if tzOffset then return tzOffset end
  local ok, off = pcall(function()
    local t = time()
    local l, u = date("*t", t), date("!*t", t)
    l.isdst = false
    return time(l) - time(u)
  end)
  tzOffset = (ok and type(off) == "number") and off or 0
  return tzOffset
end
function U.day(t) return floor(((t or U.now()) + tz()) / 86400) end
function U.dayStart(day) return day * 86400 - tz() end
function U.dayLabel(day, fmt) return date(fmt or "%d %b", U.dayStart(day) + 43200) end
function U.weekday(day) return tonumber(date("%w", U.dayStart(day) + 43200)) end -- 0 = Sunday
U.WEEKDAYS = { [0] = "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }

-- Period ranges used by every statistics view.
U.PERIODS = {
  { key = "today", label = "Today" },
  { key = "7d", label = "7 days" },
  { key = "30d", label = "30 days" },
  { key = "90d", label = "90 days" },
  { key = "all", label = "All time" },
}
function U.periodRange(key, t)
  t = t or U.now()
  local today = U.day(t)
  if key == "today" then return U.dayStart(today), t, 1 end
  if key == "7d" then return U.dayStart(today - 6), t, 7 end
  if key == "30d" then return U.dayStart(today - 29), t, 30 end
  if key == "90d" then return U.dayStart(today - 89), t, 90 end
  return 0, t, nil
end

-- ------------------------------------------------------------- tables -----
function U.copy(t, seen)
  if type(t) ~= "table" then return t end
  seen = seen or {}
  if seen[t] then return seen[t] end
  local out = {}
  seen[t] = out
  for k, v in pairs(t) do out[U.copy(k, seen)] = U.copy(v, seen) end
  return out
end

function U.count(t) local n = 0; for _ in pairs(t or {}) do n = n + 1 end; return n end

function U.merge(dst, src)
  for k, v in pairs(src or {}) do
    if type(v) == "table" and type(dst[k]) == "table" then U.merge(dst[k], v)
    elseif dst[k] == nil then dst[k] = U.copy(v) end
  end
  return dst
end

function U.add(t, k, n) t[k] = (t[k] or 0) + (n or 1); return t[k] end

function U.addAll(dst, src, mult)
  for k, v in pairs(src or {}) do dst[k] = (dst[k] or 0) + v * (mult or 1) end
  return dst
end

function U.keys(t) local out = {}; for k in pairs(t or {}) do out[#out + 1] = k end; return out end

function U.sortedPairs(t, cmp)
  local keys = U.keys(t)
  table.sort(keys, cmp or function(a, b) return tostring(a) < tostring(b) end)
  local i = 0
  return function() i = i + 1; local k = keys[i]; if k ~= nil then return k, t[k] end end
end

-- Trim an array-like list to its newest n entries (list is oldest-first).
function U.trimList(list, n)
  local extra = #list - n
  if extra <= 0 then return end
  for i = 1, #list - extra do list[i] = list[i + extra] end
  for i = #list, #list - extra + 1, -1 do list[i] = nil end
end

function U.id()
  return ("%x%04x"):format(U.now(), math.random(0, 65535))
end

-- --------------------------------------------------------- statistics -----
function U.mean(list)
  if #list == 0 then return nil end
  local s = 0
  for i = 1, #list do s = s + list[i] end
  return s / #list
end

function U.stdev(list)
  local m = U.mean(list)
  if not m or #list < 2 then return nil end
  local s = 0
  for i = 1, #list do s = s + (list[i] - m) ^ 2 end
  return math.sqrt(s / (#list - 1))
end

function U.median(list)
  if #list == 0 then return nil end
  local c = {}
  for i = 1, #list do c[i] = list[i] end
  table.sort(c)
  local mid = floor(#c / 2)
  if #c % 2 == 1 then return c[mid + 1] end
  return (c[mid] + c[mid + 1]) / 2
end

-- ------------------------------------------------------------ strings -----
function U.trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end
function U.color(hex, text) return "|cff" .. hex .. tostring(text) .. "|r" end

U.QUALITY = {
  [0] = "9d9d9d", [1] = "ffffff", [2] = "1eff00", [3] = "0070dd",
  [4] = "a335ee", [5] = "ff8000", [6] = "e6cc80", [7] = "00ccff",
}
function U.qualityHex(q) return U.QUALITY[q or 1] or "ffffff" end

U.CLASS_COLORS = {
  WARRIOR = "c69b6d", PALADIN = "f48cba", HUNTER = "aad372", ROGUE = "fff468", PRIEST = "ffffff",
  SHAMAN = "0070dd", MAGE = "3fc7eb", WARLOCK = "8788ee", DRUID = "ff7c0a", DEATHKNIGHT = "c41e3a",
}
function U.classHex(token) return U.CLASS_COLORS[token or ""] or "d0d4dc" end
