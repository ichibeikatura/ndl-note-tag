;;; ndl-note-tag.el --- NDLデジタルコレクション研究ノートへのタグ挿入 -*- lexical-binding: t -*-

;; Author: mck
;; Version: 0.2.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: convenience, wp
;; URL: https://github.com/mck/ndl-note-tag

;;; Commentary:

;; NDLデジタルコレクションを元にした研究ノートの書誌行にタグを付与する。
;; 提供するコマンド:
;;   `ndl-note-tag-insert'  タグを挿入
;;   `ndl-note-tag-list'    タグを使用回数順に一覧表示
;;   `ndl-note-tag-rename'  タグを一括置換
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

(defun ndl-note-tag--collect-tags-with-counts ()
  "バッファ内の全タグを収集し、使用回数の多い順に並べた ((TAG . COUNT) ...) を返す。"
  (let ((counts (make-hash-table :test 'equal)))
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
                  (puthash tag (1+ (gethash tag counts 0)) counts)))))
          (goto-char url-pos)
          (forward-line 1))))
    (let ((result '()))
      (maphash (lambda (tag count) (push (cons tag count) result)) counts)
      (sort result (lambda (a b) (> (cdr a) (cdr b)))))))

(defun ndl-note-tag--collect-tags ()
  "バッファ内の全タグ行からタグを収集し、重複を排除したリストを返す。"
  (mapcar #'car (ndl-note-tag--collect-tags-with-counts)))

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

;;; 内部関数: リネーム操作

(defun ndl-note-tag--replace-tag (old new)
  "バッファ内の全タグ行で OLD を NEW に置換する。"
  (save-excursion
    (goto-char (point-min))
    (while (re-search-forward "^https://dl\\.ndl\\.go\\.jp" nil t)
      (save-excursion
        (forward-line -1)
        (let* ((beg  (line-beginning-position))
               (end  (line-end-position))
               (line (buffer-substring-no-properties beg end)))
          (when (string-match "\\`:[^\n]*:\\'" line)
            (let* ((tags     (split-string line ":" t))
                   (new-line (concat ":" (mapconcat
                                          (lambda (tag)
                                            (if (string-equal tag old) new tag))
                                          tags ":")
                                     ":")))
              (unless (string-equal line new-line)
                (delete-region beg end)
                (insert new-line)))))))))

;;; 内部関数: リストバッファ操作

(defun ndl-note-tag--tag-at-list-point ()
  "リストバッファの現在行からタグ名を返す。タグ行でなければ nil。"
  (let ((line (buffer-substring-no-properties
               (line-beginning-position) (line-end-position))))
    (when (string-match "\\`\\(.+\\) ([0-9]+)\\'" line)
      (match-string 1 line))))

;;; リストバッファ用モード

(defvar ndl-note-tag-list-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "r") #'ndl-note-tag-list-rename-at-point)
    (define-key map (kbd "g") #'ndl-note-tag-list-refresh)
    (define-key map (kbd "q") #'quit-window)
    map)
  "`*ndl-tags*' バッファのキーマップ。")

(define-derived-mode ndl-note-tag-list-mode special-mode "NDL-Tags"
  "ndl-note-tag の一覧表示モード。")

(defvar-local ndl-note-tag--source-buffer nil
  "`*ndl-tags*' バッファが参照する元バッファ。")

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

;;;###autoload
(defun ndl-note-tag-list ()
  "現在バッファのタグを使用回数順に `*ndl-tags*' バッファに一覧表示する。"
  (interactive)
  (let ((source (current-buffer))
        (counts (ndl-note-tag--collect-tags-with-counts)))
    (with-current-buffer (get-buffer-create "*ndl-tags*")
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "g: 更新  r: リネーム  q: 閉じる\n\n")
        (if counts
            (dolist (pair counts)
              (insert (format "%s (%d)\n" (car pair) (cdr pair))))
          (insert "(タグなし)\n")))
      (ndl-note-tag-list-mode)
      (setq ndl-note-tag--source-buffer source)
      (goto-char (point-min))
      (forward-line 2))
    (pop-to-buffer "*ndl-tags*")))

;;;###autoload
(defun ndl-note-tag-rename (&optional old-tag)
  "現在バッファのタグを別のタグに一括置換する。
OLD-TAG が指定された場合は置換前タグの選択をスキップする。"
  (interactive)
  (let* ((tag-counts (ndl-note-tag--collect-tags-with-counts))
         (all-tags   (mapcar #'car tag-counts)))
    (when (null all-tags)
      (user-error "バッファ内にタグが存在しません"))
    (let* ((old   (or old-tag
                      (completing-read "置換前のタグ: " all-tags nil t)))
           (new   (completing-read (format "「%s」の置換先: " old) all-tags nil nil old))
           (count (or (cdr (assoc old tag-counts)) 0)))
      (when (string-equal old new)
        (user-error "置換前後のタグが同じです"))
      (when (zerop count)
        (user-error "タグ「%s」はバッファ内に存在しません" old))
      (if (yes-or-no-p (format "%d箇所書き換えますが続行しますか? " count))
          (progn
            (ndl-note-tag--replace-tag old new)
            (message "「%s」→「%s」に %d箇所置換しました。" old new count))
        (message "キャンセルしました。")))))

(defun ndl-note-tag-list-rename-at-point ()
  "リストバッファのカーソル行のタグを `ndl-note-tag-rename' で置換する。"
  (interactive)
  (let ((tag (ndl-note-tag--tag-at-list-point)))
    (unless tag
      (user-error "タグ行にカーソルを置いてください"))
    (let ((source ndl-note-tag--source-buffer))
      (unless (buffer-live-p source)
        (user-error "元バッファが存在しません"))
      (with-current-buffer source
        (ndl-note-tag-rename tag))
      (ndl-note-tag-list-refresh))))

(defun ndl-note-tag-list-refresh ()
  "タグ一覧バッファを元バッファの現在の内容で更新する。"
  (interactive)
  (let ((source ndl-note-tag--source-buffer))
    (unless (buffer-live-p source)
      (user-error "元バッファが存在しません"))
    (with-current-buffer source
      (ndl-note-tag-list))))

(provide 'ndl-note-tag)
;;; ndl-note-tag.el ends here
