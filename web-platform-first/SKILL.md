---
name: web-platform-first
description: HTML/CSS/JavaScriptを書く・レビューするときに、AIが出しがちな古い書き方や冗長なコードを避け、対応ブラウザーに合わせた標準機能で短く書くための手順。rgba()のカンマ記法、ネストしないCSS、max-width/min-widthのメディアクエリー、JSで自作したスクロール連動やモーダル、div製のダイアログ、不要なaria-*属性やrole、主要ブラウザーが対応済みのAPIへのフォールバック分岐、0.31sのような意味のない細かい数値を対象にする。フロントエンドのコードを生成するとき、ページやコンポーネントを実装するとき、アクセシビリティ対応を頼まれたときは必ず使う。
---

# モダンで短いフロントエンドのコード

AIは過去のコードを大量に学習しているので、新しい構文の知識が足りず、時代に合わない書き方や、もう要らない互換性のための分岐を出しやすい。HTMLやCSSだけで書けるものをJavaScriptで自作し、ARIAを付けすぎる傾向もある。生成されるコードが多いほどレビューする人の負担が増えるので、意味のないコードを書かないことは品質そのものと考える。

## 0. 対象ブラウザーを先に決める

「新しい機能を使う」ことと「古いブラウザー向けの分岐を消す」ことは、どちらも対象ブラウザーが決まって初めて正しく判断できる。コードを書く前に確認する。

1. 依頼文や会話で対象が示されていればそれに従う（「社内PCは最新の Chrome と Edge だけ」など）。なければ、リポジトリの browserslist（package.json や .browserslistrc）、README、既存のポリフィル、ビルド設定を見る
2. 見つからなければ「Baseline Widely available（主要ブラウザーで30か月以上使えている機能）」を基準にし、その前提をユーザーに伝える
3. 機能ごとの対応状況は記憶に頼らず、MDNのBaseline表示、webstatus.dev、caniuse で確かめる。references/baseline-snapshot.md に2026年12月にMDNで確かめた目安がある

AIの記憶にある対応状況は、学習した時点で止まっている。例えばスクロール駆動アニメーションは2026年10月に主要ブラウザーすべてで使えるようになったが、「Firefoxは未対応」と覚えたまま、JSで自作してしまうことがある。「未対応だからJSで書く」と決める前に、必ず今の対応状況を確かめる。

対象に入っていない新しい機能は、使わないか、効かなくても困らない形（段階的強化）で使う。

## CSS

- 色は空白区切りで書く：`rgb(0 0 0 / 50%)`。`rgba()` は `rgb()` の別名で、カンマ区切りは古い書き方
- 同じセレクターを繰り返さず、ネストで書く

  ```css
  .card {
    color: var(--ink);
    &:hover {
      color: var(--accent);
    }
  }
  ```

- メディアクエリーはレンジ構文で書く。`max-width: 600px` と `min-width: 601px` の組み合わせでは、600pxと601pxの間の幅（拡大表示などで生じる小数の幅）でどちらも効かない

  ```css
  @media (width <= 600px) { /* … */ }
  @media (width > 600px) { /* … */ }
  ```

- スクロールに連動する表示（読み進めた量を示すバーなど）は、JSでスクロール位置を計算せず、CSSのスクロール駆動アニメーションで書く。2026年10月に Baseline（Newly available）になったばかりなので、Widely available を基準にする場合は、古いブラウザーで効かなくても内容は読めるように作る（バーが出ないだけ、など）。JSで同じ動きを補う必要はない

  ```css
  .progress {
    transform-origin: left;
    animation: grow linear both;
    animation-timeline: scroll();
  }
  @keyframes grow {
    from { transform: scaleX(0); }
    to { transform: scaleX(1); }
  }
  ```

- 要素が画面に入ってきたときに表示するアニメーション（フェードインなど）は、どう動いてほしいかで書き方を分ける。どちらの場合も、スクロールイベントで要素の位置を計算しない
  - **スクロールした量に合わせて少しずつ変わってよい場合**（ゆっくりスクロールすればゆっくり現れ、上に戻ると薄くなる）は、`animation-timeline: view()` で書く。JSは要らない

    ```css
    .row {
      animation: fade-in linear both;
      animation-timeline: view();
      animation-range: entry;
    }
    @keyframes fade-in {
      from { opacity: 0; }
    }
    ```

  - **画面に入ったときに一度だけ、決まった時間をかけて再生したい場合**は、`IntersectionObserver`（Widely available）で、入った要素にクラスを付ける。動きそのものはCSSの transition で書く。`view()` はスクロール量に連動する仕組みなので、この動きの代わりにはならない。無理に置き換えない

    ```js
    const observer = new IntersectionObserver((entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        entry.target.classList.add("is-visible");
        observer.unobserve(entry.target);
      }
    });
    document.querySelectorAll(".row").forEach((row) => observer.observe(row));
    ```

  - 「ふわっと表示」のように、依頼からどちらか分からないときは、どちらにしたかと理由を伝える。一度だけの表示を選んだ場合は、JSが動かない環境でも要素が見えるようにする（JSで隠してから表示するか、`@media (scripting: enabled)` の中で隠す）

- ダイアログやポップオーバーが開くとき・閉じるときのアニメーションは、`@starting-style` と `allow-discrete` の transition で書く。閉じるアニメーションの終わりを `animationend` や `setTimeout` で待ってから `close()` するJSは書かない。対応していないブラウザーでは、アニメーションなしで開閉するだけになる（`overlay` は2026年12月時点で Chromium 系のみだが、閉じる間も最前面に残すための指定なので、効かなくても困らない）

  ```css
  dialog {
    opacity: 0;
    transition: opacity 0.2s, display 0.2s allow-discrete, overlay 0.2s allow-discrete;
    &[open] {
      opacity: 1;
      @starting-style {
        opacity: 0;
      }
    }
  }
  ```

- 数値はきりのいい値にする。`transition: 0.31s`、`scale(1.078)` のような値は、こだわったように見えて体感の差がない。`0.3s`、`scale(1.1)` のように読みやすい値にし、繰り返し使う値はカスタムプロパティにまとめる。`cubic-bezier()` のように精度が必要な値は例外
- 動きを付けたら、`prefers-reduced-motion` で動きを控えめにする

## HTML

ネイティブの要素を優先する。HTMLの標準機能には、キーボード操作、フォーカスの管理、読み上げが最初から入っている。自作すると、そのすべてを自分で実装してテストしなければならない。

- モーダルは `<dialog>` で作る。開閉は `command` / `commandfor` 属性を使えばJSなしで書ける

  ```html
  <button command="show-modal" commandfor="confirm-dialog">設定を確認</button>
  <dialog id="confirm-dialog" closedby="any">
    <h2>設定の確認</h2>
    <p>文字の大きさは「標準」です。</p>
    <button command="close" commandfor="confirm-dialog">とじる</button>
  </dialog>
  ```

  `command` / `commandfor` は Baseline 2025（Newly available）。対象が最新版のブラウザーだけなら、このようにJSなしで書く。Widely available を基準にする場合も、`div` で自作せず、`<dialog>` を `showModal()` / `close()` で開閉する（数行のJSで済む）。`closedby`（外側クリックで閉じる）は2026年12月時点で Safari の正式版が未対応なので、効かなくても困らない飾りとして付ける。Escキーで閉じる動きは `<dialog>` にもともとある
- モーダルでないポップアップ（メニュー、ツールチップ）は `popover` 属性と `popovertarget` で作る。外側のクリックやEscキーで閉じる処理、ボタンの開閉状態（`aria-expanded`）の読み上げ、フォーカスの戻し先はブラウザーが受け持つので、JSで書かない。ボタンの近くに出す位置もJS（`getBoundingClientRect()` など）で計算せず、CSSのアンカー位置指定（Baseline 2026）で決める。画面の端で切れるときに反対側へ出す切り替えも、JSではなく `position-try-fallbacks`（`flip-block` など）で書く

  ```html
  <button class="account-button" popovertarget="account-menu">アカウント</button>
  <div id="account-menu" class="account-menu" popover>
    <a href="/settings">設定</a>
    <button command="show-modal" commandfor="logout-dialog">ログアウト</button>
  </div>
  ```

  ```css
  .account-button {
    anchor-name: --account-button;
  }
  .account-menu {
    position-anchor: --account-button;
    inset: auto;
    top: anchor(bottom);
    right: anchor(right);
    margin: 4px 0 0;
  }
  ```

  `popover` は Baseline 2025、アンカー位置指定は Baseline 2026（どちらも Newly available）。Widely available を基準にする場合は、対象ブラウザーで使えるかを手順0で確かめてから使う

  この例のように、ポップオーバーの中のボタンからダイアログを開くと、ダイアログを閉じたときにフォーカスを戻す先（そのボタン）がメニューごと隠れていて、フォーカスがページの先頭に落ちる。この場合だけは、`close` イベントで、ポップオーバーを開いたボタンにフォーカスを戻すJSを書く

  ```js
  const accountButton = document.querySelector(".account-button");
  document.getElementById("logout-dialog").addEventListener("close", () => accountButton.focus());
  ```
- 開閉する区画は `<details>` と `<summary>` で作る
- ラジオボタンやチェックボックスのまとまりは `<fieldset>` と `<legend>` で囲む
- クリックできるものは、画面内の操作なら `<button>`、ページの移動なら `<a href>` にする。`<div onclick>` にしない

## ARIAは最小限にする

W3Cは「間違ったARIAを使うくらいなら、使わないほうがよい（No ARIA is better than Bad ARIA）」としている。指定を誤ると、スクリーンリーダーで正しく読み上げられなくなる。

- ネイティブの要素で表せるなら、ARIAを付けない
- ネイティブの要素に同じ役割を重ねない：`<nav role="navigation">`、`<button role="button">`、`<main role="main">`
- ランドマークの `aria-label` に役割の名前を入れない。`<nav aria-label="Main Navigation">` は「Main Navigation navigation」と二重に読まれる。ページに `<nav>` が1つしかないなら、ラベル自体が要らない
- グループの説明を、各入力に `aria-describedby` で結び付けない。`<fieldset>` と `<legend>`、または近くのテキストで足りる
- ARIAが必要なのは、ネイティブで表せない状態や関係を伝えるとき。例：`popovertarget` や `<details>` を使わずに作った開閉ボタンの `aria-expanded`、今いるページを示す `aria-current="page"`、内容が変わる通知の `aria-live`

## JavaScript

- 対象ブラウザーがすべて対応している機能に、存在チェックや代わりの処理を書かない

  ```js
  // 不要
  if ("ResizeObserver" in window) {
    new ResizeObserver(onResize).observe(list);
  } else {
    window.addEventListener("resize", onResize);
  }
  const ok = typeof CSS !== "undefined" && typeof CSS.supports === "function"
    && CSS.supports("animation-timeline", "scroll()");

  // これで足りる
  new ResizeObserver(onResize).observe(list);
  const ok = CSS.supports("animation-timeline", "scroll()");
  ```

  チェックするのは、対象ブラウザーで本当に使えない可能性がある機能（上の例ならスクロール駆動アニメーション）だけ
- ライブラリが内部で代わりの処理を持っているなら、自分で分岐しない。例えば three.js の `WebGPURenderer` は、WebGPUが使えない環境では内部でWebGL 2に切り替わるので、`"gpu" in navigator` で `WebGLRenderer` と分岐する必要はない。ライブラリのドキュメントで確かめる
- HTMLやCSSで書けることをJSで書かない：スクロール連動、スムーズスクロール（`scroll-behavior`）、モーダル、開閉、ポップアップ（外側のクリックやEscキーで閉じる処理を含む）、ポップアップの位置の計算

## 書いたあとに確かめる

- キーボードだけで操作する：Tabキーで順にたどれるか、フォーカスが見えるか、モーダルはEscキーで閉じて元のボタンにフォーカスが戻るか（メニューの中から開いたモーダルは、メニューのボタンに戻るか）
- 可能ならスクリーンリーダーで読み上げを聞く。得意でない分野でも、AIが書いたコードが期待どおりに動くかは自分で確かめる
- 消しても動作が変わらないコード（使われない分岐、要らない属性、コードを言い直すだけのコメント）が残っていないか

Chromeチームが公開している Modern Web Guidance のスキルを入れている場合は、新しいAPIの詳細はそちらも参照する。日本語の文字組みは web-ja-typography のスキルがあればそれに従う。
