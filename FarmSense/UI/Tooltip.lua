-- FarmSense: adds your own data to item tooltips (looted count, value,
-- 30-day trend, best source, holdings across characters, auction history).
local ADDON, ns = ...
local C, U = ns.Compat, ns.Util
local Tip = ns:Module("Tooltip")

local function add(tt, id)
  if not id or tt.fsDone == id or not ns.db.settings.itemTooltips then return end
  tt.fsDone = id
  local lines = {}
  local unit, src, vendor, net = ns.Prices:Unit(id)
  local rec = ns.db.items[id]
  if rec and rec.n > 0 then lines[#lines + 1] = { "Looted (all characters)", U.number(rec.n) } end
  if net then
    local t = ns.Prices:Trend(id)
    local trend = (t and t.change30 and (t.n30 or 0) >= 3) and ("  " .. U.signedPct(t.change30) .. " vs 30d") or ""
    lines[#lines + 1] = { "Auction (after cut)", U.money(net, true) .. trend }
  end
  if vendor and vendor > 0 then lines[#lines + 1] = { "Vendor", U.money(vendor, true) } end
  local held, per = ns.Characters:Holdings(id)
  if held > 0 then
    local n = 0
    for _ in pairs(per) do n = n + 1 end
    lines[#lines + 1] = { "Held", ("%d on %d character%s"):format(held, n, n == 1 and "" or "s") }
  end
  local sources = ns.Advisor:SourcesOf(id)
  if sources[1] then
    local s = sources[1]
    local what = s.kind == "pickpocket" and "pickpocket " or ""
    lines[#lines + 1] = { "Best source", ("%s%s (%s)"):format(what, s.name, s.kind == "mob" and U.pct(s.rate) or (("%.1f each"):format(s.perKill))) }
  end
  local sales = ns.Mail:ItemSummary(U.now() - 90 * 86400)
  local sale = sales[id]
  if sale and sale.sold > 0 then
    lines[#lines + 1] = { "Sold on AH (90d)", ("%d at avg %s%s"):format(sale.units, U.money(sale.avgUnit or 0, true),
      sale.sellThrough and ("  ·  " .. U.pct(sale.sellThrough) .. " sell-through") or "") }
  end
  if #lines == 0 then return end
  tt:AddLine(" ")
  tt:AddLine("FarmSense", 0.91, 0.69, 0.29)
  for _, l in ipairs(lines) do tt:AddDoubleLine(l[1], l[2], 0.7, 0.72, 0.76, 1, 1, 1) end
  tt:Show()
end

Tip.Add = add

function Tip:OnLogin()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tt, data)
      if tt ~= GameTooltip and tt ~= _G.ItemRefTooltip then return end
      local id = data and C.Num(data.id)
      if id then pcall(add, tt, id) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tt)
      local _, link = tt:GetItem()
      pcall(add, tt, C.ItemIDFromLink(link))
    end)
  end
  if GameTooltip then GameTooltip:HookScript("OnTooltipCleared", function(tt) tt.fsDone = nil end) end
end
