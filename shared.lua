-- サーバーと画面の両方で使う決まりごと
Keiba = {}

Keiba.KIND = {}
local LABEL = { win = '単勝', place = '複勝', wakuren = '枠連', umaren = '馬連', wide = 'ワイド', umatan = '馬単', trio = '3連複', trifecta = '3連単' }
for _, k in ipairs(Config.Kinds) do
    k.label = T(LABEL[k.id])
    Keiba.KIND[k.id] = k
end

Keiba.VENUES = {
    ['01'] = '札幌', ['02'] = '函館', ['03'] = '福島', ['04'] = '新潟', ['05'] = '東京',
    ['06'] = '中山', ['07'] = '中京', ['08'] = '京都', ['09'] = '阪神', ['10'] = '小倉',
}

-- 頭数から JRA の枠番を決める（8頭以下は馬番＝枠番。9頭以上は外の枠から2頭ずつ入る）
function Keiba.WakuOf(num, runners)
    if runners <= 8 then return num end
    local base = runners // 8          -- どの枠にも入る頭数
    local extra = runners % 8          -- 外の extra 枠は 1頭多い
    local n = num
    for w = 1, 8 do
        local size = base + ((w > 8 - extra) and 1 or 0)
        if n <= size then return w end
        n = n - size
    end
    return 8
end

-- 組番を JRA の書き方に（順不同の券種は小さい順）
function Keiba.Combo(kind, picks)
    local k = Keiba.KIND[kind]
    local p = {}
    for i, v in ipairs(picks) do p[i] = math.tointeger(tonumber(v)) end
    if k and not k.ordered then table.sort(p) end
    return table.concat(p, '-')
end
