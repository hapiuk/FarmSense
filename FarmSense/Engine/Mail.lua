-- FarmSense: auction sales, purchases and expiries read from the player's own
-- mailbox invoices. This is what turns "gold arrived in the mail" into
-- "sold 20 Linen Cloth for 1g 40s", giving real realised prices and
-- sell-through rates. Everything stays local.
local ADDON, ns = ...
local C, U, I = ns.Compat, ns.Util, ns.Items
local Mail = ns:Module("Mail")

local function subjectPattern(key)
  local fmt = _G[key]
  if type(fmt) ~= "string" then return nil end
  fmt = fmt:gsub("[%^%$%(%)%.%[%]%*%+%-%?%%]", "%%%0"):gsub("%%%%s", "(.+)")
  return "^" .. fmt .. "$"
end

local function header(i)
  local _, _, sender, subject, money, cod, daysLeft, hasItem = C.Safe(GetInboxHeaderInfo, i)
  return C.Plain(sender, "string"), C.Plain(subject, "string"), C.Num(money) or 0, C.Num(cod) or 0, C.Num(daysLeft) or 0, hasItem
end

local function invoice(i)
  if type(GetInboxInvoiceInfo) ~= "function" then return nil end
  -- invoiceType, itemName, playerName, bid, buyout, deposit, consignment,
  -- moneyDelay, etaHour, etaMin, count, commerceAuction
  local ok, kind, item, _, bid, buyout, deposit, cut, _, _, _, count = pcall(GetInboxInvoiceInfo, i)
  if not ok then return nil end
  kind = C.Plain(kind, "string")
  if not kind then return nil end
  count = C.Num(count)
  return { kind = kind, item = C.Plain(item, "string"), bid = C.Num(bid) or 0, buyout = C.Num(buyout) or 0,
           deposit = C.Num(deposit) or 0, cut = C.Num(cut) or 0, count = (count and count > 0) and count or 1 }
end

-- A stable key for one mail across visits: the arrival hour is derived from
-- daysLeft (auction mail lives 30 days).
local function mailKey(sender, subject, money, daysLeft)
  local arrival = math.floor((U.now() - (30 - daysLeft) * 86400) / 3600)
  return table.concat({ tostring(sender), tostring(subject), tostring(money), tostring(arrival) }, "|")
end

function Mail:Init()
  self.patExpired = subjectPattern("AUCTION_EXPIRED_MAIL_SUBJECT")
  self.patRemoved = subjectPattern("AUCTION_REMOVED_MAIL_SUBJECT")
  self.patSold = subjectPattern("AUCTION_SOLD_MAIL_SUBJECT")
  self.patWon = subjectPattern("AUCTION_WON_MAIL_SUBJECT")
  ns.Events:On("MAIL_INBOX_UPDATE", function() Mail:Scan() end)
  if hooksecurefunc then
    pcall(hooksecurefunc, "TakeInboxMoney", function(i) Mail:OnTakeMoney(i) end)
    pcall(hooksecurefunc, "AutoLootMailItem", function(i) Mail:OnTakeMoney(i) end)
  end
end

-- Item id for an item name. The client only answers for items it has
-- cached, and a sold item has usually left your bags, so fall back to
-- the names FarmSense has seen (looted items and the item cache).
local function resolve(name)
  if type(name) ~= "string" or name == "" then return nil end
  local id = C.ItemInstant(name)
  if id then return id end
  for iid, it in pairs(ns.db.items or {}) do
    if type(it) == "table" and it.name == name then return tonumber(iid) end
  end
  for iid, f in pairs(I.cache or {}) do
    if f.name == name and not f.pending then return iid end
  end
  return nil
end
Mail.Resolve = resolve

-- Is this mail sender one of your own characters (gold moved between alts)?
function Mail:IsOwnChar(sender)
  if type(sender) ~= "string" or sender == "" then return false end
  local name = sender:match("^([^%-]+)") or sender
  for key, c in pairs(ns.db.chars or {}) do
    if key ~= ns.DB.key and (c.name == name or key == sender) then return true end
  end
  return false
end

-- Fill in item ids for records saved before the item was known (the
-- Market tab and tooltips look sales up by id).
function Mail:Backfill()
  local au, left = ns.db.auctions, 0
  for _, list in ipairs({ au.sales, au.buys, au.expired }) do
    for _, e in ipairs(list) do
      if not e.id and e.item then
        e.id = resolve(e.item)
        if not e.id then left = left + 1 end
      end
    end
  end
  self.missing = left
  return left
end

function Mail:OnLogin()
  self:Backfill()
  ns.Events:Listen("ITEMS_LOADED", function() if (Mail.missing or 0) > 0 then Mail:Backfill() end end)
end

function Mail:OnTakeMoney(i)
  local sender, subject, money, _, daysLeft = header(i)
  if not subject or money <= 0 then return end
  local inv = invoice(i)
  local sale = (inv and inv.kind == "seller") or (self.patSold and subject:match(self.patSold))
  ns.Ledger:ExpectMail(money, sale and "auction" or (self:IsOwnChar(sender) and "transfer") or "mail")
  if not sale then return end
  local key = mailKey(sender, subject, money, daysLeft)
  local seen = ns.db.auctions.seen
  if seen[key] then return end
  seen[key] = U.now()
  local name = inv and inv.item or (self.patSold and subject:match(self.patSold))
  local list = ns.db.auctions.sales
  local count = inv and inv.count or 1
  local price = inv and inv.bid > 0 and inv.bid or money
  local deposit = inv and inv.deposit or 0
  -- Some clients leave the consignment field at 0: the cut is what the
  -- buyer paid plus the deposit refund minus what arrived.
  local cut = inv and inv.cut > 0 and inv.cut or math.max(0, price + deposit - money)
  -- The mail arrives when the auction sells: daysLeft dates it to the
  -- minute even if you open the mailbox days later.
  local at = math.floor(U.now() - math.max(0, 30 - (daysLeft or 30)) * 86400)
  list[#list + 1] = {
    t = U.now(), at = at, char = ns.DB.key, item = name, id = resolve(name), count = count,
    price = price, unit = math.floor(price / count + 0.5), deposit = deposit, cut = cut, net = money,
  }
  if not list[#list].id then self.missing = (self.missing or 0) + 1 end
  ns.Events:Emit("AUCTION_SALE", list[#list])
end

-- Purchases and expiries do not move money when opened, so read them on scan.
function Mail:Scan()
  local n = C.Num(C.Safe(GetInboxNumItems)) or 0
  local seen = ns.db.auctions.seen
  for i = 1, n do
    local sender, subject, money, _, daysLeft = header(i)
    if subject then
      local key = mailKey(sender, subject, money, daysLeft)
      if not seen[key] then
        local inv = invoice(i)
        local expired = (self.patExpired and subject:match(self.patExpired)) or (self.patRemoved and subject:match(self.patRemoved))
        if inv and inv.kind == "buyer" then
          seen[key] = U.now()
          local list = ns.db.auctions.buys
          list[#list + 1] = { t = U.now(), char = ns.DB.key, item = inv.item, id = resolve(inv.item), count = inv.count, price = inv.bid }
        elseif expired then
          seen[key] = U.now()
          local list = ns.db.auctions.expired
          local name = expired
          local cancelled = self.patRemoved and subject:match(self.patRemoved) ~= nil
          list[#list + 1] = { t = U.now(), char = ns.DB.key, item = name, id = resolve(name), cancelled = cancelled }
        end
      end
    end
  end
end

-- Per-item auction history: sold count/value, expiries, sell-through, avg price.
function Mail:ItemSummary(from)
  from = from or 0
  local out = {}
  local function row(name, id)
    local k = id or name or "?"
    local r = out[k]
    if not r then r = { id = id, name = name, sold = 0, units = 0, gross = 0, net = 0, expired = 0, bought = 0, spent = 0 }; out[k] = r end
    return r
  end
  for _, s in ipairs(ns.db.auctions.sales) do
    if s.t >= from then
      local r = row(s.item, s.id)
      r.sold, r.units, r.gross, r.net = r.sold + 1, r.units + (s.count or 1), r.gross + (s.price or 0), r.net + (s.net or 0)
      if not r.last or s.t >= r.last then
        r.last, r.lastUnit, r.lastCount = s.t, s.unit or math.floor((s.price or 0) / (s.count or 1) + 0.5), s.count or 1
      end
    end
  end
  for _, e in ipairs(ns.db.auctions.expired) do
    if e.t >= from and not e.cancelled then local r = row(e.item, e.id); r.expired = r.expired + 1 end
  end
  for _, b in ipairs(ns.db.auctions.buys) do
    if b.t >= from then local r = row(b.item, b.id); r.bought, r.spent = r.bought + (b.count or 1), r.spent + (b.price or 0) end
  end
  for _, r in pairs(out) do
    local tries = r.sold + r.expired
    r.sellThrough = tries > 0 and r.sold / tries or nil
    r.avgUnit = r.units > 0 and r.gross / r.units or nil
  end
  return out
end
