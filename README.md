# skill-stash

必要なときに参照・引用して使うスキルの保管場所です。その場の思い付きでカジュアルに追加しており、精度検証は未実施のため、グローバルスキルとしての導入は非推奨です。

`ipa-alert-2026-10-check` は緊急点検向けです。利用前に読み取り専用資格情報、AIへの情報入力許可、独立した緊急連絡経路・担当者を準備してください。本番投入前に実際に使用するLLM/ツールで、ログ・外部ページからのプロンプトインジェクション耐性、読み取り専用権限の強制、通知経路を検証する必要があります（未検証）。

## スキル一覧

カテゴリは目安です。境界が曖昧なスキルは、実際に使う場面に近い方へ置いています。カテゴリ内は名前順です。

| スキル名 | 概要 |
| --- | --- |
| **AIエージェント / LLMシステム** | エージェントの設計・診断・実行基盤 |
| [agent-topology-design](agent-topology-design/SKILL.md) | 複雑な作業をTask・依存関係・検証条件へ分解し、必要最小限の実行トポロジーを設計する |
| [agent-ui-streaming](agent-ui-streaming/SKILL.md) | AIエージェントUIのリアルタイム通信をSSE基準で設計・実装する |
| [harness-diet](harness-diet/SKILL.md) | フロンティアモデル向けハーネスの過剰指示・常時ロード・停止条件を診断し、最小改善案を出す |
| [herdr-pi-pane](herdr-pi-pane/SKILL.md) | pi経由で指定されたプロバイダー・モデル・thinkingレベルでpiをHerdrに起動する |
| [issue-pr-orchestrator](issue-pr-orchestrator/SKILL.md) | Issue実装からPRレビュー完了までを委譲・管理する |
| [retrieval-design](retrieval-design/SKILL.md) | RAGありきにせず、質問とデータの性質から知識取得方式を壁打ち・設計する |
| **開発 / 設計・品質** | 言語・フロントエンド・API・設計判断 |
| [adr](adr/SKILL.md) | 重要な技術判断を短いADRとして残し、必要に応じてAGENTS.mdから参照させる |
| [game-feel](game-feel/SKILL.md) | ゲームの操作感・打撃感・爽快感を改善する演出16種を選定・実装・検証する |
| [go-modern-idioms](go-modern-idioms/SKILL.md) | 対象Goバージョンに合わせてmodern idiomを選び、挙動を保った最小変更として適用する |
| [http-api-design](http-api-design/SKILL.md) | HTTP/Web APIをRFC・IETF仕様基準で設計・レビューする |
| [kiss-review](kiss-review/SKILL.md) | 社内・個人開発の開発中プロジェクトをKISSの観点でレビューし、不要な互換・移行・残骸・過剰実装を抑える |
| [pyxel-cube](pyxel-cube/SKILL.md) | Pyxel CubeのNodeツリー・3D描画・GLB・物理演算でレトロ3Dゲームを実装・検証する |
| [react-effect-discipline](react-effect-discipline/SKILL.md) | useEffectを外部システムとの同期に限定し、適切な代替・依存関係・cleanupを判断する |
| [refactoring-review](refactoring-review/SKILL.md) | 挙動を維持しながら重複・責務・過剰設計・不要な互換・コメントとDocコメントの不整合を整理する |
| [scroll-motion](scroll-motion/SKILL.md) | スクロール演出24種をCSS優先で選定・実装し、静的ショールームとCSS/Tailwindのサンプルから適用する |
| [tree-shakable-modules](tree-shakable-modules/SKILL.md) | JS/TSのmodule boundaryをtree-shakingしやすく設計し、bundle削減を実測で検証する |
| [web-art-direction](web-art-direction/SKILL.md) | AIにありがちな定番デザインへ流れず、サイトの内容とブランドから色・装飾・情報量を決める |
| [web-dads](web-dads/SKILL.md) | デジタル庁デザインシステムのトークン・コンポーネント・公式アイコンを使い、行政系の画面をアクセシビリティ要件込みで再現する |
| [web-ja-typography](web-ja-typography/SKILL.md) | 日本語WebページのCSS（lang・字間・行間・改行・フォント順・約物・縦書き）を和文組版基準で書く・直す |
| [web-platform-first](web-platform-first/SKILL.md) | 対象ブラウザーとBaselineを基準に、標準HTML/CSS/JSと最小限のARIAでモダンかつ簡潔に書く |
| [web-slop-review](web-slop-review/SKILL.md) | AIが生成したWebサイト・フロントエンドに残る「AI臭さ」（AIスロップ）を機械検出と目視チェックで点検する |
| [web-toolchain](web-toolchain/SKILL.md) | TypeScriptフロントエンドの開発基盤を調査し、必要な品質・安全性・再現性を最小変更で整える |
| [web-ui-design](web-ui-design/SKILL.md) | Web UIの参考調査・視覚設計・実画面レビュー・最終調整を変更規模に応じて行う |
| [web-ui-guardrails](web-ui-guardrails/SKILL.md) | LLMが生成・変更するUIの設計判断を実行可能な制約へ落とし込み、UI driftを防ぐ |
| **基盤 / インフラ** | Docker・IaC・ローカル検証 |
| [docker-checkup](docker-checkup/SKILL.md) | Docker環境を計測して原因を特定し、build・runtime・storage・security・hostの必要な改善だけを安全に適用する |
| [terraform-aws-floci](terraform-aws-floci/SKILL.md) | Docker + FlociでAWS向けTerraform IaCを実AWSなしに段階的に設計・検証する |
| **セキュリティ / インシデント対応** | 不正アクセスや脆弱性の調査・点検 |
| [ipa-alert-2026-10-check](ipa-alert-2026-10-check/SKILL.md) | IPAの2026年10月9日注意喚起に基づき、外部公開資産・SaaS・ログ・アカウント・パッチ・保有データを緊急点検する |
| **AI活用 / 業務変革** | AI導入・業務設計・意思決定 |
| [ai-business-discovery](ai-business-discovery/SKILL.md) | 業界と自社の強みからAI事業化領域を探索する |
| [ai-coe-design](ai-coe-design/SKILL.md) | 社内AI推進チームを事業成果に直結する形で設計する |
| [ai-maturity-check](ai-maturity-check/SKILL.md) | 仕事内容とAI活用状況からAI活用レベルを診断する |
| [ai-workflow-redesign](ai-workflow-redesign/SKILL.md) | 業務フローをAI前提で再設計する |
| [daily-agenda-prep](daily-agenda-prep/SKILL.md) | 予定一覧から1日の生産性と仕事の質を最大化する |
| [decision-playbook](decision-playbook/SKILL.md) | 経営者の判断基準を整理し意思決定の補助線を作る |
| [meeting-to-actions](meeting-to-actions/SKILL.md) | 会議ログを次のアクションに使える形へ整理する |
| **表現 / 可視化** | 文章品質・図解 |
| [animated-explainer](animated-explainer/SKILL.md) | 題材を図とキャプションが連動する縦型9:16のHTML説明アニメにし、シーンの意味に合う演出とキーボード操作を付ける |
| [ffmpeg-speedup-telop](ffmpeg-speedup-telop/SKILL.md) | 動画の指定区間を倍速化してテロップを焼き込み、iOS向けのH.264/AAC MP4へ正規化し、出力を自動検証する |
| [ja-proofread-router](ja-proofread-router/SKILL.md) | 日本語の校正・推敲依頼を、目的に応じて外部の nihongo・yomiyasu・natural-japanese に振り分ける（各スキル本体の導入が必要） |
| [ja-writing](ja-writing/SKILL.md) | 日本語文書を意味と書き手の特徴を保ちながら、校正・自然化・執筆・構造推敲し、読解負荷と情報密度を改善する |
| [slide-storytelling](slide-storytelling/SKILL.md) | 12種類の構成手法からスライドの論理構造・メッセージ・ストーリーボードを出力形式に依存せず設計・レビューする |
| [visual-format-picker](visual-format-picker/SKILL.md) | 理解したい対象から最適な可視化形式を選び、ASCII・Mermaid・HTML・画像生成へ振り分ける |
| [web-ja-copy](web-ja-copy/SKILL.md) | Webサイトの日本語見出し・キャッチコピー・リード文・ボタン文言を、ポエム調やページ間重複を避けて事実から書く |

## 評価レポート

- [react-state-review の適用比較](reports/react-state-review-evaluation.md): スキルあり・なしの単一比較と、採用を保留した理由。
