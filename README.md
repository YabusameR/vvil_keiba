# vvil_keiba

ゲーム内のお金でレースに賭ける、FiveM 用の競馬リソースです。レースと結果は、管理画面で入れるか、自分で用意した JSON から読み込みます。

[English](#english)

## できること

- 8つの券種: 単勝、複勝、枠連、馬連、ワイド、馬単、3連複、3連単
- 結果が出ると自動で精算。払戻金は銀行へ。いない人には、次に入ったときに渡す
- 取消・除外の馬を含む馬券は返還。レースの中止は全額返還
- 買う場所は、競馬場の窓口と、スマホのアプリ（sky_phone）
- 壁のテレビにレースの一覧、コースの大型ビジョンに「次のレース」と「最新の結果」
- 窓口・テレビ・大型ビジョン・出入口は、管理者がゲーム内で置ける

## 必要なもの

- [ox_lib](https://github.com/overextended/ox_lib)
- [ox_target](https://github.com/overextended/ox_target)
- [oxmysql](https://github.com/overextended/oxmysql)
- qbx_core / qb-core / es_extended のどれか（自動で見分けます）
- sky_phone（スマホのアプリを使うときだけ）

## 入れ方

1. `vvil_keiba` フォルダを `resources` に入れます
2. `server.cfg` に `ensure vvil_keiba` を足します（ox_lib, ox_target, oxmysql より後）
3. `config.lua` で言語（`Config.Locale = 'ja'`）と設定を変えます
4. ゲーム内で `/keiba window` と `/keiba board` を使い、窓口とテレビを置きます（初期の位置は仮です）

## コマンド（管理者）

| コマンド | 内容 |
| --- | --- |
| `/keiba` | 管理画面（レースの登録、結果、取消、中止） |
| `/keiba window` | 窓口を今の場所に動かす |
| `/keiba board` | テレビを壁に置く |
| `/keiba reset` | 窓口とテレビを初期の場所に戻す |
| `/keiba big` / `bigreset` | 大型ビジョンに映す / 全部やめる |
| `/keiba gate` / `gatereset` | 狙ったフェンスを消す / 全部戻す |
| `/keiba door` / `doorreset` | 開かないゲートに、E で通れる出入口を付ける / 全部外す |

## 結果の入れ方

管理画面に、1行に1つ「券種 組番 100円あたりの金額」を貼ります。例: `単勝 10 480円`、`3連単 10-9-16 39,270円`

## JSON からの読み込み

`Config.FeedUrl` に、次の形の JSON を返す URL を書くと、`Config.FeedInterval` 秒ごとに読みます。`post` は発走の UNIX 時刻、`yen` は100円あたりの払戻金です。`status` は、結果が出るまで `open`、出たら `official` です。払戻の券種は `win` `place` `wakuren` `umaren` `wide` `umatan` `trio` `trifecta` です。

```json
{
  "races": {
    "202612200611": {
      "date": "20261220", "venue": "Vinewood", "no": 11, "name": "Grand Cup",
      "post": 1797748800, "status": "official",
      "horses": [{ "num": 1, "waku": 1, "name": "Horse A", "jockey": "Rider A", "odds": 2.4, "pop": 1, "scratched": false }],
      "result": { "scratched": [], "payouts": { "win": [{ "combo": "1", "yen": 240 }], "umaren": [{ "combo": "1-5", "yen": 900 }] } }
    }
  }
}
```

外のサイトからデータを集めるプログラムは付いていません。AI に作ってもらうためのプロンプトを [docs/FEED_PROMPT.md](docs/FEED_PROMPT.md) に置いています。使うデータの規約は、自分で確かめてください。このリソースは、JRA などの主催者とは関係ありません。

## ライセンス

MIT

---

## English

A horse racing resource for FiveM. Players bet in-game money on races. Races and results come from the admin screen or from a JSON feed that you provide.

### Features

- Eight ticket types: win, place, bracket quinella, quinella, wide, exacta, trio and trifecta
- Tickets are settled when the result is in. Winnings go to the bank, or are paid at the next login for players who are offline
- Tickets with a scratched horse are refunded. Cancelling a race refunds everyone
- Buy from a clerk at the racetrack or in the phone app (sky_phone)
- A TV with the race list, and big screens with the next race and the latest result
- Admins place the clerk, TV, big screens and walk-through points in game

### Requirements

- [ox_lib](https://github.com/overextended/ox_lib)
- [ox_target](https://github.com/overextended/ox_target)
- [oxmysql](https://github.com/overextended/oxmysql)
- qbx_core, qb-core or es_extended (detected automatically)
- sky_phone (only for the phone app)

### Installation

1. Put the `vvil_keiba` folder in `resources`
2. Add `ensure vvil_keiba` to `server.cfg` after ox_lib, ox_target and oxmysql
3. Set the language and options in `config.lua`
4. In game, place the clerk and TV with `/keiba window` and `/keiba board` (the default spots are only placeholders)

### Commands (admins)

| Command | What it does |
| --- | --- |
| `/keiba` | Admin screen: add races, enter results, scratch, cancel |
| `/keiba window` | Move the betting clerk to where you stand |
| `/keiba board` | Place the TV on a wall |
| `/keiba reset` | Move the clerk and TV back to their default spots |
| `/keiba big` / `bigreset` | Show on a big screen / clear all |
| `/keiba gate` / `gatereset` | Remove the fence you aim at / restore all |
| `/keiba door` / `doorreset` | Add a walk-through point (E) to a closed gate / remove all |

### Entering results

Paste one payout per line in the admin screen: type, numbers, payout per $100. Examples: `Win 10 480`, `Trifecta 10-9-16 39,270`. Type words: Win, Place, Bracket, Quinella, Wide, Exacta, Trio, Trifecta.

### JSON feed

Set `Config.FeedUrl` to a URL that returns the JSON shown above. It is read every `Config.FeedInterval` seconds. `post` is the post time as a Unix timestamp and `yen` is the payout per $100. `status` is `open` until the result is in, then `official`. Payout types are `win`, `place`, `wakuren` (bracket quinella), `umaren` (quinella), `wide`, `umatan` (exacta), `trio` and `trifecta`.

No data collector is included. [docs/FEED_PROMPT.md](docs/FEED_PROMPT.md) has a prompt for building one with an AI assistant. Check the terms of any data source you use. This resource is not affiliated with the JRA or any other racing organizer.

### License

MIT
