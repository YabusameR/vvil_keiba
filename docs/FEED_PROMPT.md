# 取り込み役の作り方（AI に渡すプロンプト）

[English](#english)

`vvil_keiba` に、レースと結果を自動で渡す小さなサーバーを AI に作ってもらうためのプロンプトです。取り込み役のコードは、このリポジトリには入っていません。

**使う前に**: データ元の利用規約と robots.txt を自分で確かめてください。自動アクセスや再配布を断っているサイトがあります。JRA のサイトも、自動アクセスを断ることがあります。断られたら、避ける方法を探すのではなく、許可を取るか、別のデータ元か手入力を使ってください。

`【 】` を書き換えて渡します。

```text
FiveM のリソース vvil_keiba に、競馬のレースと結果を渡す小さな HTTP サーバーを作ってください。

# データ元
- 【使うデータ元の URL と、使ってよいことを確認した規約や契約】
- 最初に規約と robots.txt を読み、自動アクセスが許されているか教えてください。許されていない、または 403 などで断られたら、回避せずに止まって報告してください。

# 動かす環境
- 【Python 3 の標準ライブラリだけ】で書く。Linux の systemd で動かす
- FiveM サーバーと同じマシンの 127.0.0.1:8092 だけで待ち受け、外には公開しない
- 専用の権限の低いユーザーで動かす systemd の設定ファイルも作る

# 返すもの
- GET /state で次の JSON を返す
{
  "races": {
    "<レースID>": {
      "date": "YYYYMMDD", "venue": "競馬場名", "no": 11, "name": "レース名",
      "post": 発走時刻の UNIX 時刻（秒）,
      "status": "open" または "official",
      "horses": [{ "num": 馬番, "waku": 枠番, "name": "馬名", "jockey": "騎手", "odds": 単勝オッズ, "pop": 人気順, "scratched": 取消・除外なら true }],
      "result": { "scratched": [取消・除外の馬番], "payouts": { "<券種>": [{ "combo": "組番", "yen": 100円あたりの払戻金 }] } }
    }
  },
  "errors": ["最近のエラー。なければ空"]
}
- レースID は16文字以内で、同じレースではずっと変えない（例: 日付 + 場コード2桁 + レース番号2桁）
- 券種: win 単勝 / place 複勝 / wakuren 枠連 / umaren 馬連 / wide ワイド / umatan 馬単 / trio 3連複 / trifecta 3連単
- combo は "-" でつなぐ。単勝・複勝は "5"。枠連・馬連・ワイド・3連複は小さい順（"5-12"）。馬単・3連単は着順（"12-5-3"）
- 複勝・ワイド・同着のように当たりが複数あるものは、全部並べる
- 発売のなかった券種は、キーごと省く（vvil_keiba が返還する）
- result は、公式に確定して払戻金が全部出てから入れ、同時に status を official にする。vvil_keiba は official を見るとすぐ精算し、やり直さないので、途中の結果は絶対に出さない

# 読みに行く間隔（データ元に負担をかけない）
- 出馬表: 起動時と、開催日の朝に1回。あとは3時間ごと
- オッズ: 発走60分前から、10分ごと。そのレースの分だけ
- 結果: 発走後でまだ確定していないレースがある間だけ、3分ごと
- 開催がない日は読みに行かない。1回ごとに2秒以上あける。規約に決まりがあれば、そちらに従う
- 失敗したら間隔を延ばす。読んだ結果はファイルに残し、再起動しても読み直さない

# 確かめること
- 保存したページを使い、出馬表、確定した結果、同着、取消、枠連のないレースの読み取りをテストする
- 時刻は日本時間で扱い、UNIX 時刻に正しく直す
- ページの形が変わって読めないときは、推測で埋めずに errors に入れ、そのレースを open のままにする
```

できたら、`config.lua` に次のように書きます。

```lua
Config.FeedUrl = 'http://127.0.0.1:8092/state'
Config.FeedInterval = 60
```

`/keiba` の管理画面に「動いています」と出れば、つながっています。はじめは少額の馬券で、精算の結果が公式の払戻金と合うか確かめてください。

---

## English

A prompt you can give to an AI assistant to build a small server that feeds races and results to `vvil_keiba`. The feed itself is not included in this repository.

**Before you use it**: check the terms of use and robots.txt of your data source. Some sites do not allow automated access or redistribution, and the JRA site may refuse automated access. If you are refused, do not look for a way around it: get permission, use another source, or enter results by hand.

Replace the parts in `[ ]`.

```text
Build a small HTTP server that gives horse races and results to the FiveM resource vvil_keiba.

# Data source
- [URL of the source, and the terms or agreement that allow you to use it]
- First read the terms and robots.txt and tell me whether automated access is allowed. If it is not, or if the site refuses (403 etc.), do not work around it. Stop and report.

# Environment
- Use [only the Python 3 standard library]. It runs on Linux under systemd
- Listen on 127.0.0.1:8092 only, on the same machine as the FiveM server. Never expose it
- Also write a systemd unit that runs it as a dedicated low-privilege user

# Output
- GET /state returns this JSON
{
  "races": {
    "<race id>": {
      "date": "YYYYMMDD", "venue": "track name", "no": 11, "name": "race name",
      "post": post time as a Unix timestamp in seconds,
      "status": "open" or "official",
      "horses": [{ "num": horse number, "waku": bracket number, "name": "horse", "jockey": "jockey", "odds": win odds, "pop": betting rank, "scratched": true if scratched }],
      "result": { "scratched": [scratched numbers], "payouts": { "<type>": [{ "combo": "numbers", "yen": payout per 100 staked }] } }
    }
  },
  "errors": ["recent errors, or empty"]
}
- The race id is at most 16 characters and never changes for the same race (e.g. date + 2-digit track code + 2-digit race number)
- Types: win / place / wakuren (bracket quinella) / umaren (quinella) / wide / umatan (exacta) / trio / trifecta
- Join combo with "-". Win and place: "5". Bracket quinella, quinella, wide and trio: ascending ("5-12"). Exacta and trifecta: finishing order ("12-5-3")
- List every winning combination for place, wide and dead heats
- Leave out the key of any type that was not sold (vvil_keiba refunds it)
- Add result only when the race is official and every payout is known, and set status to official at the same time. vvil_keiba settles as soon as it sees official and does not redo it, so never publish a partial result

# Polling (keep the load on the source low)
- Race cards: at start and once on the morning of a race day, then every 3 hours
- Odds: every 10 minutes from 60 minutes before post time, for that race only
- Results: every 3 minutes, only while a race has started and is not official yet
- Do not poll on days without racing. Wait at least 2 seconds between requests. If the terms set a limit, follow that instead
- Back off after errors. Cache what you read in a file so that a restart does not fetch it again

# Checks
- Using saved pages, test race cards, official results, dead heats, scratches and races without a bracket quinella
- Handle the time zone of the source and convert it to Unix time correctly
- If the page layout changes and cannot be read, do not guess. Add an entry to errors and leave the race open
```

Then set this in `config.lua`:

```lua
Config.FeedUrl = 'http://127.0.0.1:8092/state'
Config.FeedInterval = 60
```

The feed is connected when the `/keiba` admin screen says "Running". Start with small bets and check that the payouts match the official ones.
