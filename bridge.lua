-- Framework bridge (server). Supports qbx_core, qb-core and es_extended, whichever is started.
-- Accounts are 'cash' and 'bank' (ESX 'money' is mapped to 'cash').
Bridge = {}

local fw, QB, ESX
local function detect()
    if fw then return fw end
    if GetResourceState('qbx_core') == 'started' then
        fw = 'qbx'
    elseif GetResourceState('qb-core') == 'started' then
        fw = 'qb'; QB = exports['qb-core']:GetCoreObject()
    elseif GetResourceState('es_extended') == 'started' then
        fw = 'esx'; ESX = exports.es_extended:getSharedObject()
    else
        fw = 'none'
    end
    return fw
end

local function player(src)
    local f = detect()
    if f == 'qbx' then return exports.qbx_core:GetPlayer(src) end
    if f == 'qb' then return QB.Functions.GetPlayer(src) end
    if f == 'esx' then return ESX.GetPlayerFromId(src) end
end

local ESX_ACCOUNT = { cash = 'money', bank = 'bank' }

function Bridge.Name() return detect() end

-- Unique id of the character (citizenid / identifier), or nil when no character is loaded
function Bridge.Identifier(src)
    local p = player(src)
    if not p then return nil end
    if fw == 'esx' then return p.identifier end
    return p.PlayerData and p.PlayerData.citizenid
end

-- Character name "First Last", or nil
function Bridge.CharName(src)
    local p = player(src)
    if not p then return nil end
    local name
    if fw == 'esx' then
        name = p.getName and p.getName() or p.name
    else
        local info = p.PlayerData and p.PlayerData.charinfo
        if info then name = ('%s %s'):format(info.firstname or '', info.lastname or '') end
    end
    if not name then return nil end
    name = name:gsub('^%s+', ''):gsub('%s+$', '')
    return name ~= '' and name or nil
end

function Bridge.GetMoney(src, account)
    local p = player(src)
    if not p then return 0 end
    if fw == 'esx' then
        local a = p.getAccount(ESX_ACCOUNT[account] or account)
        return a and a.money or 0
    end
    return p.PlayerData.money[account] or 0
end

function Bridge.AddMoney(src, account, amount, reason)
    local p = player(src)
    if not p or amount <= 0 then return amount == 0 end
    if fw == 'esx' then
        p.addAccountMoney(ESX_ACCOUNT[account] or account, amount, reason)
        return true
    end
    return p.Functions.AddMoney(account, amount, reason) and true or false
end

function Bridge.RemoveMoney(src, account, amount, reason)
    local p = player(src)
    if not p or amount <= 0 then return amount == 0 end
    if Bridge.GetMoney(src, account) < amount then return false end
    if fw == 'esx' then
        p.removeAccountMoney(ESX_ACCOUNT[account] or account, amount, reason)
        return true
    end
    return p.Functions.RemoveMoney(account, amount, reason) and true or false
end

-- Takes `amount` from cash first, then bank. Returns true and the account used ('cash', 'bank' or 'both'), or false
function Bridge.Pay(src, amount, reason)
    local cash, bank = Bridge.GetMoney(src, 'cash'), Bridge.GetMoney(src, 'bank')
    if cash + bank < amount then return false end
    local fromCash = math.min(cash, amount)
    local fromBank = amount - fromCash
    if fromCash > 0 and not Bridge.RemoveMoney(src, 'cash', fromCash, reason) then return false end
    if fromBank > 0 and not Bridge.RemoveMoney(src, 'bank', fromBank, reason) then
        if fromCash > 0 then Bridge.AddMoney(src, 'cash', fromCash, reason) end
        return false
    end
    return true, fromBank == 0 and 'cash' or (fromCash == 0 and 'bank' or 'both')
end

-- Character metadata (stored with the character)
function Bridge.GetMeta(src, key)
    local p = player(src)
    if not p then return nil end
    if fw == 'esx' then return p.getMeta and p.getMeta(key) end
    return p.PlayerData.metadata[key]
end

function Bridge.SetMeta(src, key, value)
    local p = player(src)
    if not p then return false end
    if fw == 'esx' then
        if not p.setMeta then return false end
        p.setMeta(key, value)
        return true
    end
    p.Functions.SetMetaData(key, value)
    return true
end

-- Server ids of players who have a character loaded
function Bridge.LoadedPlayers()
    local list = {}
    for _, id in ipairs(GetPlayers()) do
        id = tonumber(id)
        if player(id) then list[#list + 1] = id end
    end
    return list
end

-- Calls fn(src) when a character finishes loading
function Bridge.OnPlayerLoaded(fn)
    AddEventHandler('QBCore:Server:PlayerLoaded', function(p)
        local f = detect()
        if f == 'qbx' or f == 'qb' then fn(p.PlayerData.source) end
    end)
    AddEventHandler('esx:playerLoaded', function(src)
        if detect() == 'esx' then fn(src) end
    end)
end
