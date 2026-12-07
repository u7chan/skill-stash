# 対応状況の目安（2026年12月にMDNで確認）

このスキルでよく出てくる機能の対応状況。2026年12月7日に MDN の Baseline 表示と互換性データで確かめた。**時間がたつと古くなるので、使う前に MDN の Baseline 表示、webstatus.dev、caniuse で確かめること。**

Baseline の年は「主要ブラウザー（Chrome、Edge、Firefox、Safari）すべての最新版で使えるようになった年（Newly available）」を表す。そこから30か月たつと「Widely available」になる。Limited availability は、主要ブラウザーのどれかが未対応のもの。

## CSS

| 機能 | 対応状況 |
|---|---|
| `rgb()` / `hsl()` の空白区切りと `/` での透明度 | Widely available |
| CSSのネスト | Baseline 2023（Widely available） |
| メディアクエリーのレンジ構文（`width <= 600px`） | Baseline 2023（Widely available） |
| コンテナークエリー | Baseline 2023（Widely available） |
| `:has()` | Baseline 2023（Widely available） |
| `color-mix()` | Baseline 2023（Widely available） |
| `text-wrap: balance` | Widely available |
| `text-wrap: pretty` | Limited（Firefox が未対応） |
| `@starting-style` | Baseline 2024（2024年8月、Newly available） |
| `transition-behavior: allow-discrete` | Limited（MDN の表示。主要3エンジンとも実装はあるが、一部が未対応） |
| `overlay`（閉じるアニメーション中も最前面に残す） | Limited（Chromium系のみ） |
| スクロール駆動アニメーション（`animation-timeline`、`scroll()`、`view()`、`animation-range`、`view-timeline`） | Baseline 2026（2026年10月、Newly available） |
| アンカー位置指定（`anchor-name`、`anchor()`、`position-area`、`position-try-fallbacks`） | Baseline 2026（2026年1月、Newly available） |
| アンカー位置指定の `position-anchor` | Baseline 2026（2026年9月、Newly available） |
| `@media (scripting)` | Widely available |
| `word-break: auto-phrase` | Limited（Chromium系のみ。Safari は開発版のみ） |
| `text-spacing-trim` | Limited（Chromium系のみ） |
| `text-autospace` | Baseline 2025（2025年11月、Newly available） |

## HTML

| 機能 | 対応状況 |
|---|---|
| `<dialog>` と `showModal()` | Baseline 2022（Widely available） |
| `popover` 属性と `popovertarget` | Baseline 2025（2025年1月、Newly available） |
| `command` / `commandfor` 属性（Invoker Commands） | Baseline 2025（2025年12月、Newly available） |
| `<dialog closedby>` | Limited（Chrome 134、Firefox 141 は対応。Safari の正式版は未対応） |
| `interestfor` 属性 | Limited |
| `inert` 属性 | Baseline 2023（Widely available） |

## JavaScript / Web API

| 機能 | 対応状況 |
|---|---|
| `ResizeObserver` / `IntersectionObserver` / `MutationObserver` | Widely available。存在チェックは不要 |
| `CSS.supports()` | Widely available。`typeof CSS` のチェックは不要 |
| `fetch` / `AbortController` / `URLSearchParams` | Widely available |
| `structuredClone()` | Baseline 2022（Widely available） |
| WebGPU | 環境による（未確認）。ライブラリの自動切り替えに任せる |

## 確かめ方

- MDN の各ページ上部の Baseline 表示
- https://webstatus.dev/ （機能名で検索）
- https://caniuse.com/
- プロジェクトの browserslist がある場合は、それを基準にする
