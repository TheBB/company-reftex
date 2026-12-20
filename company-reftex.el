;;; company-reftex.el --- Company backend based on RefTeX. -*- lexical-binding: t -*-

;; Copyright (C) 2018 TheBB
;;
;; Author: Eivind Fonn <evfonn@gmail.com>
;; URL: https://github.com/TheBB/company-reftex
;; Version: 0.1.0
;; Keywords: bib tex company latex reftex references labels citations
;; Package-Requires: ((emacs "25.1") (s "1.12") (company "0.8"))

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; To use, add `company-reftex-labels' and `company-reftex-citations' to `company-backends' in the
;; buffers where you want it activated.  The major mode must be derived from `latex-mode', and
;; `reftex-mode' must be switched on for them to work.
;;
;; - `company-reftex-labels' will trigger inside forms like \ref{}, \eqref{}, \auroref{}, etc.
;; - `company-reftex-citations' will trigger inside cite{}.
;;
;; These backends collect data from RefTeX, which is very powerful.  Citations from external bibtex
;; files should be found automatically.  In multi-file documents, make sure `TeX-master' is set
;; appropriately.

;;; Code:


(eval-when-compile
  (require 'rx))

(require 'cl-lib)
(require 'company)
(require 'reftex)
(require 'reftex-cite)
(require 's)


;; Customization

(defgroup company-reftex nil
  "Completion backend for RefTeX."
  :prefix "company-reftex-"
  :tag "Company RefTeX"
  :group 'company)

(defcustom company-reftex-annotate-citations "%t"
  "If non-nil, a format string with which to annotate citations.
See `reftex-format-citation'."
  :type '(choice string (const nil))
  :group 'company-reftex)

(defcustom company-reftex-annotate-labels t
  "Whether to annotate labels with their contents."
  :type 'boolean
  :group 'company-reftex)

(defcustom company-reftex-max-annotation-length nil
  "Truncate annotations to this length."
  :type '(choice (const :tag "Off" nil) integer)
  :group 'company-reftex)

(defcustom company-reftex-max-lookback 500
  "Maximum number of characters before point to search for a prefix.
When a nonnegative integer, limit backward prefix matching to that
many characters before point, keeping matching O(1) while still
supporting multi-line commands such as `\\cite[...]{key1,\\n key2}'.
When `line', limit matching to `line-beginning-position'.
When nil, search back to `point-min' (unbounded)."
  :type '(choice (integer :tag "Characters before point")
                 (const :tag "Current line only" line)
                 (const :tag "Unbounded" nil))
  :group 'company-reftex)

(defcustom company-reftex-labels-rescan nil
  "How to rescan RefTeX label information before completing labels.
When nil (default), call `reftex-access-scan-info' without forcing a
rescan, matching RefTeX's own `reftex-reference': the document is
scanned once when scan info is not yet available and cached thereafter
(use `reftex-parse-one' or `reftex-parse-all' to refresh manually, or
from `after-save-hook').

Other supported values:
- `one': call `reftex-parse-one' before every lookup (note that RefTeX
  still rescans the entire document when editing the master/single file).
- `all': call `reftex-parse-all' before every lookup (legacy behavior;
  can be slow on large or multi-file documents, especially when combined
  with `no-cache' backends like `company-yasnippet').
- A function of zero arguments for custom rescanning."
  :type '(choice (const :tag "Scan once via RefTeX (fast, default)" nil)
                 (const :tag "Rescan current file (reftex-parse-one)" one)
                 (const :tag "Rescan entire document (reftex-parse-all)" all)
                 (function :tag "Custom rescan function"))
  :group 'company-reftex)

(defcustom company-reftex-cache-citations t
  "Whether to cache extracted citation candidates between lookups.
When non-nil, citation entries extracted from BibTeX files or
`thebibliography' environments are cached and invalidated
automatically whenever any source file changes on disk (resolved
target modification time or size) or in a live buffer (buffer
identity, modification tick, restriction, or `case-fold-search'),
or when annotation or sorting settings change."
  :type 'boolean
  :group 'company-reftex)

(defcustom company-reftex-labels-regexp
  (rx "\\"
      ;; List taken from `reftex-ref-style-alist'
      (or "autoref"
          "autopageref"
          "Cpageref"
          "cpageref"
          "Cref"
          "cref"
          "eqref"
          "Fref"
          "fref"
          "pageref"
          "Ref"
          "ref"
          "vpageref"
          "Vref"
          "vref")
      "{"
      (group (* (not (any "}"))))
      (regexp "\\="))
  "Regular expression to use when lookng for the label prefix.
Group number 1 should be the prefix itself."
  :type 'string
  :group 'company-reftex)

(defcustom company-reftex-citations-regexp
  (rx "\\"
      ;; List taken from `reftex-cite-format-builtin'
      (or "autocite"
          "autocite*"
          "bibentry"
          "cite"
          "cite*"
          "citeA"
          "citeaffixed"
          "citeasnoun"
          "citeauthor"
          "citeauthor*"
          "citeauthory"
          "citefield"
          "citeN"
          "citename"
          "cites"
          "citet"
          "citet*"
          "citetitle"
          "citetitle*"
          "citep"
          "citeyear"
          "citeyear*"
          "footcite"
          "footfullcite"
          "fullcite"
          "fullocite"
          "nocite"
          "ocite"
          "ocites"
          "parencite"
          "parencite*"
          "possessivecite"
          "shortciteA"
          "shortciteN"
          "smartcite"
          "textcite"
          "textcite*"
          "ycite"
          "ycites")
      (* (not (any "[{")))
      (* (seq "[" (* (not (any "]"))) "]"))
      "{"
      (* (seq (* (not (any "},"))) ","))
      (group (* (not (any "},")))))
  "Regular expression to use when lookng for the citation prefix.
Group number 1 should be the prefix itself."
  :type 'string
  :group 'company-reftex)



;; Auxiliary functions

(defun company-reftex-prefix (regexp)
  "Return the prefix for matching given REGEXP."
  (and (derived-mode-p 'latex-mode)
       reftex-mode
       (let ((limit (cond
                     ((integerp company-reftex-max-lookback)
                      (max (point-min)
                           (- (point) (max 0 company-reftex-max-lookback))))
                     ((eq company-reftex-max-lookback 'line)
                      (line-beginning-position))
                     (t nil))))
         (when (looking-back regexp limit)
           (match-string-no-properties 1)))))

(defun company-reftex-annotate (key annotation)
  "Annotate KEY with ANNOTATION if the latter is not nil.
Obeys the setting of `company-reftex-max-annotation-length'."
  (cond
   ((not annotation) key)
   ((not company-reftex-max-annotation-length)
    (propertize key 'reftex-annotation annotation))
   (t (propertize key 'reftex-annotation
                  (s-truncate company-reftex-max-annotation-length annotation)))))



;; Citations

(defvar company-reftex--citation-cache (make-hash-table :test #'equal)
  "Cache of extracted citation entries keyed by bibliography source.
Each value is a list (SEQ SIGNATURE ENTRIES), where ENTRIES is a
list of vectors [ANNOTATED-KEY RAW-ENTRY DOWNCASED-ASCII BODY-START CASE-FOLD].")

(defvar company-reftex--citation-cache-max-entries 16
  "Maximum number of bibliography sources retained in the citation cache.")

(defvar company-reftex--citation-cache-seq 0
  "Monotonic access counter used for LRU eviction in the citation cache.")

(defun company-reftex-clear-citation-cache ()
  "Clear the cached citation candidates."
  (interactive)
  (clrhash company-reftex--citation-cache))

(defun company-reftex--disk-metadata (file)
  "Return resolved disk metadata (TRUENAME MTIME SIZE) for FILE, or nil."
  (unless (bufferp file)
    (let* ((true (file-truename (expand-file-name file)))
           (attrs (file-attributes true)))
      (list true
            (and attrs (nth 5 attrs))
            (and attrs (nth 7 attrs))))))

(defun company-reftex--file-signature (file)
  "Return a cache invalidation token for FILE (file name or buffer)."
  (if (bufferp file)
      (if (buffer-live-p file)
          (with-current-buffer file
            (list file t (buffer-chars-modified-tick)
                  (point-min) (point-max) (not (null case-fold-search))))
        (list file nil))
    (let* ((expanded (expand-file-name file))
           (disk (company-reftex--disk-metadata expanded))
           (buf (find-buffer-visiting expanded)))
      (list expanded
            disk
            buf
            (when (and buf (buffer-live-p buf))
              (with-current-buffer buf
                (list (buffer-chars-modified-tick)
                      (point-min)
                      (point-max)
                      (not (null case-fold-search)))))))))

(defun company-reftex--citation-source ()
  "Return (BIBTYPE . FILES) for the current buffer's bibliography, or nil."
  (let ((bibtype (reftex-bib-or-thebib)))
    (cond
     ((eq 'thebib bibtype)
      (cons 'thebib
            (reftex-uniquify
             (mapcar #'cdr
                     (reftex-all-assq
                      'thebib (symbol-value reftex-docstruct-symbol))))))
     ((eq 'bib bibtype)
      (cons 'bib (reftex-get-bibfile-list)))
     (reftex-default-bibliography
      (cons 'bib (reftex-default-bibliography))))))

(defun company-reftex--all-entries-regexp (bibtype)
  "Return a regexp matching every extractable entry for BIBTYPE."
  (if (eq 'thebib bibtype)
      ".+"
    ;; Match the opening entry delimiter inside BibTeX entries rather than
    ;; `.+', which can extend past the closing delimiter onto trailing
    ;; whitespace or comments on single-line entries and be discarded by
    ;; `reftex-extract-bib-entries'.
    "[{(]"))

(defun company-reftex--blank-prefix-p (prefix)
  "Return non-nil if PREFIX is empty or contains only whitespace."
  (string-match-p "\\`[ \t\n\r]*\\'" prefix))

(defun company-reftex--bib-body-start (bibtype raw)
  "Return index in RAW right after the BibTeX opening delimiter, or 0."
  (if (and (eq 'bib bibtype)
           (string-match "\\`[\n\r \t]*@[^ \t\n\r{(]+[ \t\n\r]*[{(]" raw))
      (match-end 0)
    0))

(defun company-reftex--extract-citation-entries (bibtype files regexp)
  "Extract raw RefTeX citation entries from FILES of BIBTYPE matching REGEXP.
For BibTeX files, record each entry's source buffer `case-fold-search'
under the \"&company-reftex-case-fold\" key before RefTeX can kill
temporary buffers."
  ;; Reftex will ask for a regexp by using `completing-read'.
  ;; Override this programmatically with REGEXP.
  (if (eq 'thebib bibtype)
      (cl-letf (((symbol-function 'reftex--query-search-regexps)
                 (lambda (_) (list regexp))))
        (reftex-extract-bib-entries-from-thebibliography files))
    (let ((orig-parse (symbol-function 'reftex-parse-bibtex-entry)))
      (cl-letf (((symbol-function 'reftex--query-search-regexps)
                 (lambda (_) (list regexp)))
                ((symbol-function 'reftex-parse-bibtex-entry)
                 (lambda (&rest args)
                   (let ((res (apply orig-parse args)))
                     (push (cons "&company-reftex-case-fold"
                                 (not (null case-fold-search)))
                           res)
                     res))))
        (reftex-extract-bib-entries files)))))

(defun company-reftex--format-citation-candidate (entry)
  "Format a single RefTeX bibliography ENTRY as an annotated candidate."
  (let ((key (substring-no-properties (car entry))))
    (company-reftex-annotate
     key
     (when company-reftex-annotate-citations
       (reftex-format-citation entry company-reftex-annotate-citations)))))

(defun company-reftex--citation-signature (bibtype files)
  "Return a cache signature for BIBTYPE, FILES, and formatting options."
  (list bibtype
        (mapcar #'company-reftex--file-signature files)
        (not (null (default-value 'case-fold-search)))
        reftex-keep-temporary-buffers
        (copy-tree reftex-initialize-temporary-buffers)
        company-reftex-annotate-citations
        company-reftex-max-annotation-length
        reftex-sort-bibtex-matches
        reftex-comment-citations
        reftex-cite-comment-format
        (copy-tree reftex-cite-punctuation)
        (copy-tree reftex-derive-label-parameters)
        reftex-use-fonts
        reftex-bib-author-face
        reftex-bib-extra-face
        reftex-bib-title-face
        reftex-bib-year-face))

(defun company-reftex--files-cacheable-p (files pre-disk post-disk)
  "Return non-nil when FILES are safe to cache after extraction.
Rejects caching if disk metadata changed mid-extraction or if any
visiting buffer is out of sync with disk (for example when the user
declined RefTeX's prompt to reread an externally modified file)."
  (and (equal pre-disk post-disk)
       (cl-every
        (lambda (f)
          (if (bufferp f)
              (buffer-live-p f)
            (let ((buf (find-buffer-visiting (expand-file-name f))))
              (or (null buf)
                  (and (buffer-live-p buf)
                       (verify-visited-file-modtime buf))))))
        files)))

(defun company-reftex--citation-cache-put (key sig entries)
  "Store (SIG ENTRIES) in the citation cache under KEY with bounded eviction."
  (let (dead-keys)
    (maphash (lambda (k _v)
               (when (cl-some (lambda (f) (and (bufferp f) (not (buffer-live-p f))))
                              (cdr k))
                 (push k dead-keys)))
             company-reftex--citation-cache)
    (dolist (k dead-keys)
      (remhash k company-reftex--citation-cache)))
  (when (and (not (gethash key company-reftex--citation-cache))
             (> company-reftex--citation-cache-max-entries 0))
    (while (>= (hash-table-count company-reftex--citation-cache)
               company-reftex--citation-cache-max-entries)
      (let (oldest-key oldest-seq)
        (maphash (lambda (k v)
                   (when (or (null oldest-seq) (< (car v) oldest-seq))
                     (setq oldest-key k
                           oldest-seq (car v))))
                 company-reftex--citation-cache)
        (if oldest-key
            (remhash oldest-key company-reftex--citation-cache)
          (clrhash company-reftex--citation-cache)))))
  (when (> company-reftex--citation-cache-max-entries 0)
    (puthash key
             (list (cl-incf company-reftex--citation-cache-seq) sig entries)
             company-reftex--citation-cache)))

(defun company-reftex--filter-cached-citations (bibtype entries prefix)
  "Filter cached citation ENTRIES for BIBTYPE matching PREFIX."
  (if (company-reftex--blank-prefix-p prefix)
      (mapcar (lambda (item) (copy-sequence (aref item 0))) entries)
    (let* ((pfx-len (length prefix))
           (pfx-ascii (= pfx-len (string-bytes prefix)))
           (pfx-down (and pfx-ascii (downcase prefix)))
           (re (regexp-quote prefix))
           (has-string-search (fboundp 'string-search))
           (thebib-p (eq 'thebib bibtype))
           (caller-cfs (not (null case-fold-search))))
      (cl-loop for item in entries
               for raw = (aref item 1)
               for down = (aref item 2)
               for start = (max 0 (- (aref item 3) pfx-len))
               for cfs = (if thebib-p caller-cfs (aref item 4))
               when (cond
                     ((not cfs)
                      (if has-string-search
                          (string-search prefix raw start)
                        (let ((case-fold-search nil))
                          (string-match-p re raw start))))
                     ((and has-string-search pfx-ascii down)
                      (string-search pfx-down down start))
                     (t
                      (let ((case-fold-search t))
                        (string-match-p re raw start))))
               collect (copy-sequence (aref item 0))))))

(defun company-reftex-citation-candidates (prefix)
  "Find all citation candidates matching PREFIX."
  (when (buffer-file-name)
    (reftex-access-scan-info)
    (let ((source (company-reftex--citation-source)))
      (when source
        (let* ((bibtype (car source))
               (raw-files (cdr source))
               (files (if (listp raw-files) raw-files (list raw-files))))
          (if (not company-reftex-cache-citations)
              (let* ((re (if (company-reftex--blank-prefix-p prefix)
                             (company-reftex--all-entries-regexp bibtype)
                           (regexp-quote prefix)))
                     (candidates (company-reftex--extract-citation-entries
                                  bibtype files re)))
                (mapcar #'company-reftex--format-citation-candidate candidates))
            (let* ((cache-key (cons bibtype
                                    (mapcar (lambda (f)
                                              (if (bufferp f) f (expand-file-name f)))
                                            files)))
                   (sig (company-reftex--citation-signature bibtype files))
                   (cached (gethash cache-key company-reftex--citation-cache))
                   (entries
                    (if (and cached (equal (nth 1 cached) sig))
                        (progn
                          (setcar cached (cl-incf company-reftex--citation-cache-seq))
                          (nth 2 cached))
                      (let* ((pre-disk (mapcar #'company-reftex--disk-metadata files))
                             (raw-entries (company-reftex--extract-citation-entries
                                           bibtype files
                                           (company-reftex--all-entries-regexp bibtype)))
                             (formatted
                              (cl-loop for entry in raw-entries
                                       for raw = (or (cdr (assoc "&entry" entry)) "")
                                       for ascii-p = (= (length raw) (string-bytes raw))
                                       for cfs-cell = (assoc "&company-reftex-case-fold" entry)
                                       collect
                                       (vector
                                        (company-reftex--format-citation-candidate entry)
                                        raw
                                        (and ascii-p (downcase raw))
                                        (company-reftex--bib-body-start bibtype raw)
                                        (if cfs-cell
                                            (cdr cfs-cell)
                                          (not (null (default-value 'case-fold-search)))))))
                             (post-disk (mapcar #'company-reftex--disk-metadata files)))
                        (when (company-reftex--files-cacheable-p files pre-disk post-disk)
                          ;; Compute signature after extraction in case RefTeX
                          ;; opened and kept a temporary buffer for the file.
                          (company-reftex--citation-cache-put
                           cache-key
                           (company-reftex--citation-signature bibtype files)
                           formatted))
                        formatted))))
              (company-reftex--filter-cached-citations bibtype entries prefix))))))))

;;;###autoload
(defun company-reftex-citations (command &optional arg &rest _)
  "Company backend for LaTeX citations, powered by reftex.
For more information on COMMAND and ARG see `company-backends'."
  (interactive (list 'interactive))
  (cl-case command
    (interactive (company-begin-backend 'company-reftex-citations))
    (prefix (company-reftex-prefix company-reftex-citations-regexp))
    (candidates (company-reftex-citation-candidates arg))
    (annotation (when company-reftex-annotate-citations
                  (concat
                   (unless company-tooltip-align-annotations " -> ")
                   (get-text-property 0 'reftex-annotation arg))))))



;; Labels

(defun company-reftex-label-candidates (prefix)
  "Find all label candidates matching PREFIX."
  (when (buffer-file-name)
    (cond
     ((eq company-reftex-labels-rescan 'one)
      (reftex-parse-one))
     ((eq company-reftex-labels-rescan 'all)
      (reftex-parse-all))
     ((functionp company-reftex-labels-rescan)
      (funcall company-reftex-labels-rescan)
      (unless (and reftex-docstruct-symbol
                   (boundp reftex-docstruct-symbol)
                   (symbol-value reftex-docstruct-symbol))
        (unless (and reftex-docstruct-symbol (boundp reftex-docstruct-symbol))
          (setq reftex-docstruct-symbol nil))
        (reftex-access-scan-info)))
     (t
      (reftex-access-scan-info)))
    (cl-loop for entry in (symbol-value reftex-docstruct-symbol)
             if (and (stringp (car entry)) (string-prefix-p prefix (car entry)))
             collect
             (company-reftex-annotate (car entry) (cl-caddr entry)))))

;;;###autoload
(defun company-reftex-labels (command &optional arg &rest _)
  "Company backend for LaTeX labels, powered by reftex.
For more information on COMMAND and ARG see `company-backends'."
  (interactive (list 'interactive))
  (cl-case command
    (interactive (company-begin-backend 'company-reftex-labels))
    (prefix (company-reftex-prefix company-reftex-labels-regexp))
    (candidates (company-reftex-label-candidates arg))
    (annotation (when company-reftex-annotate-labels
                  (concat
                   (unless company-tooltip-align-annotations " -> ")
                   (get-text-property 0 'reftex-annotation arg))))))

(provide 'company-reftex)

;;; company-reftex.el ends here
