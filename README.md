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
| `ndl-note-tag-list` | タグを使用回数順に一覧表示 |
| `ndl-note-tag-rename` | タグを一括置換 |

---

## ndl-note-tag-insert

`ndl-note-tag-insert` を呼ぶと、カーソル位置のコンテキストに応じて3通りの動作をします。

### 状態A: タグ行がない場合

書誌行の直後に `::` を挿入し、コロン間にカーソルを置きます。

```
日本の木 ... 1946
https://dl.ndl.go.jp/...
```
↓ `ndl-note-tag-insert` 実行
```
日本の木 ... 1946
:|:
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

タグ行末尾に新しいタグスロット（`::`）を追加します。

```
:民主主義:
```
↓ `ndl-note-tag-insert` 実行
```
:民主主義:|:
```

続けてもう一度 `ndl-note-tag-insert` を呼べば状態Bとなり補完が起動します。

---

## ndl-note-tag-list

現在バッファのタグを使用回数順に `*ndl-tags*` バッファに一覧表示します。

```
g: 更新  r: リネーム  q: 閉じる

子供への期待 (2)
民主主義 (1)
科学 (1)
```

`*ndl-tags*` バッファ内のキー操作:

| キー | 動作 |
|---|---|
| `r` | カーソル行のタグをリネーム |
| `g` | 一覧を更新 |
| `q` | バッファを閉じる |

---

## ndl-note-tag-rename

現在バッファ内の指定タグを別のタグに一括置換します。
実行前に「N箇所書き換えますが続行しますか?」の確認を挟みます。

```
置換前のタグ: 民主 (TABで補完)
「民主」の置換先: 民主主義
2箇所書き換えますが続行しますか? (y or n)
```

---

## 動作確認

`sample.txt` を開いて以下を手動で確認してください:

### ndl-note-tag-insert
1. タグ行のないブロック内で `ndl-note-tag-insert` → 状態Aの動作
2. その直後にもう一度実行 → 状態Bとなり補完候補が表示される
3. 補完候補に他ブロックのタグが含まれること
4. タグを選択後 `:選択タグ:` になること
5. タグ行を持つブロックで本文行にカーソルを置いて実行 → 状態C
6. 状態C実行後に続けて実行 → 状態Bになること
7. NDL URL行が前方向に存在しない位置で実行 → `user-error`
8. 補完中に `C-g` → バッファに変更が入らないこと

### ndl-note-tag-list / ndl-note-tag-rename
9. `M-x ndl-note-tag-list` → `*ndl-tags*` バッファに使用回数順でタグが表示されること
10. `r` キーでリネームが起動し、置換後に一覧が自動更新されること
11. `M-x ndl-note-tag-rename` → 単独でも動作すること
12. 置換前後が同じタグ → `user-error`
13. `n` でキャンセル → バッファに変更が入らないこと
