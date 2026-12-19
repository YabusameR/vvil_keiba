local RES = GetCurrentResourceName()

------------------------------------------------------------------------
-- 画面（窓口・管理者は全画面、スマホはアプリの中で同じ画面を使う）
------------------------------------------------------------------------
local open = false

local function openUi(mode)
    if open then return end
    open = true
    SetNuiFocus(true, true)
    SendNUIMessage({ type = 'open', mode = mode or 'window', lang = Config.Locale })
end

local function closeUi()
    if not open then return end
    open = false
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'close' })
end

RegisterNetEvent('vvil_keiba:open', function(mode) openUi(mode) end)
RegisterNUICallback('close', function(_, cb) closeUi() cb(true) end)

-- 画面からサーバーへの問い合わせ（決まったものだけ通す）
local ALLOWED = { list = true, race = true, mine = true, bet = true, admin = true }
RegisterNUICallback('call', function(d, cb)
    if type(d) ~= 'table' or not ALLOWED[d.fn] then return cb({ ok = false }) end
    local args = d.args or {}
    local a, b = lib.callback.await('vvil_keiba:' .. d.fn, false, table.unpack(args))
    cb({ ok = true, a = a, b = b })
end)

------------------------------------------------------------------------
-- スマホ（sky_phone）のアプリ
------------------------------------------------------------------------
local function registerApp()
    if not Config.PhoneApp.enabled or GetResourceState('sky_phone') ~= 'started' then return end
    local ok, err = pcall(function()
        return exports.sky_phone:AddCustomApp({
            id = Config.PhoneApp.id,
            name = T('競馬'),
            description = T('ゲーム内のお金でレースに賭ける'),
            developer = 'Virtual Village',
            category = 'games',
            ui = ('https://cfx-nui-%s/html/index.html?mode=phone&lang=%s'):format(RES, Config.Locale),
            icon = ('https://cfx-nui-%s/html/icon.svg'):format(RES),
            defaultInstalled = true,
            removable = true,
        })
    end)
    if not ok then print(T('[vvil_keiba] スマホにアプリを足せませんでした: ') .. tostring(err)) end
end

CreateThread(function()
    Wait(3000)
    registerApp()
end)
AddEventHandler('onClientResourceStart', function(res)
    if res == 'sky_phone' then SetTimeout(3000, registerApp) end
end)

------------------------------------------------------------------------
-- 競馬場の地図アイコンと窓口
------------------------------------------------------------------------
CreateThread(function()
    local b = Config.Venue.blip
    local blip = AddBlipForCoord(b.coords.x, b.coords.y, b.coords.z)
    SetBlipSprite(blip, b.sprite)
    SetBlipColour(blip, b.color)
    SetBlipScale(blip, b.scale)
    SetBlipAsShortRange(blip, true)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(Config.Venue.label or T('ヴァインウッド競馬場'))
    EndTextCommandSetBlipName(blip)
end)

local ped
local function windowPos()
    local w = GlobalState.vvil_keiba_window
    if w then return vec4(w.x, w.y, w.z, w.h) end
    return Config.Venue.window
end

local function removePed()
    if ped and DoesEntityExist(ped) then
        exports.ox_target:removeLocalEntity(ped)
        DeleteEntity(ped)
    end
    ped = nil
end

local function spawnPed()
    removePed()
    local p = windowPos()
    lib.requestModel(Config.Venue.pedModel, 10000)
    ped = CreatePed(4, Config.Venue.pedModel, p.x, p.y, p.z, p.w, false, true)
    SetModelAsNoLongerNeeded(Config.Venue.pedModel)
    SetEntityInvincible(ped, true)
    FreezeEntityPosition(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    exports.ox_target:addLocalEntity(ped, {
        { name = 'vvil_keiba_window', icon = 'fa-solid fa-horse-head', label = T('馬券を買う'), distance = 2.5, onSelect = function() openUi('window') end },
    })
end

CreateThread(function()
    while true do
        local p = windowPos()
        local near = #(GetEntityCoords(cache.ped) - p.xyz) < 80.0
        if near and not ped then spawnPed() elseif not near and ped then removePed() end
        Wait(1500)
    end
end)

AddStateBagChangeHandler('vvil_keiba_window', 'global', function()
    SetTimeout(0, function() if ped then spawnPed() end end)
end)

------------------------------------------------------------------------
-- 大画面（壁掛けテレビに DUI を描く。vvil_casinorank と同じ方式）
------------------------------------------------------------------------
local screens, txd, serial = {}, nil, 0   -- screens[ページ名] = { dui, tex, used }
local TXD = 'vvil_keiba_board'
local editing, tv
local bigEdit

local function board()
    if editing and editing.c then return editing.c, editing.h end
    local b = GlobalState.vvil_keiba_boardpos
    if b then return vec3(b.x, b.y, b.z), b.h end
    return Config.Board.coords, Config.Board.heading
end

local function placeTv(c, h)
    if not tv or not DoesEntityExist(tv) then
        lib.requestModel(Config.Board.model, 10000)
        tv = CreateObjectNoOffset(Config.Board.model, c.x, c.y, c.z, false, false, false)
        SetModelAsNoLongerNeeded(Config.Board.model)
        SetEntityCollision(tv, false, false)
        FreezeEntityPosition(tv, true)
    end
    SetEntityCoordsNoOffset(tv, c.x, c.y, c.z, false, false, false)
    SetEntityHeading(tv, (h + (Config.Board.turn or 0.0)) % 360.0)
end

AddStateBagChangeHandler('vvil_keiba_boardpos', 'global', function()
    SetTimeout(0, function()
        if tv and DoesEntityExist(tv) and not editing then
            local c, h = board()
            placeTv(c, h)
        end
    end)
end)

local PAGES = { all = 'board.html?mode=all', next = 'big.html?mode=next', result = 'big.html?mode=result' }

local function sendBoard()
    local data = GlobalState.vvil_keiba_board
    if not data then return end
    local msg = json.encode({ type = 'board', data = data })
    for _, s in pairs(screens) do
        if s.tex then SendDuiMessage(s.dui, msg) end
    end
end
AddStateBagChangeHandler('vvil_keiba_board', 'global', function() SetTimeout(0, sendBoard) end)

-- そのページの画面を用意する（できあがるまでは tex が空）
local function start(page)
    local s = screens[page]
    if s then s.used = GetGameTimer() return s end
    s = { used = GetGameTimer(), dui = CreateDui(('nui://%s/html/%s&lang=%s'):format(RES, PAGES[page], Config.Locale), 1280, 720) }
    screens[page] = s
    CreateThread(function()
        while screens[page] == s and not IsDuiAvailable(s.dui) do Wait(50) end
        if screens[page] ~= s then return end
        txd = txd or CreateRuntimeTxd(TXD)
        serial = serial + 1
        local name = 'board' .. serial
        CreateRuntimeTextureFromDuiHandle(txd, name, GetDuiHandle(s.dui))
        s.tex = name
        SetTimeout(1500, sendBoard)
    end)
    return s
end

local function stop(page)
    local s = screens[page]
    if not s then return end
    screens[page] = nil
    DestroyDui(s.dui)
end

local function dropTv()
    if tv and DoesEntityExist(tv) then DeleteEntity(tv) end
    tv = nil
    if IsNamedRendertargetRegistered(Config.Board.renderTarget) then ReleaseNamedRendertarget(Config.Board.renderTarget) end
end

-- 正面から見て左から順に、どのページを出すか決める
local function bigPages(list)
    local out = {}
    for i, q in ipairs(list) do out[i] = { q = q } end
    if out[1] then
        local f = out[1].q
        local ux, uy = f.rx - f.lx, f.ry - f.ly
        for _, o in ipairs(out) do o.k = (o.q.lx + o.q.rx) * ux + (o.q.ly + o.q.ry) * uy end
        table.sort(out, function(a, b) return a.k < b.k end)
    end
    local pages = Config.Big.pages
    for i, o in ipairs(out) do o.page = pages[(i - 1) % #pages + 1] end
    return out
end

-- 大型ビジョンの面に画面を貼る（裏表どちら向きでも見えるよう両方の順で描く）
local function drawBig(q, tex)
    local function tri(x1, y1, z1, x2, y2, z2, x3, y3, z3, u1, v1, u2, v2, u3, v3)
        DrawSpritePoly(x1, y1, z1, x2, y2, z2, x3, y3, z3, 255, 255, 255, 255, TXD, tex, u1, v1, 1.0, u2, v2, 1.0, u3, v3, 1.0)
        DrawSpritePoly(x1, y1, z1, x3, y3, z3, x2, y2, z2, 255, 255, 255, 255, TXD, tex, u1, v1, 1.0, u3, v3, 1.0, u2, v2, 1.0)
    end
    tri(q.lx, q.ly, q.t, q.rx, q.ry, q.t, q.rx, q.ry, q.b, 0.0, 0.0, 1.0, 0.0, 1.0, 1.0)
    tri(q.lx, q.ly, q.t, q.rx, q.ry, q.b, q.lx, q.ly, q.b, 0.0, 0.0, 1.0, 1.0, 0.0, 1.0)
end

CreateThread(function()
    while true do
        local c, h = board()
        local me = GetEntityCoords(cache.ped)
        local d = #(me - c)
        local nearTv = d < Config.Board.showDistance
        local show = {}
        for _, o in ipairs(bigPages(GlobalState.vvil_keiba_bigs or {})) do
            local q = o.q
            if #(me - vec3((q.lx + q.rx) / 2, (q.ly + q.ry) / 2, (q.t + q.b) / 2)) < Config.Big.showDistance then show[#show + 1] = o end
        end
        if bigEdit and bigEdit.quad then show[#show + 1] = { q = bigEdit.quad, page = 'all' } end
        if nearTv then
            local s = start('all')
            if not tv then placeTv(c, h) end
            if s.tex and tv then
                if not IsNamedRendertargetRegistered(Config.Board.renderTarget) then RegisterNamedRendertarget(Config.Board.renderTarget, false) end
                if not IsNamedRendertargetLinked(Config.Board.model) then LinkNamedRendertarget(Config.Board.model) end
                SetTextRenderId(GetNamedRendertargetRenderId(Config.Board.renderTarget))
                SetScriptGfxDrawOrder(4)
                SetScriptGfxDrawBehindPausemenu(true)
                DrawSprite(TXD, s.tex, 0.5, 0.5, 1.0, 1.0, 0.0, 255, 255, 255, 255)
                SetTextRenderId(GetDefaultScriptRendertargetRenderId())
            end
        elseif tv and d > Config.Board.showDistance + 10.0 then
            dropTv()
        end
        for _, o in ipairs(show) do
            local s = start(o.page)
            if s.tex then drawBig(o.q, s.tex) end
        end
        if bigEdit then start('all') end
        -- 境目で作り直しを繰り返さないよう、5秒使わなかった画面だけ片付ける
        local t = GetGameTimer()
        for page, s in pairs(screens) do
            if t - s.used > 5000 then stop(page) end
        end
        Wait((nearTv or #show > 0 or bigEdit) and 0 or 500)
    end
end)

-- 管理者の /keiba board: 見ている壁に下書きを貼り付けて動かし、E で決める
local function camRay(dist)
    local from = GetGameplayCamCoord()
    local rot = GetGameplayCamRot(2)
    local rx, rz = math.rad(rot.x), math.rad(rot.z)
    local dir = vec3(-math.sin(rz) * math.abs(math.cos(rx)), math.cos(rz) * math.abs(math.cos(rx)), math.sin(rx))
    local to = from + dir * dist
    local ray = StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 + 16, cache.ped, 7)
    local _, hit, pos, normal = GetShapeTestResult(ray)
    return hit == 1, pos, normal, from, dir
end

RegisterNetEvent('vvil_keiba:placeBoard', function()
    if editing or bigEdit then return end
    editing = { lift = 0.0 }
    lib.showTextUI(T('[マウスホイール] 高さ  \n[E] ここに決める  \n[右クリック / Backspace] やめる'), { position = 'right-center' })
    CreateThread(function()
        while editing do
            for _, ctl in ipairs({ 14, 15, 16, 17, 24, 25, 37, 38, 44, 140, 141, 142, 177, 199, 200, 241, 242, 257, 263 }) do DisableControlAction(0, ctl, true) end
            if IsDisabledControlJustPressed(0, 241) or IsDisabledControlJustPressed(0, 15) then editing.lift = editing.lift + 0.05 end
            if IsDisabledControlJustPressed(0, 242) or IsDisabledControlJustPressed(0, 14) then editing.lift = editing.lift - 0.05 end
            local hit, pos, normal, from, dir = camRay(25.0)
            local flat = vec3(normal.x, normal.y, 0.0)
            if hit and #flat > 0.5 then
                flat = flat / #flat
                editing.c = vec3(pos.x, pos.y, pos.z + editing.lift) + flat * (Config.Board.wallGap or 0.05)
                editing.h = math.deg(math.atan(-flat.x, flat.y)) % 360.0
            else
                local p = from + dir * 3.0
                editing.c = vec3(p.x, p.y, p.z + editing.lift)
                editing.h = (GetGameplayCamRot(2).z + 180.0) % 360.0
            end
            start('all')
            placeTv(editing.c, editing.h)
            if IsDisabledControlJustPressed(0, 38) then
                local e = editing
                editing = nil
                lib.hideTextUI()
                TriggerServerEvent('vvil_keiba:boardPlaced', { x = e.c.x, y = e.c.y, z = e.c.z, h = e.h })
                lib.notify({ title = T('競馬'), description = T('大画面をここに置きました（/keiba reset で初期の場所に戻せます）'), type = 'success' })
            elseif IsDisabledControlJustPressed(0, 25) or IsDisabledControlJustPressed(0, 177) then
                editing = nil
                local c, h = board()
                placeTv(c, h)
                lib.hideTextUI()
                lib.notify({ title = T('競馬'), description = T('置くのをやめました'), type = 'inform' })
            end
            Wait(0)
        end
    end)
end)

-- 消したフェンス
local GATE_R = 0.5
local hidden = {}
local function applyGates(list)
    for _, g in ipairs(hidden) do RemoveModelHide(g.x, g.y, g.z, GATE_R, g.m, false) end
    hidden = {}
    for _, g in ipairs(list or {}) do
        CreateModelHide(g.x, g.y, g.z, GATE_R, g.m, true)
        hidden[#hidden + 1] = g
    end
end
AddStateBagChangeHandler('vvil_keiba_gates', 'global', function(_, _, value) applyGates(value) end)
CreateThread(function() applyGates(GlobalState.vvil_keiba_gates) end)

-- 管理者の /keiba gate: 狙ったフェンスを光らせ、E で消す
local picking, lit = false, nil
local function light(ent)
    if lit == ent then return end
    if lit and DoesEntityExist(lit) then SetEntityDrawOutline(lit, false) end
    lit = ent
    if lit then
        SetEntityDrawOutlineColor(255, 60, 60, 255)
        SetEntityDrawOutline(lit, true)
    end
end

RegisterNetEvent('vvil_keiba:pickGate', function()
    if picking or editing or bigEdit then return end
    picking = true
    lib.showTextUI(T('フェンスを狙う（消せるものは赤く光る）  \n[E] 消す  \n[右クリック / Backspace] 終わる'), { position = 'right-center' })
    CreateThread(function()
        while picking do
            for _, ctl in ipairs({ 24, 25, 38, 140, 141, 142, 177, 199, 200, 257, 263 }) do DisableControlAction(0, ctl, true) end
            local from = GetGameplayCamCoord()
            local rot = GetGameplayCamRot(2)
            local rx, rz = math.rad(rot.x), math.rad(rot.z)
            local to = from + vec3(-math.sin(rz) * math.cos(rx), math.cos(rz) * math.cos(rx), math.sin(rx)) * 25.0
            local _, hit, pos, _, ent = GetShapeTestResult(StartExpensiveSynchronousShapeTestLosProbe(from.x, from.y, from.z, to.x, to.y, to.z, 1 + 16, cache.ped, 7))
            hit = hit == 1 or hit == true
            local ok = hit and ent and ent ~= 0 and ent ~= tv and GetEntityType(ent) == 3 and not NetworkGetEntityIsNetworked(ent)
            light(ok and ent or nil)
            if hit then DrawMarker(28, pos.x, pos.y, pos.z, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.05, 0.05, 0.05, ok and 255 or 160, ok and 60 or 160, ok and 60 or 160, 200, false, false, 2, false, nil, nil, false) end
            if IsDisabledControlJustPressed(0, 38) then
                if ok then
                    local g = GetEntityCoords(ent)
                    local m = GetEntityModel(ent)
                    light(nil)
                    TriggerServerEvent('vvil_keiba:gatePicked', { x = g.x, y = g.y, z = g.z, m = m })
                else
                    lib.notify({ title = T('競馬'), description = T('これは建物や地形の一部なので消せません'), type = 'error' })
                end
            elseif IsDisabledControlJustPressed(0, 25) or IsDisabledControlJustPressed(0, 177) then
                picking = false
            end
            Wait(0)
        end
        light(nil)
        lib.hideTextUI()
    end)
end)

-- 開かないゲートの出入口
local doorText, doorEdit, doorBusy = false, false, false
local function pass(to)
    doorBusy = true
    DoScreenFadeOut(250)
    while not IsScreenFadedOut() do Wait(0) end
    RequestCollisionAtCoord(to.x, to.y, to.z)
    SetEntityCoords(cache.ped, to.x, to.y, to.z, false, false, false, false)
    SetEntityHeading(cache.ped, to.h)
    SetGameplayCamRelativeHeading(0.0)
    Wait(300)
    DoScreenFadeIn(250)
    doorBusy = false
end

CreateThread(function()
    while true do
        local wait, to, label = 700, nil, nil
        local list = GlobalState.vvil_keiba_doors
        if list and not doorEdit and not doorBusy and not cache.vehicle and not IsEntityDead(cache.ped) then
            local me = GetEntityCoords(cache.ped)
            for _, d in ipairs(list) do
                local da, db = #(me - vec3(d.a.x, d.a.y, d.a.z)), #(me - vec3(d.b.x, d.b.y, d.b.z))
                if math.min(da, db) < 15.0 then
                    wait = 0
                    for _, q in ipairs({ d.a, d.b }) do
                        DrawMarker(27, q.x, q.y, q.z + 0.03, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.0, 80, 220, 120, 140, false, false, 2, false, nil, nil, false)
                    end
                    if math.min(da, db) < 1.7 then
                        if da <= db then to, label = d.b, T('[E] 中に入る') else to, label = d.a, T('[E] 外に出る') end
                    end
                end
            end
        end
        if label ~= (doorText or nil) then
            if label then lib.showTextUI(label) elseif doorText then lib.hideTextUI() end
            doorText = label or false
        end
        if to and IsControlJustPressed(0, 38) then
            lib.hideTextUI()
            doorText = false
            -- 外に出るときはゲートに背を向ける
            pass(label == T('[E] 中に入る') and to or { x = to.x, y = to.y, z = to.z, h = (to.h + 180.0) % 360.0 })
        end
        Wait(wait)
    end
end)

-- 管理者の /keiba door: 今いる場所を外側、ゲートの向こうを内側にする
RegisterNetEvent('vvil_keiba:placeDoor', function()
    if doorEdit or picking or editing or bigEdit then return end
    doorEdit = true
    Wait(0)
    if doorText then lib.hideTextUI() doorText = false end
    lib.showTextUI(T('ゲートの前に立って、向こう側を見る  \n緑の輪が内側の出口  \n[マウスホイール] 距離  \n[E] 決める  \n[右クリック / Backspace] やめる'), { position = 'right-center' })
    local dist = 3.0
    while doorEdit do
        for _, ctl in ipairs({ 14, 15, 16, 17, 24, 25, 37, 38, 140, 141, 142, 177, 199, 200, 241, 242, 257, 263 }) do DisableControlAction(0, ctl, true) end
        if IsDisabledControlJustPressed(0, 241) or IsDisabledControlJustPressed(0, 15) then dist = math.min(12.0, dist + 0.5) end
        if IsDisabledControlJustPressed(0, 242) or IsDisabledControlJustPressed(0, 14) then dist = math.max(1.5, dist - 0.5) end
        local me = GetEntityCoords(cache.ped)
        local h = GetGameplayCamRot(2).z % 360.0
        local rz = math.rad(h)
        local x, y = me.x - math.sin(rz) * dist, me.y + math.cos(rz) * dist
        local ok, gz = GetGroundZFor_3dCoord(x, y, me.z + 1.0, false)
        ok = (ok == true or ok == 1) and math.abs(gz - (me.z - 1.0)) < 2.0
        DrawMarker(1, x, y, (ok and gz or me.z - 1.0), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.0, 1.0, 1.5, ok and 80 or 230, ok and 220 or 60, ok and 120 or 60, 150, false, false, 2, false, nil, nil, false)
        if IsDisabledControlJustPressed(0, 38) then
            if ok then
                TriggerServerEvent('vvil_keiba:doorPlaced', { a = { x = me.x, y = me.y, z = me.z - 1.0, h = h }, b = { x = x, y = y, z = gz, h = h } })
                doorEdit = false
            else
                lib.notify({ title = T('競馬'), description = T('そこには立てる地面がありません'), type = 'error' })
            end
        elseif IsDisabledControlJustPressed(0, 25) or IsDisabledControlJustPressed(0, 177) then
            doorEdit = false
        end
        Wait(0)
    end
    lib.hideTextUI()
end)

-- 向かい合う角2つとカメラの位置から、画面の四隅を決める（選ぶ順番はどちらからでもよい）
local function bigQuad(ax, ay, az, bx, by, bz, cx, cy, off)
    local ux, uy = bx - ax, by - ay
    local w = math.sqrt(ux * ux + uy * uy)
    local t, b = math.max(az, bz), math.min(az, bz)
    if w < 1.0 or t - b < 0.5 then return nil end
    ux, uy = ux / w, uy / w
    local fx, fy = (ax + bx) / 2 - cx, (ay + by) / 2 - cy
    if ux * fy - uy * fx < 0 then ax, ay, bx, by, ux, uy = bx, by, ax, ay, -ux, -uy end
    local nx, ny = uy, -ux
    return { lx = ax + nx * off, ly = ay + ny * off, rx = bx + nx * off, ry = by + ny * off, t = t, b = b }
end

-- 看板には当たり判定がないので、足元の2点で面を決め、視線とその面の交わる所を角にする
local function planeHit(p1, p2, from, dir)
    local ux, uy = p2.x - p1.x, p2.y - p1.y
    local w = math.sqrt(ux * ux + uy * uy)
    local nx, ny = uy / w, -ux / w
    local den = dir.x * nx + dir.y * ny
    if math.abs(den) < 0.05 then return nil end
    local t = ((p1.x - from.x) * nx + (p1.y - from.y) * ny) / den
    if t < 1.0 or t > 400.0 then return nil end
    return { x = from.x + dir.x * t, y = from.y + dir.y * t, z = from.z + dir.z * t }, t
end

-- 2点を、その中点を軸に deg 度だけ回す
local function spin(a, b, deg)
    local mx, my, r = (a.x + b.x) / 2, (a.y + b.y) / 2, math.rad(deg)
    local c, s = math.cos(r), math.sin(r)
    local function f(q) local dx, dy = q.x - mx, q.y - my return mx + dx * c - dy * s, my + dx * s + dy * c end
    local ax, ay = f(a)
    local bx, by = f(b)
    return ax, ay, bx, by
end

-- 管理者の /keiba big: 看板の足元2か所に立ってから、角を2つ狙って映す
RegisterNetEvent('vvil_keiba:placeBig', function()
    if bigEdit or doorEdit or picking or editing then return end
    bigEdit = { off = 0.15, rot = 0.0, step = 1 }
    local text = {
        T('1/5 看板の真下、左の端に立つ  \n[E] 決める'),
        T('2/5 看板の真下、右の端に立つ  \n[E] 決める'),
        T('3/5 離れて、看板の左上の角を狙う  \n[E] 決める'),
        T('4/5 右下の角を狙う  \n[E] 決める'),
        T('5/5 [マウスホイール] 手前・奥  \n[← →] 向き  \n[E] これで決める'),
    }
    local function help() lib.showTextUI(text[bigEdit.step] .. T('  \n[Backspace] やめる'), { position = 'right-center' }) end
    local function bad(msg) lib.notify({ title = T('競馬'), description = msg, type = 'error' }) end
    help()
    while bigEdit do
        local e = bigEdit
        for _, ctl in ipairs({ 14, 15, 16, 17, 24, 25, 37, 38, 140, 141, 142, 174, 175, 177, 199, 200, 241, 242, 257, 263 }) do DisableControlAction(0, ctl, true) end
        local press = IsDisabledControlJustPressed(0, 38)
        local me = GetEntityCoords(cache.ped)
        for _, q in ipairs({ e.p1 or false, e.p2 or false }) do
            if q and e.step < 5 then DrawMarker(1, q.x, q.y, q.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.3, 0.3, 3.0, 255, 200, 60, 160, false, false, 2, false, nil, nil, false) end
        end
        if e.step == 1 then
            if press then e.p1, e.step = me, 2 help() end
        elseif e.step == 2 then
            if press then
                if #(vec3(me.x, me.y, 0.0) - vec3(e.p1.x, e.p1.y, 0.0)) < 2.0 then bad(T('左の端に近すぎます。右の端まで歩いてください'))
                else e.p2, e.step = me, 3 help() end
            end
        elseif e.step < 5 then
            local _, _, _, from, dir = camRay(1.0)
            local hit, t = planeHit(e.p1, e.p2, from, dir)
            if hit then
                -- 看板に隠れないよう、同じ視線の手前に点を出す
                local k = t * 0.85
                local size = math.max(0.02, k * 0.004)
                DrawMarker(28, from.x + dir.x * k, from.y + dir.y * k, from.z + dir.z * k, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, size, size, size, 255, 60, 60, 220, false, false, 2, false, nil, nil, false)
                if e.step == 4 then e.quad = bigQuad(e.a.x, e.a.y, e.a.z, hit.x, hit.y, hit.z, from.x, from.y, e.off) end
            elseif e.step == 4 then
                e.quad = nil
            end
            if press then
                if not hit then bad(T('看板のほうを向いてください。真下ではなく、正面に離れて狙います'))
                elseif e.step == 3 then e.a, e.step = hit, 4 help()
                elseif e.quad then e.b, e.cam, e.step = hit, from, 5 help()
                else bad(T('小さすぎます。反対側の角を狙ってください')) end
            end
        else
            if IsDisabledControlJustPressed(0, 241) or IsDisabledControlJustPressed(0, 15) then e.off = math.max(-4.0, e.off - 0.1) end
            if IsDisabledControlJustPressed(0, 242) or IsDisabledControlJustPressed(0, 14) then e.off = math.min(6.0, e.off + 0.1) end
            if IsDisabledControlPressed(0, 174) then e.rot = e.rot + 0.1 end
            if IsDisabledControlPressed(0, 175) then e.rot = e.rot - 0.1 end
            local ax, ay, bx, by = spin(e.a, e.b, e.rot)
            e.quad = bigQuad(ax, ay, e.a.z, bx, by, e.b.z, e.cam.x, e.cam.y, e.off) or e.quad
            if press then
                TriggerServerEvent('vvil_keiba:bigPlaced', e.quad)
                bigEdit = nil
            end
        end
        if IsDisabledControlJustPressed(0, 177) then bigEdit = nil end
        Wait(0)
    end
    lib.hideTextUI()
end)

AddEventHandler('onResourceStop', function(res)
    if res ~= RES then return end
    if bigEdit then lib.hideTextUI() end
    if doorText or doorEdit then lib.hideTextUI() end
    if doorBusy then DoScreenFadeIn(0) end
    applyGates(nil)
    if picking then light(nil) lib.hideTextUI() end
    for page in pairs(screens) do stop(page) end
    dropTv()
    removePed()
    if editing then lib.hideTextUI() end
    if open then SetNuiFocus(false, false) end
    if Config.PhoneApp.enabled and GetResourceState('sky_phone') == 'started' then
        pcall(function() exports.sky_phone:RemoveCustomApp(Config.PhoneApp.id) end)
    end
end)
