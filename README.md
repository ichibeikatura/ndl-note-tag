# ndl-note-tag.el

NDLデジタルコレクションを元にした研究ノートの書誌行にタグを付与するEmacs Lispパッケージ。

## インストール

### use-package + elpaca

```emacs-lisp
(use-package ndl-note-tag
  :ensure (ndl-note-tag
           :url "https://github.com/ichibeikatura/ndl-note-tag")
  :defer t
  :bind ("C-M-]" . ndl-note-tag-insert))
```

### 手動

`ndl-note-tag.el` をロードパスに置き、`init.el` に追加:

```emacs-lisp
(require 'ndl-note-tag)
```

## 推奨キーバインド

```emacs-lisp
(keymap-global-set "C-M-]" #'ndl-note-tag-insert)
```

## コマンド一覧

| コマンド | 説明 |
|---|---|
| `ndl-note-tag-insert` | タグを挿入（状態A/B/Cの3分岐） |
| `ndl-note-tag-list` | タグを使用回数順に一覧表示・マーク・絞り込み |
| `ndl-note-tag-rename` | タグを一括置換 |
| `ndl-note-tag-copy-as-markdown` | カーソル位置の書誌を Markdown 引用形式でコピー |

---

## ndl-note-tag-insert

`ndl-note-tag-insert` を呼ぶと、カーソル位置のコンテキストに応じて3通りの動作をします。

### 状態A: タグ行がない場合

書誌行の直後に `::` を挿入してコロン間にカーソルを置き、続けて状態Bの補完を起動します。

```
日本の木 ... 1946
https://dl.ndl.go.jp/...
```
↓ `ndl-note-tag-insert` 実行（`::` 挿入後そのまま補完が起動）
```
日本の木 ... 1946
:|:                    ← この位置で completing-read が起動
https://dl.ndl.go.jp/...
```

### 状態B: カーソルが空タグ位置にいる場合

`completing-read` で既存タグの一覧を表示します。選択または新規入力したタグを挿入します。

```
:|:
```
↓ 「民主主義」を選択
```
:民主主義:|
```

### 状態C: タグ行があり、空タグ位置でない場合

タグ行末尾に新しいタグスロット（`::`）を追加し、続けて状態Bの補完を起動します。

```
:民主主義:
```
↓ `ndl-note-tag-insert` 実行（スロット追加後そのまま補完が起動）
```
:民主主義:|:           ← この位置で completing-read が起動
```

---

## ndl-note-tag-list

現在バッファのタグを使用回数順に `*ndl-tags*` バッファに一覧表示します。
タグをマークして AND 絞り込みを実行し、結果を Markdown 形式で出力できます。

```
g: 更新  r: リネーム  m: マーク  u: 解除  RET: 絞り込み  q: 閉じる

* 子供への期待 (2)
  民主主義 (1)
* 科学 (1)
```

行頭の `*` はマーク済みのタグを示します（未マークは半角スペース）。

### `*ndl-tags*` バッファ内のキー操作

| キー | 動作 |
|---|---|
| `m` | 現在行のタグをマークして次行へ |
| `u` | 現在行のタグのマークを解除して次行へ |
| `RET` | マーク済みタグで AND 絞り込みを実行（実行後マークは解除される） |
| `n` / `p` | 次行 / 前行へ移動 |
| `r` | カーソル行のタグをリネーム |
| `g` | 一覧を更新（マーク状態は維持） |
| `q` | バッファを閉じる |

### マーク状態の引き継ぎ

- `g` (更新): 更新後も存在するタグのマークは維持されます。削除されたタグのマークは破棄されます。
- `r` (リネーム): マーク済みのタグをリネームした場合、リネーム後のタグにマークが引き継がれます。

### `*ndl-tags*` バッファを左サイドウィンドウに表示する（imenu-list 風）

`*ndl-tags*` は既定では画面下部に表示されます。imenu-list のように画面左へ縦長で固定したい場合は、`display-buffer-alist` に登録します。

```emacs-lisp
(add-to-list 'display-buffer-alist
             '("\\`\\*ndl-tags\\*\\'"
               (display-buffer-in-side-window)
               (side . left)
               (slot . 0)
               (window-width . 40)
               (preserve-size . (t . nil))
               (window-parameters . ((no-delete-other-windows . t)))))
```

- `side` / `slot`: 左サイドウィンドウのスロット0に配置します。
- `window-width`: 横幅（桁数）。imenu-list の `imenu-list-size 40` に相当します。
- `preserve-size`: 横幅を固定し、他ウィンドウの操作で潰れないようにします。
- `no-delete-other-windows`: `C-x 1`（`delete-other-windows`）で消えないようにします。

`*ndl-tag-results*` も同様に表示先を制御できます（バッファ名のパターンを `\\`\\*ndl-tag-results\\*\\'` に変えます）。

この `display-buffer-alist` 設定は `use-package` ブロックの `:init` に埋め込むと、設定が一箇所にまとまります（alist への登録は単なるデータ追加なのでパッケージのロードを待つ必要がなく、`:init` が適切です）。

```emacs-lisp
(use-package ndl-note-tag
  :ensure (ndl-note-tag
           :url "https://github.com/ichibeikatura/ndl-note-tag")
  :defer t
  :bind ("C-M-]" . ndl-note-tag-insert)
  :init
  (add-to-list 'display-buffer-alist
               '("\\`\\*ndl-tags\\*\\'"
                 (display-buffer-in-side-window)
                 (side . left)
                 (slot . 0)
                 (window-width . 40)
                 (preserve-size . (t . nil))
                 (window-parameters . ((no-delete-other-windows . t))))))
```

### `ndl-note-tag-list` 実行時にフォーカスを移さない

既定では `ndl-note-tag-list` 実行時に `*ndl-tags*` ウィンドウへフォーカスが移ります。サイドウィンドウに常駐させて元のバッファで編集を続けたい場合などは、`ndl-note-tag-list-select-window` を `nil` にするとバッファを表示するだけでフォーカスは移動しません。

```emacs-lisp
(setq ndl-note-tag-list-select-window nil)
```

`use-package` なら `:custom` に書けます。

```emacs-lisp
(use-package ndl-note-tag
  ;; ... 上記と同様 ...
  :custom (ndl-note-tag-list-select-window nil))
```

---

## `*ndl-tag-results*` バッファ

`RET` で絞り込みを実行すると、マーク済みの全タグを持つ書誌が `*ndl-tag-results*` バッファに Markdown の引用形式で表示されます。実行後、`*ndl-tags*` バッファのマークは解除されます。

各エントリは本文を blockquote（`>`）化し、引用の最終行に「末尾の西暦4桁を除いた書誌行 + (URL)」を置きます。本文各行は引用内のハード改行のため行末にスペース2個を付与します。タイムスタンプ行・タグ行・見出し・単独 URL 行は出力しません。

```markdown
# タグ絞り込み: 子供への期待, 科学 (1件)

>p01 序文␣␣
>民主主義とは何かを平易に説いた入門書。␣␣
>民主主義の教室 山田太郎 昭和二二(一九四七)年(https://dl.ndl.go.jp/pid/1234567/1/1)
```

（`␣␣` は行末のスペース2個を表します。）

- 通常の編集バッファとして振る舞います（read-only ではない）
- `mark-whole-buffer`（`C-x h`）→ `kill-ring-save`（`M-w`）でバッファ全体をコピーし、Hatena Blog や note.com に貼り付けて利用できます
- `q` でバッファを閉じます

---

## ndl-note-tag-rename

現在バッファ内の指定タグを別のタグに一括置換します。
実行前に「N箇所書き換えますが続行しますか?」の確認を挟みます。

```
置換前のタグ: 民主 (TABで補完)
「民主」の置換先: 民主主義
2箇所書き換えますが続行しますか? (y or n)
```

`*ndl-tags*` バッファの `r` キーから呼ぶと、カーソル行のタグを直接リネームできます。

---

## ndl-note-tag-copy-as-markdown

カーソル位置の書誌ブロック 1 件を、絞り込みを介さずそのまま `*ndl-tag-results*` と同じ Markdown 引用形式に変換し、kill-ring へコピーします（バッファは変更しません）。変換後は `M-x yank`（`C-y`）で任意の場所に貼り付けられます。

書誌行・タグ行・URL 行・タイムスタンプ行・本文行のいずれにカーソルがあってもブロックの NDL URL 行を検出して変換します。NDL URL 行が前後に見つからない場合は `user-error` になります。

```
集約主義 : 一名・生存能率増進法 西村, 文則, 1877-1971 隆文館 大正九(一九二〇)年 1920
https://dl.ndl.go.jp/pid/961786/1/23
2026-07-03 10:55:29:
p23 何ぞといへば、直ぐ規則を楯に取つて…（本文）…
```

↓ `ndl-note-tag-copy-as-markdown` 実行（結果は kill-ring へ）

```markdown
>p23 何ぞといへば、直ぐ規則を楯に取つて…（本文）…␣␣
>集約主義 : 一名・生存能率増進法 西村, 文則, 1877-1971 隆文館 大正九(一九二〇)年(https://dl.ndl.go.jp/pid/961786/1/23)
```

（`␣␣` は行末のスペース2個を表します。）

---

## 動作確認

`sample.txt` を開いて以下を手動で確認してください:

### ndl-note-tag-insert

1. タグ行のないブロック内で `ndl-note-tag-insert` → 状態Aで `::` 挿入後そのまま補完が起動すること
2. 補完候補に他ブロックのタグが含まれること
3. タグを選択後 `:選択タグ:` になること
4. タグ行を持つブロックで本文行にカーソルを置いて実行 → 状態Cでスロット追加後そのまま補完が起動すること
5. NDL URL行が前方向に存在しない位置で実行 → `user-error`
6. 補完中に `C-g` → 空タグスロット（`::`）だけが残り、タグは挿入されないこと

### ndl-note-tag-list / ndl-note-tag-rename

9. `M-x ndl-note-tag-list` → `*ndl-tags*` バッファに使用回数順でタグが表示されること
10. `r` キーでリネームが起動し、置換後に一覧が自動更新されること
11. `M-x ndl-note-tag-rename` → 単独でも動作すること
12. 置換前後が同じタグ → `user-error`
13. `n` でキャンセル → バッファに変更が入らないこと

### マーク・絞り込み

14. `m` を数回押して複数タグをマーク → 行頭に `*` が付き、カーソルが進むこと
15. `u` でマーク解除 → `*` が消えること
16. `RET` で絞り込み実行 → `*ndl-tag-results*` が開き AND 条件に合う書誌が引用形式で表示され、`*ndl-tags*` のマークが解除されること
17. 該当 0 件で `RET` → 「該当するエントリがありません」と表示されること
18. マーク 0 個で `RET` → エラーメッセージ「タグが選択されていません」が出ること
19. マーク状態で `g` (更新) → マークが維持されること
20. マーク状態で `r` でリネーム → リネーム後タグにマークが引き継がれること
21. `*ndl-tag-results*` で `q` → バッファが閉じること
22. `*ndl-tag-results*` で `C-x h` → `M-w` → Markdown 全体がコピーできること

### ndl-note-tag-copy-as-markdown

23. 書誌ブロック内の任意位置で `M-x ndl-note-tag-copy-as-markdown` → kill-ring に Markdown 引用形式が入り、`C-y` で貼り付けられること
24. 貼り付け結果が本文行（末尾スペース2個）+ 「西暦4桁を除いた書誌行(URL)」になっていること
25. NDL URL 行が前後にない位置で実行 → `user-error` になること
