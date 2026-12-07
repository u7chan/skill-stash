---
name: ffmpeg-speedup-telop
description: 動画の指定区間だけを倍速化し、他の区間は等倍のまま、テロップを焼き込む。複数区間・テロップ位置・表示区間・フェードに対応し、必要ならiOSで再生できるH.264/AACのMP4へ正規化し、`--verify` で出力を自動検証する。動画の一部だけ速度を変えたい、操作ログに倍速バッジを入れたい、iPhone向けに変換して結果を確認したいときに使う。
---

# ffmpeg speedup telop

ffmpegで「指定区間だけ倍速 + テロップ焼き込み + iOS向け正規化 + 出力検証」を行う。区間の分割・結合・検証は `scripts/video-edit.sh` が処理する。手でフィルタを組む場合は `references/recipes.md` を使う。

## 前提

- `ffmpeg` と `ffprobe`。libx264・libfreetype・fontconfig が有効であること。
- bash 3.2 以降（macOS 標準の `/bin/bash` で動く）。
- `ffmpeg -hide_banner -filters | grep drawtext` が通ること。`drawtext` がなければテロップは焼けない。
- 日本語テロップは fontconfig の `:lang=ja` でフォントを自動選択する。見つからない環境では `--font` を指定する。
- 出力は既存ファイルを上書きしない。`-y` を明示したときだけ上書きする。

mise 等でffmpegのバージョンが未設定の場合は、実行パスを明示する。

```bash
FFMPEG=/path/to/ffmpeg FFPROBE=/path/to/ffprobe \
  ./scripts/video-edit.sh ...
```

## 最短手順

1. 入力・区間・倍率・テロップ・iOS要否・検証要否を確定する。区間は秒（`24`、`24.5`）または `HH:MM:SS(.ms)`。ENDは排他。
2. `--dry-run` で区間の分割、テロップの表示区間、フィルタgraphを確認する。
3. 実行する。`--verify` を付けると出力を自動検証し、失敗時は終了コード1を返す。
4. テロップの見た目は指定区間の中点付近でフレームを抜いて目視する。

```bash
# 24s〜44sだけ3倍速、他は等倍。下部中央に >> x3 を焼き、出力を検証する
./scripts/video-edit.sh -i input.mp4 -o out.mp4 \
  --start 24 --end 44 --speed 3 --telop '>> x3' --verify

# 複数区間を別々の倍率で。表示区間は指定した各区間の出力タイムライン位置
./scripts/video-edit.sh -i input.mp4 -o out.mp4 \
  --segment 24-44@3 --segment 1:10-1:20@1.5 --segment 3:00-3:30@0.5 \
  --telop '>> x3' --telop-fade 0.3 --verify

# テロップを上部右に置き、出力の5s〜8sだけ出す。iOS向けに正規化して検証する
./scripts/video-edit.sh -i input.mp4 -o out-ios.mp4 \
  --start 24 --end 44 --speed 3 --telop '>> x3' \
  --telop-position top-right --telop-window 5-8 --ios --verify
```

## スクリプトの動作

- 入力タイムラインを「等倍」「倍速」の区間に分割し、`trim` と `concat` で戻す。前後の等倍区間も再エンコードする。
- 倍速区間には `setpts` と `atempo` を付ける。速度変更後は `fps` で再サンプリングし、CFRに戻す。これを省略すると、エンコーダ側のフレーム補間で尺が数フレームずれることがある。
- `fps` は区間の長さを1フレーム未満に丸める。その端数は区間数だけ積み上がるため、区間境界を累積で丸めて各区間のフレーム数を固定し（`tpad` + `trim=end_frame`）、音声も同じ長さに揃える（`apad` + `atrim=end`）。20区間でもA/Vのずれは1フレーム未満に収まる。
- 音声は `atempo` を0.5〜2.0の段に分割して適用する（古いffmpegでも動く）。
- 複数区間は開始時刻でソートし、重複・範囲外・逆転は実行前にエラーにする。自動で並べ替えるため、指定順は問わない。
- テロップの既定の表示区間は、指定した区間すべて（倍率1を含む）。`--start 2 --end 4 --speed 1 --telop ...` は従来どおり2〜4秒にだけ焼かれる。
- テロップは連結後の映像に1回だけ `drawtext` を付け、`enable` で表示区間を切り替える。既定の表示区間は指定した各区間の出力タイムライン位置で、隣接する区間は1つに結合する（結合しないとフェードが境界で0に落ちる）。
- 表示区間は `t` が出力タイムラインの秒である点に注意する。区間の位置は「前半の尺 + その区間の尺（倍速なら割った尺）」で変わる。
- テロップは下部中央、白文字、黒の半透明ボックスが既定。位置は `--telop-position` で変える。文字列は一時ファイルへ書き `textfile=` で渡すため、`%` や `'` を含んでもエスケープ不要。
- 回転メタデータ付き動画は、ffmpegのautorotate後の表示寸法でテロップサイズとiOS上限を判定する。
- `--ios` は H.264 High@4.1 / yuv420p / 30fps以下 / AAC-LC 48kHz stereo / faststart。1920x1080（縦は1080x1920）を超える場合だけダウンスケールし、黒帯は追加しない。
- 音声がない入力は映像だけを出力する。映像と音声のどちらかが短い入力では、短い側を複製フレーム／無音で埋めて出力尺を揃える。
- `--verify` はエンコード後に出力を `ffprobe` で読み直し、尺・映像の尺・A/Vの尺の差・コーデック・pix_fmt・解像度・fps・フレーム数・音声形式を確認する。`--ios` では profile/level・解像度上限・fps上限も確認する。判定基準は `references/verify.md`。

## オプション

| オプション | 説明 |
| --- | --- |
| `-i`, `-o` | 入力と出力。出力の親ディレクトリは存在している必要がある |
| `--start`, `--end`, `--speed` | 倍速区間を1つ指定する。ENDは排他。動画末尾を超えるENDは微小超過のみ末尾へ丸める |
| `--segment START-END[@SPEED]` | 倍速区間を複数指定する。繰り返し可。`@SPEED` を省略したときは `--speed` を既定値に使う。`--start`/`--end` とは併用できない |
| `--telop` | 焼き込む文字列。例 `'>> x3'` |
| `--telop-file` | テロップをファイルから読む。長文・複数行・記号入りに向く |
| `--telop-position` | `bottom`（既定）/ `top` / `center` / `bottom-left` / `bottom-right` / `top-left` / `top-right` |
| `--telop-window START-END` | テロップを出す出力タイムライン区間。繰り返し可。既定は指定した各区間の出力位置 |
| `--telop-fade` | 各表示区間の端でフェードする秒数。既定はフェードなし |
| `--telop-color`, `--box-color` | 文字色（既定 `white`）とボックス色（既定 `black`） |
| `--font` | フォントファイル。省略時は fontconfig で自動選択 |
| `--font-size` | 文字サイズ(px)。既定は元動画の高さの5.75% |
| `--box-opacity` | 背景ボックスの不透明度。既定 `0.55`。`0` でボックスを消す |
| `--telop-margin` | 端からの余白(px)。既定は高さの7.2% |
| `--ios` | iOS向けに正規化する |
| `--fps` | 出力フレームレート。既定は入力と同じ。`--ios` では30fpsに制限 |
| `--crf`, `--preset` | libx264の画質設定。既定は CRF 20 / medium |
| `--audio-bitrate` | AACビットレート。既定 `192k` |
| `--verify` | 出力を自動検証する。失敗時は終了コード1 |
| `-y` | 既存の出力を上書きする |
| `--dry-run`, `--validate-only` | 検証結果とフィルタgraph・コマンドだけ表示してエンコードしない |

## 検証

期待尺は区間ごとの和で決まる。

```text
output = Σ (区間の尺 / 倍率)   # 等倍区間は 倍率1として合算
```

`--verify` はこの値と実測を突き合わせ、`verify: ok` / `verify: FAIL` を1行ずつ出す。判定基準・許容誤差・失敗時の読み方は `references/verify.md`。

自動検証が通っても、テロップの見た目は目視で確認する。速度区間の中点、開始直前、終了直後の3点でフレームを抜く。

```bash
ffmpeg -ss 23.5 -i out.mp4 -frames:v 1 check_before.png
ffmpeg -ss 26   -i out.mp4 -frames:v 1 check_mid.png
ffmpeg -ss 40   -i out.mp4 -frames:v 1 check_after.png
```

- `format=duration` はAACのprimingで数十ms長くなることがある。`--verify` はこの差を許容誤差に含めている。
- iOS向けはデスクトップのQuickTimeで再生できても実機確認の代わりにはならない。iPhoneのFiles/Safariで再生する。

## iOS向けの判断

- 1080pクラスに収める。H.264 High@4.1は1920x1080@30まで（マクロブロック上限8192）。1920x1080は8160マクロブロックで、30fpsなら上限内。
- 2090x1252のような中途半端な解像度はlevel 5.0を要求する。iPhoneの世代によっては再生できないため、`--ios` でダウンスケールする。詳細は `references/ios.md`。
- 縦動画は1080x1920を上限にする。
- 黒帯は追加しない。アスペクト比を保ち、プレイヤー側のレターボックスに任せる。
- 4Kのまま配信するならH.264はlevel 5.xが必要で、古い端末では再生できない。HEVCも選択肢だが、このスクリプトはHEVCを出力しない。まずH.264 1080pで確認する。
- AAC-LC 48kHz stereo。5.1chなどは `--ios` でステレオへダウンミックスする。

## 注意

- 入力側の `-ss` とフィルタの `trim` を併用すると二重に切れる。スクリプトは入力側シークを使わない。
- `trim` の `end` は排他。境界フレームは重複しない。
- `concat` は全セグメントの解像度・fps・SAR・音声形式が一致している必要がある。スクリプトは分割前に正規化する。
- `--telop-window` は出力タイムラインの秒で指定する。入力タイムラインの秒ではない。
- テロップは焼き込み。後から位置や文言だけを変更することはできない。素材と設定を残す。
- 日本語が豆腐になる場合は `--font` を指定する。`fc-query -f '%{lang}\n' font.ttf | tr '|' '\n' | grep -x ja` で日本語対応を確認できる。
- VFR入力は `fps` でCFR化する。音声のみ・映像なしの入力は対象外。
- 出力が奇数解像度の場合は、エンコード可能なよう2の倍数へ丸める（1px切れる）。
- 区間が多いほどフィルタgraphの `split` と `concat` が増え、メモリとエンコード時間が増える。区間が非常に多い場合は、尺ごとの分割と結合を分ける、より短い尺で試すなどで切り分ける。

## references

- `references/recipes.md`: 手でフィルタを組む場合の型、テロップ位置・フェード・表示区間の式
- `references/ios.md`: iOS互換の仕様、H.264レベル表、faststartと実機確認
- `references/verify.md`: `--verify` の判定項目・許容誤差・失敗時の扱い
