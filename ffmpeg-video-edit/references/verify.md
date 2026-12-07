# 出力検証（`--verify`）

`--verify` はエンコード後の出力を `ffprobe` で読み直し、期待値と突き合わせる。1項目1行で `verify: ok` / `verify: FAIL` / `verify: skip` を出し、最後に件数を表示する。1つでもFAILがあれば終了コード1を返す。

## 判定項目

| 項目 | 期待値 | 判定方法 |
| --- | --- | --- |
| 尺 | 区間ごとの `尺 / 倍率` の和 | 許容誤差 `max(0.25s, 3/fps)` |
| 映像コーデック | `h264` | 完全一致 |
| ピクセル形式 | `yuv420p` | 完全一致 |
| 解像度 | 入力（`--ios` では上限内） | 偶数であること。`--ios` では 1920x1080 / 1080x1920 以下 |
| フレームレート | 入力または `--fps` | 差 0.02fps 以内 |
| フレーム数 | `期待尺 x fps` | 差 2フレーム以内。コンテナが報告しない場合は `skip` |
| 音声コーデック | `aac`（音声なし入力なら音声トラックなし） | 完全一致 |
| 音声形式 | 48kHz 2ch（`--ios` のみ） | 完全一致 |
| プロファイル | `High`（`--ios` のみ） | 大小文字を無視して一致 |
| レベル | `41`（`--ios` のみ） | ffprobe の `level` が `41` |
| 解像度上限 | `--ios` の上限内 | 上記と同じ |
| fps上限 | 30fps以下（`--ios` のみ） | 0.02fps の余裕を見る |
| faststart | `.mp4` / `.mov` のとき `moov` が先頭付近 | `moov` のバイト位置が 65536 未満 |

## 許容誤差の考え方

- **尺**: MP4 + AAC はエンコーダのprimingで数十ms長く出ることがある。`format=duration` は音声込みの値なので、映像だけを見たい場合は `stream=duration` を使う。0.25sを超えるずれは、`trim` の境界・速度区間の指定・VFR入力のいずれかを疑う。
- **フレーム数**: 速度区間の `setpts` 後は端数フレームが出る。±2フレームは丸めの範囲として許容する。それを超えるなら `fps` フィルタの位置か `concat` の対応を確認する。
- **faststart**: `-movflags +faststart` はエンコード後に `moov` を移動する。数十バイト〜数KiBの位置なら成功。末尾にあるとダウンロード完了まで再生が始まらない。

## 失敗時の切り分け

| 症状 | 見るところ |
| --- | --- |
| 尺が長い | 音声のpriming、末尾区間の `trim=start` に `end` が付いていないか |
| 尺が短い | VFR入力、`fps` 再サンプリングの欠落、`concat` のセグメント数 |
| フレームレートが違う | `--fps` の解釈（`30000/1001` のような分数か）、`--ios` の30fps上限 |
| levelが41でない | `--ios` のダウンスケール条件、入力解像度が上限内か |
| 音声が48kHzでない | `--ios` の `-ar` / `-ac`、音声なし入力でないか |
| faststartがFAIL | 出力拡張子が `.mp4` / `.mov` か、`-movflags` が付いているか |

## 自動検証で足りない部分

- **テロップの見た目**（位置、はみ出し、文字化け、フェードの滑らかさ）は検証しない。速度区間の中点付近でフレームを抜いて目視する。
- **音の聴感**（速度変更後のピッチ、`atempo` の継ぎ目）は検証しない。必要なら区間の前後を聴く。
- **実機再生**は検証しない。`--ios` の項目が通っても、配布先の端末で1回は再生する。

## 手動で同じことを確かめる

```bash
ffprobe -v error -select_streams v:0 \
  -show_entries stream=codec_name,profile,level,pix_fmt,width,height,r_frame_rate,nb_frames,duration \
  -show_entries format=duration -of default=noprint_wrappers=1 out.mp4

grep -abo moov out.mp4 | head -1
```

`--verify` はこの2つをまとめて実行し、期待値と比較しているだけである。判定基準を変えたいときは `scripts/video-edit.sh` の `verify_output` を編集する。
