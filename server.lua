-- 競馬（JRA の実際のレースに、ゲーム内のお金で賭ける）
-- レースは取り込み役（Config.FeedUrl）から読むか、管理者が登録する。結果も同じ。
-- 払戻金は JRA の実際の金額 ×（賭け金 / 100）
local races = {}   -- [id] = { id, date, venue, no, name, post, horses = {...}, status, result, source }

local function now() return os.time() end

local function isAdmin(src)
    return src == 0 or IsPlayerAceAllowed(src, Config.AdminGroup) or IsPlayerAceAllowed(src, 'command.keiba')
end

local function notify(src, msg, kind)
    TriggerClientEvent('ox_lib:notify', src, { title = T('競馬'), description = msg, type = kind or 'inform' })
end

local function yen(n)
    local s = tostring(math.floor(n))
    local out = s:reverse():gsub('(%d%d%d)', '%1,'):reverse()
    return (out:gsub('^,', ''))
end

local function label(r)
    return ('%s%dR %s'):format(r.venue, r.no, r.name or '')
end

------------------------------------------------------------------------
-- データベース
------------------------------------------------------------------------
CreateThread(function()
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS vvil_keiba_races (
        id VARCHAR(16) NOT NULL PRIMARY KEY,
        date CHAR(8) NOT NULL, venue VARCHAR(16) NOT NULL, no TINYINT NOT NULL,
        name VARCHAR(128) NULL, post INT NOT NULL,
        horses LONGTEXT NULL, status VARCHAR(16) NOT NULL DEFAULT 'open',
        result LONGTEXT NULL, source VARCHAR(8) NOT NULL DEFAULT 'feed', updated INT NOT NULL DEFAULT 0
    )]])
    MySQL.query.await([[CREATE TABLE IF NOT EXISTS vvil_keiba_bets (
        id INT NOT NULL AUTO_INCREMENT PRIMARY KEY,
        citizenid VARCHAR(64) NOT NULL, name VARCHAR(64) NULL,
        race_id VARCHAR(16) NOT NULL, kind VARCHAR(16) NOT NULL, combo VARCHAR(16) NOT NULL,
        amount INT NOT NULL, status VARCHAR(8) NOT NULL DEFAULT 'open',
        payout INT NOT NULL DEFAULT 0, paid TINYINT NOT NULL DEFAULT 0,
        created INT NOT NULL, settled INT NULL,
        INDEX (race_id), INDEX (citizenid)
    )]])
    local rows = MySQL.query.await('SELECT * FROM vvil_keiba_races WHERE post > ?', { now() - 14 * 86400 }) or {}
    for _, r in ipairs(rows) do
        r.horses = json.decode(r.horses or '[]') or {}
        r.result = r.result and json.decode(r.result) or nil
        races[r.id] = r
    end
    print((T('[vvil_keiba] %d レースを読み込みました')):format(#rows))
    TriggerEvent('vvil_keiba:changed')
end)

local function saveRace(r)
    r.updated = now()
    MySQL.query.await([[INSERT INTO vvil_keiba_races (id, date, venue, no, name, post, horses, status, result, source, updated)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
        ON DUPLICATE KEY UPDATE date = VALUES(date), venue = VALUES(venue), no = VALUES(no), name = VALUES(name), post = VALUES(post),
        horses = VALUES(horses), status = VALUES(status), result = VALUES(result), source = VALUES(source), updated = VALUES(updated)]],
        { r.id, r.date, r.venue, r.no, r.name, r.post, json.encode(r.horses or {}), r.status, r.result and json.encode(r.result) or nil, r.source, r.updated })
end

------------------------------------------------------------------------
-- 大画面に出すもの（GlobalState）
------------------------------------------------------------------------
local function boardData()
    local t = now()
    local upcoming, waiting, results = {}, {}, {}
    for _, r in pairs(races) do
        if r.status == 'open' and r.post > t then upcoming[#upcoming + 1] = r
        elseif r.status == 'open' and r.post > t - 2400 then waiting[#waiting + 1] = r end
        if r.status == 'official' and r.result then results[#results + 1] = r end
    end
    table.sort(upcoming, function(a, b) return a.post < b.post end)
    table.sort(waiting, function(a, b) return a.post > b.post end)
    table.sort(results, function(a, b) return a.post > b.post end)
    local wait = {}
    for i = 1, math.min(2, #waiting) do
        local r = waiting[i]
        wait[i] = { venue = r.venue, no = r.no, name = r.name, post = r.post }
    end
    -- 画面に出すのは4つ。発走で1つ抜けても埋まるように多めに送る
    local up = {}
    for i = 1, math.min(6, #upcoming) do
        local r = upcoming[i]
        local fav = {}
        for _, h in ipairs(r.horses or {}) do
            if h.pop and h.pop <= 3 and not h.scratched then fav[#fav + 1] = { num = h.num, name = h.name, odds = h.odds, pop = h.pop } end
        end
        table.sort(fav, function(a, b) return a.pop < b.pop end)
        up[i] = { venue = r.venue, no = r.no, name = r.name, post = r.post, fav = fav, runners = #(r.horses or {}) }
    end
    local res = {}
    for i = 1, math.min(4, #results) do
        local r = results[i]
        local p = r.result.payouts or {}
        res[i] = {
            venue = r.venue, no = r.no, name = r.name, post = r.post,
            win = p.win and p.win[1], umaren = p.umaren and p.umaren[1], trifecta = p.trifecta and p.trifecta[1],
        }
    end
    return { upcoming = up, waiting = wait, results = res, closeBefore = Config.Bet.closeBefore, live = Config.LiveUrl, at = t }
end

local boardDirty = false
AddEventHandler('vvil_keiba:changed', function() boardDirty = true end)
CreateThread(function()
    while true do
        if boardDirty then
            boardDirty = false
            GlobalState.vvil_keiba_board = boardData()
        end
        Wait(2000)
    end
end)
-- 締切・発走の切り替わりを反映するため、1分ごとにも作り直す
CreateThread(function()
    while true do Wait(60000) boardDirty = true end
end)

------------------------------------------------------------------------
-- 精算
------------------------------------------------------------------------
local function srcOf(cid)
    for _, id in ipairs(Bridge.LoadedPlayers()) do
        if Bridge.Identifier(id) == cid then return id end
    end
end

local function payOut(bet)
    local src = srcOf(bet.citizenid)
    if not src then return false end
    if Bridge.AddMoney(src, 'bank', bet.payout, 'vvil-keiba-payout') then
        MySQL.update.await('UPDATE vvil_keiba_bets SET paid = 1 WHERE id = ?', { bet.id })
        local r = races[bet.race_id]
        local what = bet.status == 'refund' and T('返還') or T('的中')
        notify(src, (T('%s %s %s %s ― %s円を銀行に入れました')):format(
            r and label(r) or bet.race_id, Keiba.KIND[bet.kind] and Keiba.KIND[bet.kind].label or bet.kind, bet.combo, what, yen(bet.payout)), 'success')
        return true
    end
    return false
end

-- 馬券が、取消・除外の馬を含むか（含めば返還）
local function hitsScratched(r, bet)
    local scratched = {}
    for _, n in ipairs((r.result and r.result.scratched) or {}) do scratched[n] = true end
    for _, h in ipairs(r.horses or {}) do if h.scratched then scratched[h.num] = true end end
    local picks = {}
    for v in bet.combo:gmatch('%d+') do picks[#picks + 1] = tonumber(v) end
    if Keiba.KIND[bet.kind] and Keiba.KIND[bet.kind].waku then
        -- 枠連: その枠の馬が全部いなくなったときだけ返還
        for _, w in ipairs(picks) do
            local alive = false
            for _, h in ipairs(r.horses or {}) do
                if h.waku == w and not scratched[h.num] then alive = true end
            end
            if not alive then return true end
        end
        return false
    end
    for _, n in ipairs(picks) do if scratched[n] then return true end end
    return false
end

local function settle(r)
    local bets = MySQL.query.await("SELECT * FROM vvil_keiba_bets WHERE race_id = ? AND status = 'open'", { r.id }) or {}
    local t = now()
    for _, b in ipairs(bets) do
        local status, payout = 'lost', 0
        if r.status == 'cancelled' or hitsScratched(r, b) then
            status, payout = 'refund', b.amount
        else
            local list = r.result and r.result.payouts and r.result.payouts[b.kind]
            if not list or #list == 0 then
                status, payout = 'refund', b.amount   -- 発売なし・不成立
            else
                for _, p in ipairs(list) do
                    if p.combo == b.combo then
                        status, payout = 'won', math.floor(b.amount / Config.Bet.unit * p.yen)
                    end
                end
            end
        end
        MySQL.update.await('UPDATE vvil_keiba_bets SET status = ?, payout = ?, settled = ? WHERE id = ? AND status = ?', { status, payout, t, b.id, 'open' })
        b.status, b.payout = status, payout
        if payout > 0 then payOut(b) end
    end
    if #bets > 0 then print((T('[vvil_keiba] %s を精算しました（%d枚）')):format(label(r), #bets)) end
end

-- ログインしたら、まだ受け取っていない払戻金を渡す
Bridge.OnPlayerLoaded(function(src)
    SetTimeout(5000, function()
        local cid = Bridge.Identifier(src)
        if not cid then return end
        local rows = MySQL.query.await("SELECT * FROM vvil_keiba_bets WHERE citizenid = ? AND paid = 0 AND payout > 0 AND status IN ('won','refund')", { cid }) or {}
        for _, b in ipairs(rows) do payOut(b) end
    end)
end)

local function setResult(r, result)
    r.result = result
    r.status = 'official'
    -- 結果に出た取消・除外を、出馬表にも反映する
    local s = {}
    for _, n in ipairs(result.scratched or {}) do s[n] = true end
    for _, h in ipairs(r.horses or {}) do if s[h.num] then h.scratched = true end end
    saveRace(r)
    settle(r)
    TriggerEvent('vvil_keiba:changed')
    TriggerClientEvent('ox_lib:notify', -1, { title = T('競馬'), type = 'inform',
        description = (T('%s 確定　単勝 %s（%s円）')):format(label(r), result.payouts.win and result.payouts.win[1].combo or '-', result.payouts.win and yen(result.payouts.win[1].yen) or '-') })
end

------------------------------------------------------------------------
-- 取り込み役から読む
------------------------------------------------------------------------
local feedOk, feedAt, feedErr = false, 0, nil

local function applyFeed(data)
    if type(data) ~= 'table' or type(data.races) ~= 'table' then return end
    local changed = false
    for id, fr in pairs(data.races) do
        local r = races[id]
        if not r then
            r = { id = id, source = 'feed', status = 'open' }
            races[id] = r
        end
        if r.source == 'feed' and r.status == 'open' then
            r.date, r.venue, r.no, r.name, r.post = fr.date, fr.venue, fr.no, fr.name, fr.post
            r.horses = fr.horses or r.horses
            saveRace(r)
            changed = true
        end
        if fr.status == 'official' and fr.result and r.status == 'open' then
            setResult(r, fr.result)
            changed = true
        end
    end
    if changed then TriggerEvent('vvil_keiba:changed') end
end

local function pollFeed()
    if not Config.FeedUrl then return end
    PerformHttpRequest(Config.FeedUrl, function(code, body)
        feedAt = now()
        if code == 200 and body then
            local ok, data = pcall(json.decode, body)
            if ok then
                feedOk = true
                feedErr = data.errors and data.errors[#data.errors] or nil
                applyFeed(data)
                return
            end
        end
        feedOk, feedErr = false, ('HTTP %s'):format(tostring(code))
    end, 'GET')
end

CreateThread(function()
    Wait(5000)
    while Config.FeedUrl do
        pollFeed()
        Wait(Config.FeedInterval * 1000)
    end
end)

------------------------------------------------------------------------
-- 馬券を買う
------------------------------------------------------------------------
local function runners(r)
    local n = 0
    for _, h in ipairs(r.horses or {}) do if not h.scratched then n = n + 1 end end
    return n
end

local function validPicks(r, kind, picks)
    local k = Keiba.KIND[kind]
    if not k or type(picks) ~= 'table' or #picks ~= k.picks then return false, T('選び方が正しくありません') end
    local byNum, wakuCount = {}, {}
    for _, h in ipairs(r.horses or {}) do
        byNum[h.num] = h
        if not h.scratched then wakuCount[h.waku] = (wakuCount[h.waku] or 0) + 1 end
    end
    local seen = {}
    for _, v in ipairs(picks) do
        local n = math.tointeger(tonumber(v))
        if not n then return false, T('選び方が正しくありません') end
        if k.waku then
            if not wakuCount[n] then return false, (T('%d枠に出る馬がいません')):format(n) end
            if seen[n] and wakuCount[n] < 2 then return false, (T('%d枠は1頭なので、同じ枠どうしは買えません')):format(n) end
        else
            if not byNum[n] then return false, (T('%d番の馬はいません')):format(n) end
            if byNum[n].scratched then return false, (T('%d番は取消・除外です')):format(n) end
            if seen[n] then return false, T('同じ馬を2回選んでいます') end
        end
        seen[n] = true
    end
    if not k.waku and k.picks > 1 and runners(r) < k.picks then return false, T('出走頭数が足りません') end
    return true
end

local busy = {}
lib.callback.register('vvil_keiba:bet', function(src, d)
    if busy[src] then return false, T('処理中です') end
    busy[src] = true
    local ok, a, b = pcall(function()
        if type(d) ~= 'table' then return false, T('内容が正しくありません') end
        local cid = Bridge.Identifier(src)
        if not cid then return false, T('キャラクターが読み込まれていません') end
        local r = races[tostring(d.raceId)]
        if not r then return false, T('そのレースはありません') end
        if r.status ~= 'open' or now() >= r.post - Config.Bet.closeBefore then return false, T('このレースは締め切りました') end
        local amount = math.tointeger(tonumber(d.amount))
        if not amount or amount < Config.Bet.min or amount > Config.Bet.maxPerTicket or amount % Config.Bet.unit ~= 0 then
            return false, (T('金額は %s〜%s円、%d円単位です')):format(yen(Config.Bet.min), yen(Config.Bet.maxPerTicket), Config.Bet.unit)
        end
        local okP, why = validPicks(r, d.kind, d.picks)
        if not okP then return false, why end
        local sum = MySQL.scalar.await("SELECT COALESCE(SUM(amount),0) FROM vvil_keiba_bets WHERE citizenid = ? AND race_id = ? AND status <> 'refund'", { cid, r.id }) or 0
        if sum + amount > Config.Bet.maxPerRace then
            return false, (T('1レースで買えるのは合計 %s円までです（あと %s円）')):format(yen(Config.Bet.maxPerRace), yen(math.max(0, Config.Bet.maxPerRace - sum)))
        end
        -- 銀行から。足りなければ現金から
        local bank, cash = Bridge.GetMoney(src, 'bank'), Bridge.GetMoney(src, 'cash')
        if bank + cash < amount then return false, T('お金が足りません') end
        local fromBank = math.min(bank, amount)
        local fromCash = amount - fromBank
        if fromBank > 0 and not Bridge.RemoveMoney(src, 'bank', fromBank, 'vvil-keiba-bet') then return false, T('お金を引き出せませんでした') end
        if fromCash > 0 and not Bridge.RemoveMoney(src, 'cash', fromCash, 'vvil-keiba-bet') then
            if fromBank > 0 then Bridge.AddMoney(src, 'bank', fromBank, 'vvil-keiba-refund') end
            return false, T('お金を引き出せませんでした')
        end
        local combo = Keiba.Combo(d.kind, d.picks)
        local id = MySQL.insert.await('INSERT INTO vvil_keiba_bets (citizenid, name, race_id, kind, combo, amount, created) VALUES (?, ?, ?, ?, ?, ?, ?)',
            { cid, Bridge.CharName(src), r.id, d.kind, combo, amount, now() })
        if not id then
            Bridge.AddMoney(src, 'bank', amount, 'vvil-keiba-refund')
            return false, T('記録できなかったので、お金を戻しました')
        end
        return true, (T('%s %s %s を %s円 買いました')):format(label(r), Keiba.KIND[d.kind].label, combo, yen(amount))
    end)
    busy[src] = nil
    if not ok then print('[vvil_keiba] bet error: ' .. tostring(a)) return false, T('エラーが起きました') end
    return a, b
end)

------------------------------------------------------------------------
-- 画面に渡すもの
------------------------------------------------------------------------
local function summary(r)
    return {
        id = r.id, date = r.date, venue = r.venue, no = r.no, name = r.name, post = r.post,
        status = r.status, closeAt = r.post - Config.Bet.closeBefore, runners = runners(r), source = r.source,
    }
end

lib.callback.register('vvil_keiba:list', function(src)
    local t = now()
    local list = {}
    for _, r in pairs(races) do
        if r.post > t - Config.ListDaysBefore * 86400 and r.post < t + Config.ListDaysAfter * 86400 then
            list[#list + 1] = summary(r)
        end
    end
    table.sort(list, function(a, b)
        if a.post ~= b.post then return a.post < b.post end
        return a.venue < b.venue
    end)
    local streamer = Player(src).state.streamer == true
    return { races = list, now = t, admin = isAdmin(src), live = not streamer and Config.LiveUrl or nil, streamer = streamer, kinds = Config.Kinds, bet = Config.Bet,
        money = { bank = Bridge.GetMoney(src, 'bank'), cash = Bridge.GetMoney(src, 'cash') } }
end)

lib.callback.register('vvil_keiba:race', function(src, id)
    local r = races[tostring(id)]
    if not r then return nil end
    local s = summary(r)
    s.horses, s.result, s.class = r.horses, r.result, r.class
    return s
end)

lib.callback.register('vvil_keiba:mine', function(src)
    local cid = Bridge.Identifier(src)
    if not cid then return {} end
    local rows = MySQL.query.await('SELECT id, race_id, kind, combo, amount, status, payout, paid, created FROM vvil_keiba_bets WHERE citizenid = ? ORDER BY id DESC LIMIT 60', { cid }) or {}
    for _, b in ipairs(rows) do
        local r = races[b.race_id]
        b.race = r and label(r) or b.race_id
        b.post = r and r.post or 0
    end
    return rows
end)

------------------------------------------------------------------------
-- 管理者
------------------------------------------------------------------------
-- 貼り付けた払戻金の表（JRA のページをコピーしたもの）を読む
-- Words accepted in a pasted payout table
local TYPE_WORDS = {
    ['win'] = 'win', ['place'] = 'place', ['bracket'] = 'wakuren', ['quinella'] = 'umaren', ['wide'] = 'wide',
    ['exacta'] = 'umatan', ['trio'] = 'trio', ['trifecta'] = 'trifecta',
    ['単勝'] = 'win', ['複勝'] = 'place', ['枠連'] = 'wakuren', ['ワイド'] = 'wide',
    ['馬連'] = 'umaren', ['うまれん'] = 'umaren', ['馬単'] = 'umatan', ['うまたん'] = 'umatan',
    ['3連複'] = 'trio', ['三連複'] = 'trio', ['3連単'] = 'trifecta', ['三連単'] = 'trifecta',
}
local ZEN = { ['０'] = '0', ['１'] = '1', ['２'] = '2', ['３'] = '3', ['４'] = '4', ['５'] = '5', ['６'] = '6', ['７'] = '7', ['８'] = '8', ['９'] = '9',
    ['－'] = '-', ['ー'] = '-', ['―'] = '-', ['→'] = '-', ['，'] = ',', ['　'] = ' ' }

local YEN = '^(%d+)円$'
local SCRATCH_WORDS = { '取消', '除外', '[Ss]cratched' }
local function parsePayouts(text)
    text = tostring(text or '')
    for z, h in pairs(ZEN) do text = text:gsub(z, h) end
    text = text:gsub('(%d),(%d%d%d)', '%1%2'):gsub('(%d),(%d%d%d)', '%1%2')
    local tokens = {}
    for tok in text:gmatch('%S+') do tokens[#tokens + 1] = tok end
    local payouts, cur = {}, nil
    local i = 1
    while i <= #tokens do
        local tok = tokens[i]
        local word = TYPE_WORDS[tok:lower()]
        if word then
            cur = word
        elseif cur and tok:match('^%d+[%-%d]*$') then
            local nxt = tokens[i + 1]
            local y = nxt and nxt:match('^%$?(%d+)$') or nxt and nxt:match(YEN)
            local skip = 1
            if y then
                payouts[cur] = payouts[cur] or {}
                local combo = tok:gsub('%-+', '-')
                table.insert(payouts[cur], { combo = combo, yen = tonumber(y) })
                i = i + skip
            end
        end
        i = i + 1
    end
    return payouts
end

local function parseNums(text)
    local list = {}
    for n in tostring(text or ''):gmatch('%d+') do list[#list + 1] = tonumber(n) end
    return list
end

local VENUE_CODE = {}
for code, name in pairs(Keiba.VENUES) do VENUE_CODE[name] = code end

lib.callback.register('vvil_keiba:admin', function(src, action, d)
    if not isAdmin(src) then return false, T('管理者だけが使えます') end
    d = type(d) == 'table' and d or {}
    if action == 'status' then
        return true, { feedOk = feedOk, feedAt = feedAt, feedErr = feedErr, feedUrl = Config.FeedUrl }
    elseif action == 'refresh' then
        pollFeed()
        return true, T('取り込み役から読み直しました')
    elseif action == 'addRace' then
        -- d = { date = 'YYYYMMDD', venue = '阪神', no = 11, name, time = 'HH:MM', horses = '1 馬名\n2 馬名...' }
        local date = tostring(d.date or ''):gsub('%D', '')
        local hh, mm = tostring(d.time or ''):match('(%d+)%D+(%d+)')
        local no = math.tointeger(tonumber(d.no))
        if #date ~= 8 or not hh or not no or no < 1 or no > 12 then return false, T('日付（YYYYMMDD）・発走時刻（HH:MM）・R（1〜12）を入れてください') end
        local post = os.time({ year = tonumber(date:sub(1, 4)), month = tonumber(date:sub(5, 6)), day = tonumber(date:sub(7, 8)), hour = tonumber(hh), min = tonumber(mm), sec = 0 })
        local venue = tostring(d.venue or ''):gsub('%s', '')
        local code = VENUE_CODE[venue] or ('%06d'):format(joaat(venue) % 1000000)
        local horses, nums = {}, {}
        for line in tostring(d.horses or ''):gmatch('[^\r\n]+') do
            local n, rest = line:match('^%s*(%d+)%s+(.-)%s*$')
            n = tonumber(n)
            if n and not nums[n] then
                nums[n] = true
                local scratched = false
                for _, w in ipairs(SCRATCH_WORDS) do
                    local cut, hits = rest:gsub(w, '')
                    if hits > 0 then scratched, rest = true, cut end
                end
                rest = rest:gsub('%s+$', '')
                horses[#horses + 1] = { num = n, name = rest ~= '' and rest or (n .. T('番')), scratched = scratched and true or false }
            end
        end
        if #horses < 2 then return false, T('出走馬を2頭以上（1行に「馬番 馬名」）入れてください') end
        table.sort(horses, function(a, b) return a.num < b.num end)
        for _, h in ipairs(horses) do h.waku = Keiba.WakuOf(h.num, #horses) end
        local id = date .. code .. ('%02d'):format(no)
        local r = races[id] or { id = id }
        if r.status and r.status ~= 'open' then return false, T('このレースはもう確定・中止しています') end
        r.date, r.venue, r.no, r.name, r.post, r.horses, r.status, r.source = date, venue, no, (d.name ~= '' and d.name or (no .. 'R')), post, horses, 'open', 'manual'
        races[id] = r
        saveRace(r)
        TriggerEvent('vvil_keiba:changed')
        return true, (T('%s を登録しました（%d頭）')):format(label(r), #horses)
    elseif action == 'parseResult' then
        local p = parsePayouts(d.text)
        if not p.win then return false, T('単勝が読み取れませんでした。1行に「単勝 10 480円」の形で貼り付けてください') end
        return true, { payouts = p, scratched = parseNums(d.scratched) }
    elseif action == 'setResult' then
        local r = races[tostring(d.id)]
        if not r then return false, T('そのレースはありません') end
        if r.status ~= 'open' then return false, T('このレースはもう確定・中止しています') end
        local p = parsePayouts(d.text)
        if not p.win then return false, T('単勝が読み取れませんでした') end
        setResult(r, { payouts = p, scratched = parseNums(d.scratched), manual = true })
        return true, (T('%s の結果を確定して精算しました')):format(label(r))
    elseif action == 'scratch' then
        local r = races[tostring(d.id)]
        if not r or r.status ~= 'open' then return false, T('発売中のレースではありません') end
        local s = {}
        for _, n in ipairs(parseNums(d.nums)) do s[n] = true end
        for _, h in ipairs(r.horses or {}) do h.scratched = s[h.num] or false end
        r.source = 'manual'   -- 取り込み役に上書きされないように
        saveRace(r)
        TriggerEvent('vvil_keiba:changed')
        return true, T('取消・除外を更新しました（その馬を含む馬券は、確定のときに返還されます）')
    elseif action == 'cancel' then
        local r = races[tostring(d.id)]
        if not r or r.status ~= 'open' then return false, T('発売中のレースではありません') end
        r.status = 'cancelled'
        saveRace(r)
        settle(r)
        TriggerEvent('vvil_keiba:changed')
        return true, (T('%s を中止にして、全部返還しました')):format(label(r))
    end
    return false, T('不明な操作です')
end)

------------------------------------------------------------------------
-- 窓口と大画面の置き場所
------------------------------------------------------------------------
local function loadPlace(key, gkey)
    local s = GetResourceKvpString(key)
    local ok, v = pcall(json.decode, s or '')
    GlobalState[gkey] = ok and type(v) == 'table' and v or nil
end
loadPlace('board', 'vvil_keiba_boardpos')
loadPlace('window', 'vvil_keiba_window')
loadPlace('gates', 'vvil_keiba_gates')
loadPlace('doors', 'vvil_keiba_doors')
loadPlace('bigs', 'vvil_keiba_bigs')

lib.addCommand('keiba', {
    help = T('競馬の管理（なし: 管理画面 / board: 大画面を置く / window: 窓口を今の場所へ / reset: 置き場所を初期に戻す / gate: フェンスを消す / gatereset: フェンスを戻す / door: 開かないゲートに出入口を付ける / doorreset: 出入口を外す / big: 大型ビジョンに映す / bigreset: 大型ビジョンをやめる）'),
    params = { { name = 'action', type = 'string', optional = true } },
    restricted = Config.AdminGroup,
}, function(src, args)
    local a = args.action
    if a == 'board' then
        TriggerClientEvent('vvil_keiba:placeBoard', src)
    elseif a == 'window' then
        local ped = GetPlayerPed(src)
        local c = GetEntityCoords(ped)
        local v = { x = c.x, y = c.y, z = c.z - 1.0, h = GetEntityHeading(ped) }
        SetResourceKvp('window', json.encode(v))
        GlobalState.vvil_keiba_window = v
        notify(src, T('窓口を今の場所に移しました'), 'success')
    elseif a == 'gate' then
        TriggerClientEvent('vvil_keiba:pickGate', src)
    elseif a == 'gatereset' then
        DeleteResourceKvp('gates')
        GlobalState.vvil_keiba_gates = nil
        notify(src, T('消したフェンスを全部戻しました'), 'success')
    elseif a == 'door' then
        TriggerClientEvent('vvil_keiba:placeDoor', src)
    elseif a == 'doorreset' then
        DeleteResourceKvp('doors')
        GlobalState.vvil_keiba_doors = nil
        notify(src, T('出入口を全部外しました'), 'success')
    elseif a == 'big' then
        TriggerClientEvent('vvil_keiba:placeBig', src)
    elseif a == 'bigreset' then
        DeleteResourceKvp('bigs')
        GlobalState.vvil_keiba_bigs = nil
        notify(src, T('大型ビジョンの表示を全部やめました'), 'success')
    elseif a == 'reset' then
        DeleteResourceKvp('board') DeleteResourceKvp('window')
        GlobalState.vvil_keiba_boardpos = nil
        GlobalState.vvil_keiba_window = nil
        notify(src, T('大画面と窓口を初期の場所に戻しました'), 'success')
    else
        TriggerClientEvent('vvil_keiba:open', src, 'admin')
    end
end)

RegisterNetEvent('vvil_keiba:boardPlaced', function(v)
    local src = source
    if not isAdmin(src) or type(v) ~= 'table' then return end
    v = { x = tonumber(v.x), y = tonumber(v.y), z = tonumber(v.z), h = tonumber(v.h) }
    if not (v.x and v.y and v.z and v.h) then return end
    SetResourceKvp('board', json.encode(v))
    GlobalState.vvil_keiba_boardpos = v
end)

-- 消したフェンス（競馬場のまわりだけ。全員に効く）
RegisterNetEvent('vvil_keiba:gatePicked', function(v)
    local src = source
    if not isAdmin(src) or type(v) ~= 'table' then return end
    local x, y, z, m = tonumber(v.x), tonumber(v.y), tonumber(v.z), math.tointeger(tonumber(v.m))
    if not (x and y and z and m) then return end
    if #(vec3(x, y, z) - Config.Venue.blip.coords) > Config.Gate.range then
        return notify(src, T('競馬場から離れすぎています'), 'error')
    end
    local list = GlobalState.vvil_keiba_gates or {}
    if #list >= Config.Gate.max then return notify(src, T('消せる数の上限です（/keiba gatereset で戻せます）'), 'error') end
    for _, g in ipairs(list) do
        if g.m == m and #(vec3(g.x, g.y, g.z) - vec3(x, y, z)) < 0.2 then return end
    end
    list[#list + 1] = { x = x, y = y, z = z, m = m }
    SetResourceKvp('gates', json.encode(list))
    GlobalState.vvil_keiba_gates = list
    notify(src, T('フェンスを消しました（/keiba gatereset で全部戻せます）'), 'success')
end)

-- 開かないゲートの出入口（a: 外側、b: 内側。歩きの人だけが使う）
RegisterNetEvent('vvil_keiba:doorPlaced', function(v)
    local src = source
    if not isAdmin(src) or type(v) ~= 'table' or type(v.a) ~= 'table' or type(v.b) ~= 'table' then return end
    local d = {}
    for _, k in ipairs({ 'a', 'b' }) do
        local q = v[k]
        local x, y, z, h = tonumber(q.x), tonumber(q.y), tonumber(q.z), tonumber(q.h)
        if not (x and y and z and h) then return end
        if #(vec3(x, y, z) - Config.Venue.blip.coords) > Config.Gate.range then
            return notify(src, T('競馬場から離れすぎています'), 'error')
        end
        d[k] = { x = x, y = y, z = z, h = h }
    end
    local list = GlobalState.vvil_keiba_doors or {}
    if #list >= Config.Gate.maxDoors then return notify(src, T('出入口の数の上限です（/keiba doorreset で外せます）'), 'error') end
    list[#list + 1] = d
    SetResourceKvp('doors', json.encode(list))
    GlobalState.vvil_keiba_doors = list
    notify(src, T('出入口を付けました（/keiba doorreset で外せます）'), 'success')
end)

-- 大型ビジョン（l/r: 左右の端、t/b: 上下の高さ）
RegisterNetEvent('vvil_keiba:bigPlaced', function(v)
    local src = source
    if not isAdmin(src) or type(v) ~= 'table' then return end
    local q = {}
    for _, k in ipairs({ 'lx', 'ly', 'rx', 'ry', 't', 'b' }) do
        q[k] = tonumber(v[k])
        if not q[k] then return end
    end
    if #(vec3(q.lx, q.ly, q.t) - Config.Venue.blip.coords) > Config.Big.range then
        return notify(src, T('競馬場から離れすぎています'), 'error')
    end
    local list = GlobalState.vvil_keiba_bigs or {}
    if #list >= Config.Big.max then return notify(src, T('大型ビジョンの数の上限です（/keiba bigreset で消せます）'), 'error') end
    list[#list + 1] = q
    SetResourceKvp('bigs', json.encode(list))
    GlobalState.vvil_keiba_bigs = list
    notify(src, T('大型ビジョンに映しました（/keiba bigreset で全部やめられます）'), 'success')
end)
