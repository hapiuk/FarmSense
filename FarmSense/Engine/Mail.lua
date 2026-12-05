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
  local kind, item, player, bid, buyout, deposit, cut, _, _, count = C.Safe(GetInboxInvoiceInfo, i)
  kind = C.Plain(kind, "string")
  if not kind then return nil end
  return { kind = kind, item = C.Plain(item, "string"), bid = C.Num(bid) or 0, buyout = C.Num(buyout) or 0,
           deposit = C.Num(deposit) or 0, cut = C.Num(cut) or 0, count = C.Num(count) or 1 }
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

local function resolve(name)
  if not name then return nil end
  return (C.ItemInstant(name))
end

function Mail:OnTakeMoney(i)
  local sender, subject, money, _, daysLeft = header(i)
  if not subject or money <= 0 then return end
  local inv = invoice(i)
  local sale = (inv and inv.kind == "seller") or (self.patSold and subject:match(self.patSold))
  ns.Ledger:ExpectMail(money, sale and "auction" or "mail")
  if not sale then return end
  local key = mailKey(sender, subject, money, daysLeft)
  local seen = ns.db.auctions.seen
  if seen[key] then return end
  seen[key] = U.now()
  local name = inv and inv.item or (self.patSold and subject:match(self.patSold))
  local list = ns.db.auctions.sales
  list[#list + 1] = {
    t = U.now(), char = ns.DB.key, item = name, id = resolve(name), count = inv and inv.count or 1,
    price = inv and inv.bid or money, deposit = inv and inv.deposit or 0, cut = inv and inv.cut or 0, net = money,
  }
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
      r.last = math.max(r.last or 0, s.t)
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
