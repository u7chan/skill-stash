#!/usr/bin/env python3
"""AIが作ったウェブサイトのコードに残りがちな癖（AIスロップ）を検出する。

標準ライブラリだけで動く。結果は「候補」なので、該当箇所を開いて確かめること。
規則の一覧と誤検出しやすい場面は ../references/rules.md にある。

使い方:
  python scan_slop.py <ファイルまたはディレクトリ> [...] [--json] [--fail-on {never,info,warn,error}]
"""
from __future__ import annotations

import argparse
import bisect
import colorsys
import difflib
import json
import os
import re
import sys
from dataclasses import asdict, dataclass

CSS_EXTS = {".css", ".scss", ".sass", ".less", ".pcss"}
MARKUP_EXTS = {".html", ".htm", ".vue", ".svelte", ".astro", ".jsx", ".tsx"}
SCRIPT_EXTS = {".js", ".mjs", ".cjs", ".ts", ".mts", ".cts"}
ALL_EXTS = CSS_EXTS | MARKUP_EXTS | SCRIPT_EXTS
SKIP_DIRS = {
    "node_modules", ".git", "dist", "build", "out", ".next", ".nuxt", ".output",
    ".svelte-kit", ".astro", "coverage", "vendor", ".cache", ".turbo", ".vercel",
}
MAX_BYTES = 1_000_000
SEVERITIES = ("info", "warn", "error")
CATEGORY_ORDER = ("デザイン", "文章", "文字組み", "CSS", "HTML・ARIA", "JavaScript")

# 規則ID -> (区分, 見出し, 直し方)
RULES = {
    "DSN001": ("デザイン", "1辺だけの太いボーダーと角丸の組み合わせ",
               "強調は背景色・見出し・配置で示す。1辺のボーダーを使うなら角丸を外す"),
    "DSN002": ("デザイン", "紫系のグラデーション",
               "内容やブランドに由来する色か確かめる。理由がなければ単色の土台とアクセント1色にする"),
    "DSN003": ("デザイン", "半透明とぼかしのカード（グラスモーフィズム）",
               "背景の写真や映像を透かす意味があるときだけ使う"),
    "DSN004": ("デザイン", "UIの絵文字",
               "絵文字を外す。アイコンが必要なら1つのアイコンセットに統一する"),
    "TXT001": ("文章", "「〜を、〜。」構文のコピー",
               "型の言い換えではなく、ページの中身が分かる事実の文にする"),
    "TXT002": ("文章", "句点で終わる短い見出し（ポエム調の候補）",
               "見出しだけで中身が分かるか確かめる。抽象語だけなら具体的な事実に置き換える"),
    "TXT003": ("文章", "ファイル間でよく似た文",
               "同じ話は1か所で詳しく書き、もう一方は短くしてリンクする"),
    "TYP001": ("文字組み", "html の lang が日本語になっていない",
               '<html lang="ja"> にする。lang は改行の規則・フォントの選択・読み上げに影響する'),
    "TYP002": ("文字組み", "広い letter-spacing",
               "和文に当たっているなら本文は0〜0.05em、見出しも0.1em未満から。英字だけのラベルなら問題ない"),
    "TYP003": ("文字組み", "和文サイトの英字ラベル",
               "意味のない英字ラベルは外すか、通常の字間の日本語ラベルにする"),
    "CSS001": ("CSS", "カンマ区切りの古い色指定",
               "rgb(0 0 0 / 50%) のように空白区切りで書く（rgba() は rgb() の別名）"),
    "CSS002": ("CSS", "min-/max- のメディアクエリー",
               "(width <= 600px) / (width > 600px) のようにレンジ構文で書く"),
    "CSS003": ("CSS", "メディアクエリーの境目が1pxずれている",
               "max-width: Npx と min-width: (N+1)px の間の幅ではどちらも効かない。(width <= N) と (width > N) にする"),
    "CSS004": ("CSS", "同じセレクターの繰り返し（ネストを使っていない）",
               "&:hover などのネストでまとめる"),
    "CSS005": ("CSS", "細かすぎる数値",
               "体感に差がなければ 0.3s、scale(1.1) のような読みやすい値にする"),
    "HTM001": ("HTML・ARIA", "div で作ったダイアログ",
               "<dialog> を使う。開閉は command/commandfor 属性か showModal()/close()"),
    "HTM002": ("HTML・ARIA", "ネイティブ要素と同じ role の重複",
               "role を外す。要素自体が同じ役割を持っている"),
    "HTM003": ("HTML・ARIA", "ランドマークの不要な aria-label",
               "ラベルに役割名を入れない（二重に読まれる）。同じ種類のランドマークが1つならラベル自体を外す"),
    "HTM004": ("HTML・ARIA", 'role="group" でまとめた選択肢',
               "<fieldset> と <legend> でまとめる"),
    "HTM005": ("HTML・ARIA", "同じ説明を複数の入力に aria-describedby で結び付けている",
               "グループの説明は <legend> や近くのテキストで足りることが多い"),
    "HTM006": ("HTML・ARIA", "クリックできる div / span",
               "画面内の操作は <button>、ページの移動は <a href> にする"),
    "JS001": ("JavaScript", "主要ブラウザーが対応済みのAPIの存在チェック",
              "対象ブラウザーが対応済みなら分岐を消して直接書く（対象ブラウザーを先に確認する）"),
    "JS002": ("JavaScript", "WebGPU と WebGL の自前の分岐",
              "three.js の WebGPURenderer は WebGPU がなければ WebGL 2 に自動で切り替わる。ライブラリの挙動を確かめて分岐を消す"),
    "JS003": ("JavaScript", "JSで自作したスクロール連動",
              "CSS のスクロール駆動アニメーション（animation-timeline: scroll()）で書けないか確かめる"),
    "JS004": ("JavaScript", "display の切り替えで作ったモーダル",
              "<dialog> と showModal()/close()、または command 属性にする。フォーカス管理と Esc キーが標準で付く"),
}

JA = re.compile(r"[぀-ヿ㐀-䶿一-鿿]")
EMOJI_CLASS = (
    "[\U0001F300-\U0001F5FF\U0001F600-\U0001F64F\U0001F680-\U0001F6FF"
    "\U0001F900-\U0001F9FF\U0001FA70-\U0001FAFF"
    "☀-☄☇-☏☓-♟♰-⛿"
    "✅✨❌❎❓-❕❗➕-➗➡➰➿"
    "⭐⭕⏰-⏳⌚⌛⏩-⏬]"
)
EMOJI = re.compile(EMOJI_CLASS)


@dataclass
class Finding:
    rule: str
    severity: str
    file: str
    line: int
    snippet: str
    note: str = ""


class Src:
    def __init__(self, path: str, raw: str):
        self.path = path
        self.ext = os.path.splitext(path)[1].lower()
        self.raw = raw
        self.text = blank_comments(raw, self.ext)
        self._nl = [i for i, c in enumerate(self.text) if c == "\n"]
        self.raw_lines = raw.split("\n")

    def line(self, idx: int) -> int:
        return bisect.bisect_left(self._nl, idx) + 1

    def snippet(self, idx: int) -> str:
        n = self.line(idx)
        s = self.raw_lines[n - 1].strip() if n - 1 < len(self.raw_lines) else ""
        return s if len(s) <= 120 else s[:117] + "..."

    @property
    def is_css(self) -> bool:
        return self.ext in CSS_EXTS

    @property
    def is_markup(self) -> bool:
        return self.ext in MARKUP_EXTS


def _blank(m: re.Match) -> str:
    return re.sub(r"[^\n]", " ", m.group(0))


def blank_comments(text: str, ext: str) -> str:
    """コメントを同じ長さの空白に置き換える（行番号を保つため）。"""
    text = re.sub(r"/\*.*?\*/", _blank, text, flags=re.S)
    line_comment = r"(?<![:\w\"'\\/(])//[^\n]*"  # URL（https://、url(//…)）は除く
    if ext == ".css":
        return text
    if ext in CSS_EXTS:  # SCSS / Sass / Less / PostCSS は // コメントがある
        return re.sub(line_comment, _blank, text)
    text = re.sub(r"<!--.*?-->", _blank, text, flags=re.S)
    return re.sub(line_comment, _blank, text)


# ---------------------------------------------------------------- 共通の抽出

def strip_code_regions(text: str) -> str:
    return re.sub(r"<(script|style|svg)\b.*?</\1\s*>", _blank, text, flags=re.S | re.I)


def text_nodes(text: str):
    """タグの間のテキストを (位置, 文字列) で返す。コードらしい断片は除く。"""
    out = []
    for m in re.finditer(r">([^<>]+)<", text):
        t = m.group(1)
        if re.search(r";|=>|\s=\s|[{}]", t):
            t2 = re.sub(r"\{[^{}]*\}", " ", t)
            if re.search(r";|=>|\s=\s|[{}]", t2):
                continue
            t = t2
        norm = re.sub(r"\s+", " ", t).strip()
        if norm:
            lead = len(t) - len(t.lstrip())
            out.append((m.start(1) + lead, norm))
    return out


def clean_inner(inner: str) -> str:
    inner = re.sub(r"<br\s*/?>", "", inner, flags=re.I)
    inner = re.sub(r"<[^>]+>", "", inner)
    inner = re.sub(r"\{\s*[\"'`]([^\"'`]*)[\"'`]\s*\}", r"\1", inner)
    inner = re.sub(r"\{[^{}]*\}", "", inner)
    return re.sub(r"\s+", " ", inner).strip()


def first_ja_offset(s: str) -> int:
    m = JA.search(s)
    return m.start() if m else 0


HEADING_RE = re.compile(r"<(h[1-3])\b[^>]*>(.*?)</\1\s*>", re.S | re.I)
CATCH_RE = re.compile(
    r"<(p|div|span|strong)\b[^>]*\bclass(?:Name)?\s*=\s*[\"'][^\"']*"
    r"(?:hero|catch|copy|tagline|headline|title)[^\"']*[\"'][^>]*>(.*?)</\1\s*>",
    re.S | re.I,
)
LITERAL_RE = re.compile(r"([\"'`])((?:(?!\1)[^\\\n$]|\\.)*?)\1")
HEADING_KEY_RE = re.compile(r"(?:title|heading|headline|catch|tagline|copy)\w*[\"']?\s*:\s*$", re.I)


def text_pieces(src: Src):
    """文章の点検に使う断片を (位置, 文字列, 種類) で返す。種類は heading / node / literal。"""
    pieces = []
    if src.is_markup:
        body = strip_code_regions(src.text)
        for rx in (HEADING_RE, CATCH_RE):
            for m in rx.finditer(body):
                t = clean_inner(m.group(2))
                if JA.search(t):
                    pieces.append((m.start(2) + first_ja_offset(m.group(2)), t, "heading"))
        for idx, t in text_nodes(body):
            if JA.search(t):
                pieces.append((idx, t, "node"))
    if not src.is_css:
        for m in LITERAL_RE.finditer(src.text):
            t = m.group(2).strip()
            if not JA.search(t) or "<" in t:
                continue
            before = src.text[max(0, m.start() - 40):m.start()]
            kind = "heading" if HEADING_KEY_RE.search(before) else "literal"
            pieces.append((m.start(2), t, kind))
    return pieces


def class_attrs(text: str):
    rx = re.compile(r"(?:\bclass|\bclassName|:class)\s*=\s*(?:\"([^\"]*)\"|'([^']*)'|\{\s*[\"'`]([^\"'`]*)[\"'`]\s*\})")
    for m in rx.finditer(text):
        val = m.group(1) or m.group(2) or m.group(3) or ""
        toks = [t.split(":")[-1] for t in val.split()]
        yield m.start(), toks


def css_block_regions(src: Src):
    if src.is_css:
        return [(0, src.text)]
    return [(m.start(1), m.group(1)) for m in re.finditer(r"<style\b[^>]*>(.*?)</style\s*>", src.text, re.S | re.I)]


BLOCK_RE = re.compile(r"([^{}]*)\{([^{}]*)\}")


# ---------------------------------------------------------------- 規則: CSS

def check_css_inline(src: Src, add, has_ja):
    t = src.text
    for m in re.finditer(r"\b(?:rgba|hsla|rgb|hsl)\(\s*-?\d[\d.]*%?\s*,", t):
        add("CSS001", "info", m.start())

    mins, maxs = [], []
    for m in re.finditer(r"\(\s*(min|max)-(width|height)\s*:\s*(-?[\d.]+)(px|em|rem)\s*\)", t):
        line_start = t.rfind("\n", 0, m.start()) + 1
        line_end = t.find("\n", m.end())
        line = t[line_start:line_end if line_end != -1 else len(t)]
        if not re.search(r"@media|@container|matchMedia|media\s*=|MediaQuery|\band\s*\(", line):
            continue
        add("CSS002", "info", m.start())
        rec = (float(m.group(3)), m.group(4), m.group(2), m.start())
        (mins if m.group(1) == "min" else maxs).append(rec)
    for v, unit, dim, idx in mins:
        if unit == "px" and any(unit2 == "px" and dim2 == dim and abs(v - (mv + 1)) < 1e-9
                                for mv, unit2, dim2, _ in maxs):
            add("CSS003", "warn", idx, f"max-{dim}: {v - 1:g}px と min-{dim}: {v:g}px")

    for m in re.finditer(r"\b(?:transition|animation)(?:-?[dD]uration|-?[dD]elay)?[\"']?\s*:\s*([^;{}\n]+)", t):
        for n in re.finditer(r"(?<![\w.#-])(\d*\.\d+|\d+)(ms|s)\b", m.group(1)):
            v = float(n.group(1))
            ms = round(v * 1000) if n.group(2) == "s" else v
            odd = (n.group(2) == "s" and ms % 25 != 0) or (n.group(2) == "ms" and ms % 10 != 0)
            if odd:
                add("CSS005", "info", m.start(1) + n.start(), f"{n.group(0)}")
    for m in re.finditer(r"\b(?:scale[XYZ3d]*|rotate[XYZ3d]*|translate[XYZ3d]*)\(([^)]*)\)|\bscale\s*:\s*([^;}\n]+)", t):
        val = m.group(1) if m.group(1) is not None else m.group(2)
        for n in re.finditer(r"-?\d*\.\d{3,}", val):
            add("CSS005", "info", m.start(), n.group(0))

    if has_ja is not False:
        for m in re.finditer(r"letter-?[sS]pacing[\"']?\s*:\s*[\"']?([\d.]+)(em|rem|px)", t):
            v, unit = float(m.group(1)), m.group(2)
            if (unit in ("em", "rem") and v >= 0.1) or (unit == "px" and v >= 2):
                add("TYP002", "warn", m.start(), f"{m.group(1)}{unit}")

    for m in re.finditer(r"(?:repeating-)?(?:linear|radial|conic)-gradient\(", t):
        depth, i = 1, m.end()
        limit = min(len(t), m.end() + 2000)
        while i < limit and depth:
            depth += {"(": 1, ")": -1}.get(t[i], 0)
            i += 1
        if any_purple(t[m.end():i - 1]):
            add("DSN002", "warn", m.start())

    for idx, toks in class_attrs(t):
        has_grad = any(re.match(r"bg-(?:gradient|linear|radial|conic)-", k) for k in toks)
        if has_grad and any(re.match(r"(?:from|via|to)-(?:purple|violet|indigo|fuchsia)-\d{2,3}", k) for k in toks):
            add("DSN002", "warn", idx, "Tailwind")
        side = [int(mm.group(1)) for k in toks if (mm := re.match(r"border-[lrse]-(\d+)$", k))]
        if side and max(side) >= 2 and any(k.startswith("rounded") and k != "rounded-none" for k in toks):
            add("DSN001", "warn", idx, "Tailwind")
        if any(k.startswith("backdrop-blur") for k in toks) and any(re.match(r"bg-[\w-]+/\d+$", k) for k in toks):
            add("DSN003", "info", idx, "Tailwind")
        if has_ja is not False:
            for k in toks:
                mm = re.match(r"tracking-\[([\d.]+)(em|rem|px)\]$", k)
                if k == "tracking-widest" or (mm and ((mm.group(2) != "px" and float(mm.group(1)) >= 0.1)
                                                      or (mm.group(2) == "px" and float(mm.group(1)) >= 2))):
                    add("TYP002", "warn", idx, k)


def check_css_blocks(src: Src, add):
    selectors = {}
    repeats = []
    for off, css in css_block_regions(src):
        uses_nesting = "&" in css
        for m in BLOCK_RE.finditer(css):
            sel = re.sub(r"\s+", " ", m.group(1).split(";")[-1]).strip()
            body, body_idx = m.group(2), off + m.start(2)

            side = re.search(r"border-(?:left|right|inline-start|inline-end)(?:-width)?\s*:\s*([\d.]+)px", body)
            radius = re.search(r"border-radius\s*:\s*(?!0(?:px)?\s*(?:;|$))", body)
            full = re.search(r"(?<![-\w])border\s*:\s*(?!none|0\b)", body)
            if side and float(side.group(1)) >= 2 and radius and not full:
                add("DSN001", "warn", body_idx + side.start())

            blur = re.search(r"backdrop-filter\s*:\s*[^;]*blur\(", body)
            translucent = re.search(r"background(?:-color)?\s*:\s*[^;]*(?:rgba\(|hsla\(|/\s*[\d.]+%?\s*\)|#[0-9a-fA-F]{8}\b)", body)
            if blur and translucent:
                add("DSN003", "info", body_idx + blur.start())

            if uses_nesting or not sel or sel.startswith("@") or "," in sel or sel in ("from", "to") or sel.endswith("%"):
                continue
            selectors.setdefault(sel, off + m.start(1) + len(m.group(1)) - len(m.group(1).lstrip()))
            pm = re.match(r"^(.*?[^:\s])((?::{1,2}[\w-]+(?:\([^)]*\))?)+)$", sel)
            if pm:
                repeats.append((pm.group(1), sel, off + m.start(1) + len(m.group(1)) - len(m.group(1).lstrip())))
    hits = [(base, sel, idx) for base, sel, idx in repeats if base in selectors]
    if len(hits) >= 2:
        base, sel, idx = hits[0]
        add("CSS004", "info", idx, f"{len(hits)}か所（例: {base} と {sel}）")


NAMED_PURPLE = {
    "purple", "violet", "indigo", "fuchsia", "magenta", "orchid", "plum", "blueviolet", "darkviolet",
    "darkorchid", "darkmagenta", "mediumpurple", "mediumorchid", "rebeccapurple", "mediumslateblue",
    "slateblue", "darkslateblue",
}


def _is_purple_hls(h_deg: float, l: float, s: float) -> bool:
    return 248 <= h_deg <= 300 and s >= 0.35 and 0.2 <= l <= 0.85


def any_purple(body: str) -> bool:
    for m in re.finditer(r"#([0-9a-fA-F]{3,8})\b", body):
        h = m.group(1)
        if len(h) in (3, 4):
            r, g, b = (int(c * 2, 16) for c in h[:3])
        elif len(h) in (6, 8):
            r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
        else:
            continue
        hh, ll, ss = colorsys.rgb_to_hls(r / 255, g / 255, b / 255)
        if _is_purple_hls(hh * 360, ll, ss):
            return True
    for m in re.finditer(r"\brgba?\(([^)]*)\)", body):
        nums = re.findall(r"-?[\d.]+%?", m.group(1))[:3]
        if len(nums) == 3:
            vals = [float(n[:-1]) * 2.55 if n.endswith("%") else float(n) for n in nums]
            hh, ll, ss = colorsys.rgb_to_hls(*(min(max(v, 0), 255) / 255 for v in vals))
            if _is_purple_hls(hh * 360, ll, ss):
                return True
    for m in re.finditer(r"\bhsla?\(([^)]*)\)", body):
        nums = re.findall(r"-?[\d.]+", m.group(1))[:3]
        if len(nums) == 3:
            if _is_purple_hls(float(nums[0]) % 360, float(nums[2]) / 100, float(nums[1]) / 100):
                return True
    words = set(re.findall(r"[a-zA-Z]+", body.lower()))
    return bool(words & NAMED_PURPLE)


# ---------------------------------------------------------------- 規則: HTML・ARIA

IMPLICIT_ROLE = {
    "nav": "navigation", "button": "button", "main": "main", "header": "banner", "footer": "contentinfo",
    "aside": "complementary", "form": "form", "article": "article", "dialog": "dialog", "table": "table",
    "ul": "list", "ol": "list", "li": "listitem", "img": "img",
    "h1": "heading", "h2": "heading", "h3": "heading", "h4": "heading", "h5": "heading", "h6": "heading",
}
LANDMARK_WORDS = {
    "nav": r"navigation|\bnav\b|ナビゲーション|ナビ",
    "main": r"\bmain\b|メイン",
    "header": r"header|banner|ヘッダー",
    "footer": r"footer|contentinfo|フッター",
    "aside": r"sidebar|complementary|サイドバー",
    "form": r"\bform\b|フォーム",
}


def check_html(src: Src, add):
    t = src.text
    for m in re.finditer(r"<(?:div|section|aside|span)\b[^>]*\b(?:role\s*=\s*[\"'](?:dialog|alertdialog)[\"']|aria-modal\s*=)", t):
        add("HTM001", "warn", m.start())

    for m in re.finditer(r"<(nav|button|main|header|footer|aside|form|article|dialog|table|ul|ol|li|img|h[1-6]|a)\b([^>]*)>", t, re.I):
        tag, attrs = m.group(1).lower(), m.group(2)
        rm = re.search(r"\brole\s*=\s*[\"']([\w-]+)[\"']", attrs)
        if not rm:
            continue
        role = rm.group(1).lower()
        implicit = IMPLICIT_ROLE.get(tag)
        if tag == "a" and re.search(r"\bhref\s*=", attrs):
            implicit = "link"
        if implicit and role == implicit:
            sev = "info" if tag in ("ul", "ol") else "warn"
            note = "Safari でリストの意味を保つための指定なら意図的なことがある" if sev == "info" else ""
            add("HTM002", sev, m.start(), note)

    nav_count = len(re.findall(r"<nav\b", t, re.I))
    for m in re.finditer(r"<(nav|main|header|footer|aside|form)\b[^>]*\baria-label\s*=\s*[\"']([^\"']*)[\"']", t, re.I):
        tag, label = m.group(1).lower(), m.group(2)
        if re.search(LANDMARK_WORDS[tag], label, re.I):
            add("HTM003", "warn", m.start(), f"「{label}」は役割名と二重に読まれる")
        elif tag == "nav" and nav_count == 1:
            add("HTM003", "info", m.start(), "このファイルの nav は1つだけ")

    if re.search(r"type\s*=\s*[\"'](?:radio|checkbox)[\"']", t):
        for m in re.finditer(r"\brole\s*=\s*[\"']group[\"']", t):
            add("HTM004", "info", m.start())

    ids = {}
    for m in re.finditer(r"aria-describedby\s*=\s*[\"']([^\"']+)[\"']", t):
        for i in m.group(1).split():
            ids.setdefault(i, []).append(m.start())
    for i, locs in ids.items():
        if len(locs) >= 2:
            add("HTM005", "info", locs[0], f"id「{i}」を{len(locs)}か所で参照")

    for m in re.finditer(r"<(?:div|span|li|td|img|p)\b[^>]*\son[Cc]lick\s*=", t):
        add("HTM006", "warn", m.start())

    # lang
    hm = re.search(r"<html\b([^>]*)>", t, re.I)
    if hm:
        visible = re.sub(r"<[^>]+>", " ", strip_code_regions(t))
        if len(JA.findall(visible)) >= 20:
            lm = re.search(r"\blang\s*=\s*[\"']([^\"']*)[\"']", hm.group(1))
            if not lm:
                add("TYP001", "error", hm.start(), "lang 属性がない")
            elif not lm.group(1).lower().startswith("ja"):
                add("TYP001", "error", hm.start(), f'lang="{lm.group(1)}"')


def check_emoji(src: Src, add):
    t = src.text
    seen_lines = set()
    if src.is_markup:
        body = strip_code_regions(t)
        for m in re.finditer(r"<(h[1-6]|button|label|th|summary|a|li|nav)\b[^>]*>(.*?)</\1\s*>", body, re.S | re.I):
            for e in EMOJI.finditer(m.group(2)):
                idx = m.start(2) + e.start()
                ln = src.line(idx)
                if ln not in seen_lines:
                    seen_lines.add(ln)
                    add("DSN004", "warn", idx, f"<{m.group(1).lower()}> の中")
    if not src.is_css:
        rx = re.compile(r"([\"'`])\s*((?:" + EMOJI_CLASS + r"[️‍]?)+)\s*\1")
        for m in rx.finditer(t):
            ln = src.line(m.start())
            if ln not in seen_lines:
                seen_lines.add(ln)
                add("DSN004", "warn", m.start(), "絵文字だけの文字列（アイコン代わりの候補）")
    if src.is_markup:
        rest = [(idx, s) for idx, s in text_nodes(strip_code_regions(t))
                if EMOJI.search(s) and src.line(idx) not in seen_lines]
        if len(rest) >= 3:
            add("DSN004", "info", rest[0][0], f"ほかに本文中の絵文字が{len(rest)}か所")


# ---------------------------------------------------------------- 規則: JavaScript

WIDE_APIS = (
    r"(?:ResizeObserver|IntersectionObserver|MutationObserver|PerformanceObserver|fetch|Promise|"
    r"requestAnimationFrame|cancelAnimationFrame|matchMedia|localStorage|sessionStorage|CustomEvent|"
    r"URL|URLSearchParams|AbortController|structuredClone|queueMicrotask|TextEncoder|TextDecoder|"
    r"BroadcastChannel|Map|Set|WeakMap|Symbol|Proxy|Reflect)"
)
JS001_PATTERNS = [
    re.compile(r"typeof\s+CSS\s*[!=]==?\s*[\"']undefined[\"']"),
    re.compile(r"typeof\s+CSS\.supports\s*[!=]==?\s*[\"']function[\"']"),
    re.compile(r"[\"']" + WIDE_APIS + r"[\"']\s+in\s+(?:window|globalThis|self)\b"),
    re.compile(r"typeof\s+(?:window\.|globalThis\.|self\.)?" + WIDE_APIS + r"\s*[!=]==?\s*[\"'](?:undefined|function)[\"']"),
    re.compile(r"\bif\s*\(\s*!?\s*(?:window|globalThis|self)\." + WIDE_APIS + r"\s*\)"),
    re.compile(r"\battachEvent\s*\("),
    re.compile(r"[\"'](?:classList|addEventListener|querySelector|dataset)[\"']\s+in\s+"),
]


def check_js(src: Src, add):
    t = src.text
    seen = set()
    for rx in JS001_PATTERNS:
        for m in rx.finditer(t):
            ln = src.line(m.start())
            if ln not in seen:
                seen.add(ln)
                add("JS001", "warn", m.start())

    gm = re.search(r"[\"']gpu[\"']\s+in\s+navigator", t)
    if gm and "WebGLRenderer" in t:
        add("JS002", "info", gm.start())

    sm = re.search(r"addEventListener\(\s*[\"']scroll[\"']|\bonscroll\s*=", t)
    if sm and re.search(r"scrollTop|scrollY|pageYOffset", t) and \
            re.search(r"style\.(?:width|height|transform)\s*=|style\.setProperty\(", t):
        add("JS003", "info", sm.start())

    if "showModal" not in t and "<dialog" not in t:
        hide = re.search(r"style\.display\s*=\s*[\"']none[\"']", t)
        show = re.search(r"style\.display\s*=\s*[\"'](?:block|flex|grid)[\"']", t)
        if hide and show and re.search(r"\.focus\(\)", t):
            add("JS004", "info", min(hide.start(), show.start()))


# ---------------------------------------------------------------- 規則: 文章

WO_TOUTEN = re.compile(r"^[^、。]{1,15}を、[^。]{1,20}。?$")
EYEBROW = re.compile(r"^[A-Z][A-Z0-9&/·.,'\-— ]*[A-Z0-9]$")


def check_text(src: Src, add, sentences):
    reported = set()
    for idx, t, kind in text_pieces(src):
        key = (src.line(idx), t)
        if key in reported:
            continue
        short = len(t) <= 30
        if (kind == "heading" or short) and WO_TOUTEN.match(t):
            reported.add(key)
            add("TXT001", "warn", idx, f"「{t}」")
        elif kind == "heading" and len(t) <= 24 and t.endswith("。"):
            reported.add(key)
            add("TXT002", "info", idx, f"「{t}」")

    if src.is_markup:
        body = strip_code_regions(src.text)
        if len(JA.findall(body)) >= 20:
            labels = [(idx, t) for idx, t in text_nodes(body)
                      if EYEBROW.match(t) and " " in t and len(t) >= 8]
            if labels:
                ex = "、".join(t for _, t in labels[:3])
                add("TYP003", "info", labels[0][0], f"{len(labels)}か所（例: {ex}）")

    # 文の重複は header / footer / nav を除いて集める
    pieces = []
    if src.is_markup:
        body = re.sub(r"<(header|footer|nav)\b.*?</\1\s*>", _blank, strip_code_regions(src.text), flags=re.S | re.I)
        pieces += [(idx, t) for idx, t in text_nodes(body) if JA.search(t)]
    if not src.is_css:
        pieces += [(idx, t) for idx, t, kind in text_pieces(src) if kind == "literal"]
    for idx, t in pieces:
        for s in re.split(r"(?<=[。！？!?])", t):
            norm = re.sub(r"[\s、。，．・「」『』（）()!！?？:：]", "", s)
            if len(norm) >= 15 and JA.search(norm):
                sentences.append((src, idx, s.strip(), norm))


def check_duplicates(sentences, add_for):
    count = 0
    per_sentence = {}
    th = 0.7
    n = len(sentences[:3000])
    for i in range(n):
        si = sentences[i]
        for j in range(i + 1, n):
            sj = sentences[j]
            if si[0].path == sj[0].path:
                continue
            a, b = si[3], sj[3]
            if not 0.6 <= len(a) / len(b) <= 1.66:
                continue
            sm = difflib.SequenceMatcher(None, a, b, autojunk=False)
            if sm.real_quick_ratio() < th or sm.quick_ratio() < th or sm.ratio() < th:
                continue
            if per_sentence.get(i, 0) >= 3:
                break
            per_sentence[i] = per_sentence.get(i, 0) + 1
            other = f"{display_path(sj[0].path)}:{sj[0].line(sj[1])}「{sj[2][:40]}」"
            add_for(si[0], "TXT003", "info", si[1], f"「{si[2][:40]}」≒ {other}（類似度 {sm.ratio():.2f}）")
            count += 1
            if count >= 30:
                return


# ---------------------------------------------------------------- 実行

def display_path(p: str) -> str:
    try:
        rel = os.path.relpath(p)
        return rel if not rel.startswith("..") else p
    except ValueError:
        return p


def collect_files(paths):
    files = []
    for p in paths:
        if os.path.isfile(p):
            files.append(p)
            continue
        for root, dirs, names in os.walk(p):
            dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
            for name in names:
                ext = os.path.splitext(name)[1].lower()
                if ext in ALL_EXTS and ".min." not in name:
                    files.append(os.path.join(root, name))
    out = []
    for f in sorted(set(files)):
        try:
            if os.path.getsize(f) <= MAX_BYTES:
                out.append(f)
        except OSError:
            pass
    return out


def scan(paths):
    srcs = []
    for f in collect_files(paths):
        try:
            with open(f, encoding="utf-8", errors="replace") as fh:
                srcs.append(Src(f, fh.read()))
        except OSError:
            continue

    markup = [s for s in srcs if s.is_markup]
    if markup:
        has_ja = any(len(JA.findall(re.sub(r"<[^>]+>", " ", strip_code_regions(s.text)))) >= 20 for s in markup)
    else:
        has_ja = None  # 文章を含むファイルがなく判断できない

    findings = []

    def add_for(src, rule, sev, idx, note=""):
        findings.append(Finding(rule, sev, display_path(src.path), src.line(idx), src.snippet(idx), note))

    sentences = []
    for src in srcs:
        def add(rule, sev, idx, note="", _src=src):
            add_for(_src, rule, sev, idx, note)
        check_css_inline(src, add, has_ja)
        check_css_blocks(src, add)
        if not src.is_css:
            check_html(src, add)
            check_js(src, add)
            check_emoji(src, add)
            check_text(src, add, sentences)
    check_duplicates(sentences, add_for)
    return srcs, findings


def render_markdown(n_files, findings, max_per_group=5):
    counts = {s: sum(1 for f in findings if f.severity == s) for s in SEVERITIES}
    out = ["# AIスロップ検出結果", "",
           f"対象: {n_files} ファイル　検出: error {counts['error']} / warn {counts['warn']} / info {counts['info']}",
           "※ スクリプトの結果は候補です。該当箇所を開いて確かめてください。", ""]
    if not findings:
        out.append("検出なし。画面と文章の目視チェックは別に行ってください。")
        return "\n".join(out)
    sev_rank = {s: i for i, s in enumerate(SEVERITIES)}
    groups = {}
    for f in findings:
        groups.setdefault((RULES[f.rule][0], f.rule, f.severity), []).append(f)
    for cat in CATEGORY_ORDER:
        keys = sorted((k for k in groups if k[0] == cat), key=lambda k: (-sev_rank[k[2]], k[1]))
        if not keys:
            continue
        out.append(f"## {cat}")
        for k in keys:
            items = groups[k]
            _, title, fix = RULES[k[1]]
            out.append(f"### [{k[2]}] {k[1]} {title}（{len(items)}件）")
            for f in items[:max_per_group]:
                note = f" — {f.note}" if f.note else ""
                out.append(f"- {f.file}:{f.line}{note}")
                if f.snippet:
                    out.append(f"  `{f.snippet}`")
            if len(items) > max_per_group:
                out.append(f"- ほか {len(items) - max_per_group} 件")
            out.append(f"→ 直し方: {fix}")
            out.append("")
    return "\n".join(out)


def main(argv=None):
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    ap = argparse.ArgumentParser(description="AIスロップ（AIが作ったサイトにありがちな癖）を検出する")
    ap.add_argument("paths", nargs="+", help="点検するファイルまたはディレクトリ")
    ap.add_argument("--json", action="store_true", help="JSONで出力する")
    ap.add_argument("--fail-on", choices=("never",) + SEVERITIES, default="never",
                    help="この重要度以上の検出があれば終了コード1にする（既定: never）")
    ap.add_argument("--max-per-rule", type=int, default=5, help="Markdown出力で1つの規則あたりに表示する件数（既定: 5）")
    args = ap.parse_args(argv)

    srcs, findings = scan(args.paths)
    if args.json:
        data = {
            "files_scanned": len(srcs),
            "counts": {s: sum(1 for f in findings if f.severity == s) for s in SEVERITIES},
            "findings": [dict(asdict(f), category=RULES[f.rule][0], title=RULES[f.rule][1], fix=RULES[f.rule][2])
                         for f in findings],
        }
        print(json.dumps(data, ensure_ascii=False, indent=2))
    else:
        print(render_markdown(len(srcs), findings, args.max_per_rule))

    if args.fail_on != "never":
        th = SEVERITIES.index(args.fail_on)
        if any(SEVERITIES.index(f.severity) >= th for f in findings):
            return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
