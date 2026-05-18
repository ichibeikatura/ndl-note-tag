;;; ndl-note-tag.el --- NDLデジタルコレクション研究ノートへのタグ挿入 -*- lexical-binding: t -*-

;; Author: mck
;; Version: 0.1.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: convenience, wp
;; URL: https://github.com/mck/ndl-note-tag

;;; Commentary:

;; NDLデジタルコレクションを元にした研究ノートの書誌行にタグを付与する。
;; 提供するコマンドは `ndl-note-tag-insert' のみ。
;; 推奨キーバインド: (keymap-global-set "C-M-]" #'ndl-note-tag-insert)

;;; Code:

;;; 内部関数: 検出

(defun ndl-note-tag--find-url-line ()
  "カーソル位置のブロックの NDL URL 行を探し、その行の先頭位置を返す。
見つからなければ nil を返す。
書誌行・タグ行にカーソルがある場合 URL は直後にあるため前方を先に探し、
見つからなければバッファ先頭方向に後方検索する。"
  (save-excursion
    ;; 書誌行・タグ行対応: 現在行から2行以内を前方検索
    (let ((fwd (save-excursion
                 (beginning-of-line)
                 (let (found)
                   (dotimes (_ 3)
                     (unless found
                       (when (looking-at "^https://dl\\.ndl\\.go\\.jp")
                         (setq found (point)))
                       (forward-line 1)))
                   found))))
      (or fwd
          ;; ノートエントリ行等: バッファ先頭方向に後方検索
          (progn
            (end-of-line)
            (when (re-search-backward "^https://dl\\.ndl\\.go\\.jp" nil t)
              (point)))))))

(defun ndl-note-tag--biblio-and-tag-lines (url-pos)
  "URL行位置 URL-POS を受け取り (BIBLIO-POS . TAG-POS) を返す。
タグ行がなければ TAG-POS は nil。
BIBLIO-POS はその行の先頭位置、TAG-POS はその行の先頭位置。"
  (save-excursion
    (goto-char url-pos)
    (forward-line -1)
    (let ((line-text (buffer-substring-no-properties
                      (line-beginning-position) (line-end-position))))
      (if (string-match "\\`:[^\n]*:\\'" line-text)
          ;; タグ行あり
          (let ((tag-pos (line-beginning-position)))
            (forward-line -1)
            (cons (line-beginning-position) tag-pos))
        ;; タグ行なし
        (cons (line-beginning-position) nil)))))

;;; 内部関数: 空タグ位置の判定

(defun ndl-note-tag--at-empty-tag-p ()
  "カーソルが空タグ位置にいるなら non-nil を返す。
空タグ位置 = 直前と直後がいずれも `:' で、その間に空白以外の文字がない状態。"
  (let ((before (char-before))
        (after  (char-after)))
    (and (eql before ?:)
         (eql after  ?:)
         ;; 同一行内で直前の : から直後の : までに非空白がないことを確認
         (save-excursion
           (let ((end (point)))
             (search-backward ":" (line-beginning-position) t)
             (let ((between (buffer-substring-no-properties (1+ (point)) end)))
               (string-match "\\`[ \t]*\\'" between)))))))

;;; 内部関数: 補完候補取得

(defun ndl-note-tag--collect-tags ()
  "バッファ内の全タグ行からタグを収集し、重複を排除したリストを返す。"
  (let ((tags '()))
    (save-excursion
      (goto-char (point-min))
      (while (re-search-forward "^https://dl\\.ndl\\.go\\.jp" nil t)
        (let ((url-pos (line-beginning-position)))
          (goto-char url-pos)
          (forward-line -1)
          (let ((line-text (buffer-substring-no-properties
                            (line-beginning-position) (line-end-position))))
            (when (string-match "\\`:[^\n]*:\\'" line-text)
              (dolist (tag (split-string line-text ":" t))
                (unless (string-blank-p tag)
                  (push tag tags)))))
          (goto-char url-pos)
          (forward-line 1))))
    (delete-dups (nreverse tags))))

;;; 内部関数: 挿入操作

(defun ndl-note-tag--insert-empty-tag-line (biblio-pos)
  "BIBLIO-POS の書誌行末尾に改行と `::' を挿入し、コロン間にカーソルを置く。"
  (goto-char biblio-pos)
  (end-of-line)
  (insert "\n::")
  (backward-char 1))

(defun ndl-note-tag--insert-tag-at-cursor ()
  "カーソルの空タグ位置にタグを補完挿入する。
C-g キャンセル時は何もしない。"
  (let* ((candidates (ndl-note-tag--collect-tags))
         (input (completing-read "タグ: " candidates nil nil nil nil nil)))
    (unless (string-empty-p input)
      (insert input)
      ;; 閉じコロンの直後にカーソルを移動
      (when (eql (char-after) ?:)
        (forward-char 1)))))

(defun ndl-note-tag--append-empty-slot (tag-pos)
  "TAG-POS のタグ行末尾の `:' 直後に `:' を追加し、コロン間にカーソルを置く。"
  (goto-char tag-pos)
  (end-of-line)
  (insert ":")
  (backward-char 1))

;;; 公開コマンド

;;;###autoload
(defun ndl-note-tag-insert ()
  "カーソル位置のコンテキストに応じてタグを挿入する。

- 状態A: タグ行なし → 書誌行直後に `::' を挿入
- 状態B: 空タグ位置 → 補完でタグを挿入
- 状態C: タグ行あり・空タグ位置でない → タグ行末尾に新スロットを追加"
  (interactive)
  (let ((url-pos (ndl-note-tag--find-url-line)))
    (unless url-pos
      (user-error "NDL URL 行が見つかりません"))
    (if (ndl-note-tag--at-empty-tag-p)
        ;; 状態B
        (ndl-note-tag--insert-tag-at-cursor)
      (let* ((positions (ndl-note-tag--biblio-and-tag-lines url-pos))
             (biblio-pos (car positions))
             (tag-pos    (cdr positions)))
        (if tag-pos
            ;; 状態C
            (ndl-note-tag--append-empty-slot tag-pos)
          ;; 状態A
          (ndl-note-tag--insert-empty-tag-line biblio-pos))))))

(provide 'ndl-note-tag)
;;; ndl-note-tag.el ends here
