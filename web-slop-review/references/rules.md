# 検出規則の一覧

`scripts/scan_slop.py` が検出する規則。どれも正規表現ベースの「候補」の検出なので、誤検出しやすい場面を確かめてから報告する。

重要度の目安：
- **error**：ほぼ確実に直すべきもの
- **warn**：多くの場合に直すべきもの
- **info**：文脈によっては問題ないもの。確かめてから報告する

## デザイン

| ID | 重要度 | 検出するもの | 誤検出しやすい場面 |
|---|---|---|---|
| DSN001 | warn | 同じルールに2px以上の `border-left` / `border-right`（inline-start/end）と `border-radius`。Tailwind の `border-l-4` と `rounded-*` の組み合わせ | 別のルールで角丸を付けている場合は検出できない（見逃す） |
| DSN002 | warn | グラデーションに紫系の色（色相248〜300度、彩度35%以上）を含む。Tailwind の `bg-gradient-*` と `from/via/to-(purple\|violet\|indigo\|fuchsia)` | ブランド色が紫のサイト。その場合も、グラデーションにする理由があるかは確かめる |
| DSN003 | info | `backdrop-filter: blur()` と半透明の背景色が同じルールにある。Tailwind の `backdrop-blur` と `bg-*/NN` | 写真や映像の上に重ねるヘッダーなど、透かす意味がある場合 |
| DSN004 | warn / info | 見出し、ボタン、ラベル、リンク、リスト、ナビゲーションの中の絵文字（warn）。絵文字だけの文字列リテラル（アイコン代わり、warn）。本文中の絵文字が3か所以上（info） | チャットや投稿など、絵文字そのものがコンテンツの場合 |

## 文章

| ID | 重要度 | 検出するもの | 誤検出しやすい場面 |
|---|---|---|---|
| TXT001 | warn | 見出し、または30字以下の短いテキストで「〜を、〜。」の形のもの | 「お申し込みを、受け付けています。」のような普通の文。見出しかどうかで判断する |
| TXT002 | info | 24字以下で句点で終わる見出し | 文として完結した短い見出しが内容を表している場合（「予約は前日まで。」など） |
| TXT003 | info | 別ファイルの間で、15字以上の文が類似度0.7以上 | 法的な表記や注意書きのように、同じ文を複数のページに置く必要があるもの。header/footer/nav の中は除外している |

## 文字組み

| ID | 重要度 | 検出するもの | 誤検出しやすい場面 |
|---|---|---|---|
| TYP001 | error | 日本語が20字以上あるページで、`<html>` に lang がない、または ja 以外 | 多言語サイトで、日本語が引用など一部だけの場合 |
| TYP002 | warn | 日本語のサイト（または判断できない場合）で、0.1em以上または2px以上の letter-spacing。Tailwind の `tracking-widest` / `tracking-[...]` | 英字だけのラベルやロゴに当てている場合は問題ない |
| TYP003 | info | 日本語のページにある、大文字の英単語2語以上のテキスト（A TIMELAPSE COLLECTION など） | ブランド名や固有名詞 |

## CSS

| ID | 重要度 | 検出するもの | 誤検出しやすい場面 |
|---|---|---|---|
| CSS001 | info | `rgba(0, 0, 0, 0.5)` のようなカンマ区切りの色指定 | 古いブラウザーへの対応が必要な場合（ただし空白区切りはかなり前から使える） |
| CSS002 | info | `@media` / `@container` / `matchMedia` の `min-width` / `max-width` | 対象ブラウザーが古い場合 |
| CSS003 | warn | 同じファイルに `max-width: Npx` と `min-width: (N+1)px` がある | ほぼない |
| CSS004 | info | ネストを使っていないファイルで、`.card` と `.card:hover` のように同じセレクターを繰り返しているものが2か所以上 | ネスト非対応の環境を対象にしている場合 |
| CSS005 | info | transition / animation の秒数が25ms刻みでない（0.31s など）、ms指定が10ms刻みでない。scale / rotate / translate の小数3桁以上 | 動きを細かく調整した意図がある場合 |

## HTML・ARIA

| ID | 重要度 | 検出するもの | 誤検出しやすい場面 |
|---|---|---|---|
| HTM001 | warn | `div` / `section` / `aside` / `span` に `role="dialog"` や `aria-modal` | ほぼない |
| HTM002 | warn / info | `<nav role="navigation">` のような、要素がもともと持つ role の重複。`ul` / `ol` の `role="list"` は info | `list-style: none` のリストの意味を Safari で保つための `role="list"` |
| HTM003 | warn / info | ランドマークの aria-label に役割名が入っている（warn）。ファイル内に1つしかない nav に aria-label（info） | コンポーネント単位のファイルでは、ページ全体の nav の数が分からない |
| HTM004 | info | ラジオボタンやチェックボックスがあるファイルの `role="group"` | 見た目の都合で fieldset を使えない場合 |
| HTM005 | info | 同じ id を2か所以上の `aria-describedby` で参照 | エラーメッセージのように、本当に複数の入力に共通の説明 |
| HTM006 | warn | `div` / `span` / `li` / `td` / `img` / `p` に onclick | ほぼない |

## JavaScript

| ID | 重要度 | 検出するもの | 誤検出しやすい場面 |
|---|---|---|---|
| JS001 | warn | `typeof CSS !== "undefined"`、`"ResizeObserver" in window` など、主要ブラウザーが対応済みのAPIの存在チェック。`attachEvent` | サーバーサイドレンダリングで `window` がない環境のための判定（その場合は `typeof window` で判定するほうが意図が明確） |
| JS002 | info | `"gpu" in navigator` と `WebGLRenderer` が同じファイルにある | three.js 以外のライブラリで、自動切り替えがない場合 |
| JS003 | info | scroll イベントとスクロール位置と style の書き換えが同じファイルにある | スクロール駆動アニメーションで表せない処理（無限スクロールなど） |
| JS004 | info | `style.display` の表示・非表示の切り替えと `.focus()` が同じファイルにあり、`<dialog>` を使っていない | モーダル以外の表示切り替え |

## 検出しないもの

次は機械では判断できないので、SKILL.md の目視チェックリストで確かめる。

- 同じ情報の繰り返し、行動につながらない数値、読めば分かる補足文
- 内容と関係なく選ばれた配色（紫以外の定番：ベージュに赤茶の明朝体、紺に金色など）
- ポエム調かどうかの最終判断、具体性の不足
- 見出しが語の途中で改行されるか（画面幅による）
- キーボード操作とスクリーンリーダーでの読み上げ
