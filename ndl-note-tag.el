;;; ndl-note-tag.el --- NDLデジタルコレクション研究ノートへのタグ挿入 -*- lexical-binding: t -*-

;; Author: mck
;; Version: 0.5.0
;; Package-Requires: ((emacs "27.1"))
;; Keywords: convenience, wp
;; URL: https://github.com/mck/ndl-note-tag

;;; Commentary:

;; NDLデジタルコレクションを元にした研究ノートの書誌行にタグを付与する。
;; 提供するコマンド:
;;   `ndl-note-tag-insert'           タグを挿入
;;   `ndl-note-tag-list'             タグを使用回数順に一覧表示・マーク・絞り込み
;;   `ndl-note-tag-rename'           タグを一括置換
;;   `ndl-note-tag-copy-as-markdown' カーソル位置の書誌を Markdown 引用形式でコピー
;; 推奨キーバインド: (keymap-global-set "C-M-]" #'ndl-note-tag-insert)

;;; Code:

(require 'seq)

;;; カスタマイズ

(defgroup ndl-note-tag nil
  "NDLデジタルコレクション研究ノートへのタグ付与."
  :group 'convenience
  :prefix "ndl-note-tag-")

(defcustom ndl-note-tag-list-select-window t
  "non-nil なら `ndl-note-tag-list' 実行時に `*ndl-tags*' へフォーカスを移す。
nil の場合はバッファを表示するだけで、フォーカスは元のウィンドウに残す。"
  :type 'boolean
  :group 'ndl-note-tag)

;;; バッファローカル変数

(defvar-local ndl-note-tag--source-buffer nil
  "`*ndl-tags*' バッファが参照する元バッファ。")

(defvar-local ndl-note-tag--marked-tags nil
  "マークされたタグ名のリスト。")

;;; 内部関数: 検出

(defun ndl-note-tag--find-url-line ()
  "カーソル位置のブロックの NDL URL 行を探し、その行の先頭位置を返す。
見つからなければ nil を返す。
書誌行・タグ行にカーソルがある場合 URL は直後にあるため前方を先に探し、
見つからなければバッファ先頭方向に後方検索する。"
  (save-excursion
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
          (progn
            (end-of-line)
            (when (re-search-backward "^https://dl\\.ndl\\.go\\.jp" nil t)
              (point)))))))

(defun ndl-note-tag--biblio-and-tag-lines (url-pos)
  "URL行位置 URL-POS を受け取り (BIBLIO-POS . TAG-POS) を返す。
タグ行がなければ TAG-POS は nil。"
  (save-excursion
    (goto-char url-pos)
    (forward-line -1)
    (let ((line-text (buffer-substring-no-properties
                      (line-beginning-position) (line-end-position))))
      (if (string-match "\\`:[^\n]*:\\'" line-text)
          (let ((tag-pos (line-beginning-position)))
            (forward-line -1)
            (cons (line-beginning-position) tag-pos))
        (cons (line-beginning-position) nil)))))

;;; 内部関数: 空タグ位置の判定

(defun ndl-note-tag--at-empty-tag-p ()
  "カーソルが空タグ位置にいるなら non-nil を返す。"
  (let ((before (char-before))
        (after  (char-after)))
    (and (eql before ?:)
         (eql after  ?:)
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

(defun ndl-note-tag--completion-table (tag-counts)
  "TAG-COUNTS ((TAG . COUNT) ...) から注釈付き補完テーブルを返す。
各候補の後ろに ` (COUNT)' を注釈表示し、使用回数の多い順を維持する。"
  (let ((candidates (mapcar #'car tag-counts)))
    (lambda (string pred action)
      (if (eq action 'metadata)
          `(metadata
            (annotation-function
             . ,(lambda (cand)
                  (let ((count (cdr (assoc cand tag-counts))))
                    (when count (format " (%d)" count)))))
            (display-sort-function . ,#'identity)
            (cycle-sort-function . ,#'identity))
        (complete-with-action action candidates string pred)))))

(defun ndl-note-tag--insert-tag-at-cursor ()
  "カーソルの空タグ位置にタグを補完挿入する。C-g キャンセル時は何もしない。"
  (let* ((tag-counts (ndl-note-tag--collect-tags-with-counts))
         (table (ndl-note-tag--completion-table tag-counts))
         (input (completing-read "タグ: " table nil nil nil nil nil)))
    (unless (string-empty-p input)
      (insert input)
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
                   (new-line (concat ":"
                                     (mapconcat
                                      (lambda (tag)
                                        (if (string-equal tag old) new tag))
                                      tags ":")
                                     ":")))
              (unless (string-equal line new-line)
                (delete-region beg end)
                (insert new-line)))))))))

;;; 内部関数: エントリ操作

(defun ndl-note-tag--entry-tags (url-pos)
  "URL-POS の URL 行を持つ書誌のタグリストを返す。タグなしなら nil。
現在バッファを対象とする。"
  (save-excursion
    (goto-char url-pos)
    (forward-line -1)
    (let ((line (buffer-substring-no-properties
                 (line-beginning-position) (line-end-position))))
      (when (string-match "\\`:[^\n]*:\\'" line)
        (seq-filter (lambda (s) (not (string-blank-p s)))
                    (split-string line ":"))))))

(defun ndl-note-tag--collect-entries-with-tags (tag-list)
  "TAG-LIST の全タグを持つ書誌の URL 行位置リストを返す (出現順)。
現在バッファを対象とする。"
  (let (result)
    (save-excursion
      (goto-char (point-min))
      (while (re-search-forward "^https://dl\\.ndl\\.go\\.jp" nil t)
        (let* ((url-pos    (line-beginning-position))
               (entry-tags (ndl-note-tag--entry-tags url-pos)))
          (when (seq-every-p (lambda (tag) (member tag entry-tags)) tag-list)
            (push url-pos result)))
        (forward-line 1)))
    (nreverse result)))

(defun ndl-note-tag--format-entry-as-markdown (url-pos)
  "URL-POS の URL 行を持つ書誌エントリを Markdown 引用形式の文字列として返す。
本文 (タイムスタンプ行・空行を除く) を blockquote 化し、各行末をスペース2個で
ハード改行する。引用の最終行に「末尾の西暦4桁を除いた書誌行 + (URL)」を置く。
見出し・タグ行・単独 URL 行・タイムスタンプ行は出力しない。
現在バッファを対象とする。"
  (save-excursion
    (let* ((positions  (ndl-note-tag--biblio-and-tag-lines url-pos))
           (biblio-pos (car positions)))
      (goto-char biblio-pos)
      (let* ((biblio-text (buffer-substring-no-properties
                           (line-beginning-position) (line-end-position)))
             ;; 末尾の西暦4桁 (前後の空白含む) を取り除く
             (biblio-trim (string-trim-right
                           (replace-regexp-in-string
                            "[ \t]*[0-9]\\{4\\}[ \t]*\\'" "" biblio-text))))
        (goto-char url-pos)
        (let ((url-text (buffer-substring-no-properties
                         (line-beginning-position) (line-end-position))))
          (forward-line 1)
          (let* ((notes-start (point))
                 (notes-end   (save-excursion
                                (if (re-search-forward
                                     "^https://" nil t)
                                    ;; 次URL行 (NDL・非NDL問わず) の直前は
                                    ;; tag行 or 書誌行。tag行ならさらに1行上が書誌行。
                                    ;; 書誌行の先頭を終端とすることで
                                    ;; 次エントリが notes に混入するのを防ぐ。
                                    (progn
                                      (goto-char (line-beginning-position))
                                      (forward-line -1)
                                      (let ((prev-line
                                             (buffer-substring-no-properties
                                              (line-beginning-position)
                                              (line-end-position))))
                                        (when (string-match
                                               "\\`:[^\n]*:\\'" prev-line)
                                          (forward-line -1)))
                                      (line-beginning-position))
                                  (point-max))))
                 (notes-text  (buffer-substring-no-properties
                               notes-start notes-end))
                 ;; タイムスタンプ行 (YYYY-MM-DD HH:MM:SS:) と空行を除外
                 (note-lines  (seq-filter
                               (lambda (l)
                                 (and (not (string-blank-p l))
                                      (not (string-match-p
                                            "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\} [0-9]\\{2\\}:[0-9]\\{2\\}:[0-9]\\{2\\}:"
                                            l))))
                               (split-string notes-text "\n")))
                 ;; 本文各行は引用内ハード改行のため行末にスペース2個
                 (quoted      (mapconcat (lambda (l) (concat ">" l "  "))
                                         note-lines "\n"))
                 ;; 引用の最終行 (出典) はハード改行不要
                 (biblio-line (format ">%s(%s)" biblio-trim url-text)))
            (if (string-empty-p quoted)
                biblio-line
              (concat quoted "\n" biblio-line))))))))

;;; 内部関数: 結果バッファ描画

(defun ndl-note-tag--render-results-buffer (tag-list url-positions source-buf)
  "絞り込み結果を `*ndl-tag-results*' バッファに描画し、ポップアップ表示する。"
  (let* ((count     (length url-positions))
         (tag-str   (mapconcat #'identity tag-list ", "))
         (formatted (with-current-buffer source-buf
                      (mapcar #'ndl-note-tag--format-entry-as-markdown
                              url-positions))))
    (with-current-buffer (get-buffer-create "*ndl-tag-results*")
      (erase-buffer)
      (insert (format "# タグ絞り込み: %s (%d件)\n" tag-str count))
      (if (zerop count)
          (insert "\n該当するエントリがありません\n")
        (let ((first t))
          (dolist (entry formatted)
            (if first
                (progn (insert "\n") (setq first nil))
              (insert "\n\n\n"))
            (insert entry))))
      (ndl-note-tag-results-mode)
      (goto-char (point-min)))
    (pop-to-buffer "*ndl-tag-results*")))

;;; 内部関数: リストバッファ操作

(defun ndl-note-tag--tag-at-list-point ()
  "リストバッファの現在行からタグ名を返す。タグ行でなければ nil。"
  (let ((line (buffer-substring-no-properties
               (line-beginning-position) (line-end-position))))
    (when (string-match "\\`[* ] \\(.+\\) ([0-9]+)\\'" line)
      (match-string 1 line))))

(defun ndl-note-tag--redraw-current-line-mark (marked)
  "現在行の先頭文字を MARKED に応じて `*' または ` ' に書き換える。"
  (save-excursion
    (goto-char (line-beginning-position))
    (let ((inhibit-read-only t))
      (delete-char 1)
      (insert (if marked "*" " ")))))

(defun ndl-note-tag--clear-all-marks ()
  "リストバッファの全マークを解除し、表示も ` ' に更新する。"
  (setq ndl-note-tag--marked-tags nil)
  (save-excursion
    (goto-char (point-min))
    (while (not (eobp))
      (when (ndl-note-tag--tag-at-list-point)
        (ndl-note-tag--redraw-current-line-mark nil))
      (forward-line 1))))

;;; 結果バッファ用モード

(defvar ndl-note-tag-results-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "q") 'quit-window)
    map)
  "`*ndl-tag-results*' バッファのキーマップ。")

(define-derived-mode ndl-note-tag-results-mode text-mode "NDL-Results"
  "ndl-note-tag の絞り込み結果バッファのモード。編集可能。")

;;; リストバッファ用コマンド

(defun ndl-note-tag-list-mark ()
  "リストバッファの現在行のタグをマークし、次の行へ進む。"
  (interactive)
  (let ((tag (ndl-note-tag--tag-at-list-point)))
    (unless tag
      (user-error "タグ行にカーソルを置いてください"))
    (unless (member tag ndl-note-tag--marked-tags)
      (push tag ndl-note-tag--marked-tags))
    (ndl-note-tag--redraw-current-line-mark t)
    (forward-line 1)))

(defun ndl-note-tag-list-unmark ()
  "リストバッファの現在行のタグのマークを解除し、次の行へ進む。"
  (interactive)
  (let ((tag (ndl-note-tag--tag-at-list-point)))
    (unless tag
      (user-error "タグ行にカーソルを置いてください"))
    (setq ndl-note-tag--marked-tags (delete tag ndl-note-tag--marked-tags))
    (ndl-note-tag--redraw-current-line-mark nil)
    (forward-line 1)))

(defun ndl-note-tag-list-filter ()
  "マーク済みタグで AND 絞り込みを実行し、結果を `*ndl-tag-results*' に表示する。"
  (interactive)
  (when (null ndl-note-tag--marked-tags)
    (user-error "タグが選択されていません"))
  (let ((tags   ndl-note-tag--marked-tags)
        (source ndl-note-tag--source-buffer))
    (unless (buffer-live-p source)
      (user-error "元バッファが存在しません"))
    (let ((entries (with-current-buffer source
                     (ndl-note-tag--collect-entries-with-tags tags))))
      ;; 絞り込み実行後はマークを解除する (現在バッファは `*ndl-tags*')
      (ndl-note-tag--clear-all-marks)
      (ndl-note-tag--render-results-buffer tags entries source))))

(defun ndl-note-tag-list-rename-at-point ()
  "リストバッファのカーソル行のタグを `ndl-note-tag-rename' で置換する。"
  (interactive)
  (let ((old-tag (ndl-note-tag--tag-at-list-point)))
    (unless old-tag
      (user-error "タグ行にカーソルを置いてください"))
    (let ((source     ndl-note-tag--source-buffer)
          (was-marked (member old-tag ndl-note-tag--marked-tags)))
      (unless (buffer-live-p source)
        (user-error "元バッファが存在しません"))
      (let ((new-tag (with-current-buffer source
                       (ndl-note-tag-rename old-tag))))
        ;; リネーム成功かつマークされていた場合はマークをリネーム後タグに引き継ぐ
        (when (and was-marked (stringp new-tag)
                   (not (string-equal old-tag new-tag)))
          (setq ndl-note-tag--marked-tags
                (cons new-tag (delete old-tag ndl-note-tag--marked-tags))))
        (ndl-note-tag-list-refresh)))))

(defun ndl-note-tag-list-refresh ()
  "タグ一覧バッファを元バッファの現在の内容で更新する。"
  (interactive)
  (let ((source ndl-note-tag--source-buffer))
    (unless (buffer-live-p source)
      (user-error "元バッファが存在しません"))
    (with-current-buffer source
      (ndl-note-tag-list))))

;;; リストバッファ用モード

(defvar ndl-note-tag-list-mode-map
  (let ((map (make-sparse-keymap)))
    (define-key map (kbd "r")   'ndl-note-tag-list-rename-at-point)
    (define-key map (kbd "g")   'ndl-note-tag-list-refresh)
    (define-key map (kbd "m")   'ndl-note-tag-list-mark)
    (define-key map (kbd "u")   'ndl-note-tag-list-unmark)
    (define-key map (kbd "RET") 'ndl-note-tag-list-filter)
    (define-key map (kbd "n")   'next-line)
    (define-key map (kbd "p")   'previous-line)
    (define-key map (kbd "q")   'quit-window)
    map)
  "`*ndl-tags*' バッファのキーマップ。")

(define-derived-mode ndl-note-tag-list-mode special-mode "NDL-Tags"
  "ndl-note-tag の一覧表示モード。")

;;; 公開コマンド

;;;###autoload
(defun ndl-note-tag-insert ()
  "カーソル位置のコンテキストに応じてタグを挿入する。

- 状態A: タグ行なし → 書誌行直後に `::' を挿入し、続けて補完を起動
- 状態B: 空タグ位置 → 補完でタグを挿入
- 状態C: タグ行あり・空タグ位置でない → タグ行末尾に新スロットを追加し、続けて補完を起動

状態A・C では空タグ位置を作った直後に状態Bの補完をそのまま起動する。"
  (interactive)
  (let ((url-pos (ndl-note-tag--find-url-line)))
    (unless url-pos
      (user-error "NDL URL 行が見つかりません"))
    (if (ndl-note-tag--at-empty-tag-p)
        (ndl-note-tag--insert-tag-at-cursor)
      (let* ((positions (ndl-note-tag--biblio-and-tag-lines url-pos))
             (biblio-pos (car positions))
             (tag-pos    (cdr positions)))
        (if tag-pos
            (ndl-note-tag--append-empty-slot tag-pos)
          (ndl-note-tag--insert-empty-tag-line biblio-pos))
        ;; 空タグ位置を作ったので、続けて状態Bの補完を起動する
        (ndl-note-tag--insert-tag-at-cursor)))))

;;;###autoload
(defun ndl-note-tag-copy-as-markdown ()
  "カーソル位置の書誌ブロックを Markdown 引用形式に変換し kill-ring へ入れる。
`ndl-note-tag--format-entry-as-markdown' と同じ形式で、絞り込みを介さず
単一ブロックだけを変換する。NDL URL 行が見つからなければ `user-error'。"
  (interactive)
  (let ((url-pos (ndl-note-tag--find-url-line)))
    (unless url-pos
      (user-error "NDL URL 行が見つかりません"))
    (let ((markdown (ndl-note-tag--format-entry-as-markdown url-pos)))
      (kill-new markdown)
      (message "Markdown 引用形式をコピーしました。"))))

;;;###autoload
(defun ndl-note-tag-list ()
  "現在バッファのタグを使用回数順に `*ndl-tags*' バッファに一覧表示する。"
  (interactive)
  (let* ((source (current-buffer))
         (counts (ndl-note-tag--collect-tags-with-counts))
         (buf    (get-buffer-create "*ndl-tags*"))
         ;; モード初期化 (kill-all-local-variables) の前にマーク状態を退避
         (prev-marks  (with-current-buffer buf
                        (when (local-variable-p 'ndl-note-tag--marked-tags)
                          ndl-note-tag--marked-tags)))
         ;; 現在も存在するタグのみマークを維持する
         (valid-marks (seq-filter (lambda (tag) (assoc tag counts))
                                  prev-marks)))
    (with-current-buffer buf
      (ndl-note-tag-list-mode)          ; kill-all-local-variables を含む
      (let ((inhibit-read-only t))
        (erase-buffer)
        (insert "g: 更新  r: リネーム  m: マーク  u: 解除  RET: 絞り込み  q: 閉じる\n\n")
        (if counts
            (dolist (pair counts)
              (let* ((tag    (car pair))
                     (count  (cdr pair))
                     (marked (member tag valid-marks)))
                (insert (format "%s %s (%d)\n"
                                (if marked "*" " ")
                                tag count))))
          (insert "(タグなし)\n")))
      (setq ndl-note-tag--source-buffer source)
      (setq ndl-note-tag--marked-tags   valid-marks)
      (goto-char (point-min))
      (forward-line 2))
    (if ndl-note-tag-list-select-window
        (pop-to-buffer buf)
      (display-buffer buf))))

;;;###autoload
(defun ndl-note-tag-rename (&optional old-tag)
  "現在バッファのタグを別のタグに一括置換する。
OLD-TAG が指定された場合は置換前タグの選択をスキップする。
成功時は置換後のタグ名を返す。キャンセル時は nil を返す。"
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
            (message "「%s」→「%s」に %d箇所置換しました。" old new count)
            new)
        (message "キャンセルしました。")
        nil))))

(provide 'ndl-note-tag)
;;; ndl-note-tag.el ends here
