# wi2-freewifi-skip

Wi2 系フリー Wi-Fi（スターバックス・すかいらーく・ドトール・タリーズ等）のキャプティブポータル
「利用規約に同意する」を Windows で自動化する常駐スクリプト。約 60 分ごとに切れるセッションを、
店内で PC を開いたまま何もせず維持できます。

[English](#english) | [免責事項](#免責事項--disclaimer)

## 対応 SSID

いずれも Wi2（ワイヤ・アンド・ワイヤレス）運営の **onetap 型**（規約同意のみ・登録不要）ポータルです。

| SSID | 店舗 |
|------|------|
| `at_STARBUCKS_Wi2` | スターバックス |
| `Wi2_Free_at_[SK.GROUP]` | すかいらーくグループ（ガスト・バーミヤン・ジョナサン等） |
| `DOUTOR_FREE_Wi-Fi` | ドトール / エクセルシオール カフェ |
| `tullys_Wi-Fi` | タリーズコーヒー（旧 SSID `tullys_WiFi` も許可） |

SSID 照合は先頭ドット（実際の放送 SSID は `.Wi2_Free_at_[SK.GROUP]` のようにドット付きの場合あり）・
大文字小文字・前後空白・Windows が付ける重複プロファイル接尾辞（` 2` 等）を自動吸収します。

メール/SNS 登録が必要なポータル（マクドナルド・ローソン等）は対象外です。

## 使い方

```
git clone https://github.com/flll/wi2-freewifi-skip
```

1. 対応 SSID に接続する
2. `freewifi-skip.cmd` をダブルクリック（ログ窓付き）
3. 以後は 30 秒ごとに監視し、ポータルの壁を検知したら自動で同意 POST

バックグラウンド常駐にする場合は `freewifi-skip.cmd /hidden`。
Windows 起動時に自動開始したい場合は、そのショートカットを `shell:startup` に置いてください。

動作ログは `%LOCALAPPDATA%\freewifi-skip.log`（1MB で `.1` へローテーション）:

```powershell
Get-Content $env:LOCALAPPDATA\freewifi-skip.log -Tail 20
```

## 仕組み

1. `netsh wlan show interfaces` で現在の SSID を取得し、許可リストと照合
   （Windows 11 24H2 以降で位置情報がオフだと netsh は SSID を隠すため、
   接続プロファイル名へ自動フォールバック）
2. `http://www.msftconnecttest.com/redirect` を叩き、`service.wi2.ne.jp` への
   リダイレクト（= キャプティブポータルの壁）を検知
3. ゲートウェイが返した実 Location URL（AP コンテキスト付き）でセッション Cookie を確立
4. `POST /wi2auth/xhr/login` に `{"login_method":"onetap","login_params":{"agree":"1"}}` を送信
   — ポータルの「同意する」ボタンが実行する処理と同一
5. `generate_204` で疎通確認。以後も監視を継続し、セッション失効のたびに自動で再同意

Windows PowerShell 5.1 / PowerShell 7 の両方で動作します（`.cmd` は pwsh を優先起動）。

## 対応店舗の追加

追加したい店舗のポータルが onetap 型（`/wi2auth/xhr/login` に `agree:1` を POST する型）で
あることを確認してから、`freewifi-skip.ps1` の `$AllowedSsids` に SSID を 1 行追加してください。
確認方法: ポータルページの `freewifi/<store>/js/login*.js` に
`login_method:"onetap"` と `/wi2auth/xhr/login` が含まれていること。

## テスト

モック Wi2 ゲートウェイ（ローカル HTTP サーバ）に対する E2E テストを同梱しています。

```powershell
pwsh -File tests/run-tests.ps1        # PowerShell 7
powershell -File tests/run-tests.ps1  # Windows PowerShell 5.1
```

CI（GitHub Actions / windows-latest）でも両エンジンで同じテストを実行します。

## 免責事項 / Disclaimer

- 本ツールは**非公式**の個人利用向け自動化ツールです。株式会社ワイヤ・アンド・ワイヤレス
  （Wi2）および各店舗とは一切関係ありません。
- 本ツールは認証手続きを回避するものではなく、ポータルの「同意する」ボタンと同一の正規 API
  呼び出しを自動化するものです。利用者は同意操作を自動化することで、**Wi2 フリー Wi-Fi
  サービス利用規約に同意したものとみなされます**。規約の内容を必ず確認してください。
- 利用は自己責任です。Wi2 または店舗から要請があった場合は利用を中止してください。
- This is an **unofficial** personal automation tool, not affiliated with Wi2
  (Wire and Wireless Co., Ltd.) or any listed store. It does not bypass
  authentication — it automates the exact same consent API call the portal's
  "Agree" button performs, which means **you are agreeing to the Wi2 Free Wi-Fi
  Terms of Service**. Use at your own risk, and stop using it if Wi2 or the
  venue asks you to.

## English

Auto-consent daemon for Wi2-operated "onetap" free Wi-Fi captive portals in Japan
(Starbucks / Skylark group / Doutor / Tully's). Keeps your Windows laptop online
through the hourly session expiry with zero interaction.

**How it works**: polls the current SSID against an allowlist (with a fallback for
Windows 11 24H2+ hiding SSIDs from `netsh` when Location is off), probes
`msftconnecttest.com/redirect` for a redirect to `service.wi2.ne.jp`, establishes a
session cookie via the gateway-provided redirect URL, then POSTs the same
`{"login_method":"onetap","login_params":{"agree":"1"}}` payload the portal's
"Agree" button sends. Works on both Windows PowerShell 5.1 and PowerShell 7.

**Usage**: connect to a supported SSID, then run `freewifi-skip.cmd`
(`/hidden` for a detached background process). Logs go to
`%LOCALAPPDATA%\freewifi-skip.log`.

**Adding a store**: verify the store's portal is onetap-type (its
`freewifi/<store>/js/login*.js` posts `login_method:"onetap"` to
`/wi2auth/xhr/login`), then add its SSID to `$AllowedSsids` in
`freewifi-skip.ps1`. Registration-based portals (McDonald's, Lawson, ...) are
out of scope.

## License

[MIT](LICENSE)
