;;; company-reftex-test.el --- ERT tests for company-reftex -*- lexical-binding: t; -*-

;;; Commentary:

;; Run with:
;;   emacs -Q --batch -L . -L <company-dir> -L <s-dir> [-L <auctex-dir>] \
;;     -l test/company-reftex-test.el -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'cl-lib)
(require 'reftex)
(require 'reftex-parse)
(require 'company-reftex)

(defmacro company-reftex-test--with-latex-buffer (content &rest body)
  "Create a temp `latex-mode' + `reftex-mode' buffer with CONTENT and run BODY."
  (declare (indent 1))
  `(with-temp-buffer
     (latex-mode)
     (reftex-mode 1)
     (insert ,content)
     ,@body))

(ert-deftest company-reftex-prefix-labels-basic ()
  (company-reftex-test--with-latex-buffer "See \\ref{sec:intro"
    (should (equal (company-reftex-labels 'prefix) "sec:intro")))
  (company-reftex-test--with-latex-buffer "See \\eqref{eq:1"
    (should (equal (company-reftex-labels 'prefix) "eq:1")))
  (company-reftex-test--with-latex-buffer "See \\ref{sec:intro} and prose"
    (should-not (company-reftex-labels 'prefix)))
  (company-reftex-test--with-latex-buffer "% comment line"
    (should-not (company-reftex-labels 'prefix))))

(ert-deftest company-reftex-prefix-citations-basic ()
  (company-reftex-test--with-latex-buffer "See \\cite{smith20"
    (should (equal (company-reftex-citations 'prefix) "smith20")))
  (company-reftex-test--with-latex-buffer "See \\citep[p.~4]{key1,smith20"
    (should (equal (company-reftex-citations 'prefix) "smith20")))
  (company-reftex-test--with-latex-buffer "See \\cite{smith20} and prose"
    (should-not (company-reftex-citations 'prefix))))

(ert-deftest company-reftex-prefix-multiline-citation ()
  (company-reftex-test--with-latex-buffer
      "See \\cite[see e.g.\n  page 42]{smith20"
    (let ((company-reftex-max-lookback 500))
      (should (equal (company-reftex-citations 'prefix) "smith20")))
    (let ((company-reftex-max-lookback 'line))
      (should-not (company-reftex-citations 'prefix)))
    (let ((company-reftex-max-lookback nil))
      (should (equal (company-reftex-citations 'prefix) "smith20")))))

(ert-deftest company-reftex-prefix-lookback-limit ()
  (company-reftex-test--with-latex-buffer
      (concat "\\cite[" (make-string 100 ?x) "]{smith20")
    (let ((company-reftex-max-lookback 50))
      (should-not (company-reftex-citations 'prefix)))
    (let ((company-reftex-max-lookback 500))
      (should (equal (company-reftex-citations 'prefix) "smith20")))))

(ert-deftest company-reftex-prefix-lookback-edge-cases ()
  "Verify negative, zero, exact-boundary, and narrowed lookback bounds."
  (company-reftex-test--with-latex-buffer "See \\ref{abc"
    ;; "\\ref{abc" is 8 characters long.
    (let ((company-reftex-max-lookback 8))
      (should (equal (company-reftex-labels 'prefix) "abc")))
    (let ((company-reftex-max-lookback 7))
      (should-not (company-reftex-labels 'prefix)))
    ;; Zero and negative values must not error.
    (let ((company-reftex-max-lookback 0))
      (should-not (company-reftex-labels 'prefix)))
    (let ((company-reftex-max-lookback -1))
      (should-not (company-reftex-labels 'prefix)))
    ;; Narrowing respects buffer restriction.
    (save-restriction
      (narrow-to-region (- (point) 7) (point))
      (let ((company-reftex-max-lookback 500))
        (should-not (company-reftex-labels 'prefix))))
    (save-restriction
      (narrow-to-region (- (point) 8) (point))
      (let ((company-reftex-max-lookback 500))
        (should (equal (company-reftex-labels 'prefix) "abc"))))))

(ert-deftest company-reftex-prefix-requires-reftex-and-latex-mode ()
  (with-temp-buffer
    (fundamental-mode)
    (insert "\\ref{sec:intro")
    (should-not (company-reftex-labels 'prefix)))
  (with-temp-buffer
    (latex-mode)
    (reftex-mode -1)
    (insert "\\ref{sec:intro")
    (should-not (company-reftex-labels 'prefix))))

(ert-deftest company-reftex-auctex-14-derived-mode-compat ()
  "Verify `company-reftex-prefix' works under AUCTeX `LaTeX-mode' when available."
  (skip-unless (locate-library "tex-site"))
  (require 'tex-site)
  (require 'latex)
  (with-temp-buffer
    (LaTeX-mode)
    (reftex-mode 1)
    (should (derived-mode-p 'latex-mode))
    (insert "See \\ref{sec:auctex")
    (should (equal (company-reftex-labels 'prefix) "sec:auctex"))
    (erase-buffer)
    (insert "See \\cite{einstein")
    (should (equal (company-reftex-citations 'prefix) "einstein"))))

(defmacro company-reftex-test--with-temp-dir (dir-var &rest body)
  "Bind DIR-VAR to a fresh temporary directory, evaluate BODY, then delete it."
  (declare (indent 1))
  `(let ((,dir-var (make-temp-file "company-reftex-test-" t)))
     (unwind-protect
         (progn ,@body)
       (delete-directory ,dir-var t))))

(ert-deftest company-reftex-labels-non-file-buffer ()
  "Non-file buffers return nil instead of signaling RefTeX errors."
  (company-reftex-test--with-latex-buffer "\\label{sec:a}\n\\ref{sec:"
    (should-not (company-reftex-labels 'candidates "sec:"))))

(ert-deftest company-reftex-labels-default-no-forced-rescan ()
  "Default `company-reftex-labels-rescan' nil scans once and does not re-parse."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (inhibit-message t)
           (parse-calls 0)
           buf)
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\section{Intro}\\label{sec:intro}\n"
                "\\section{Methods}\\label{sec:methods}\n"
                "\\end{document}\n"))
      (unwind-protect
          (progn
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (let ((company-reftex-labels-rescan nil)
                    (orig-do-parse (symbol-function 'reftex-do-parse)))
                (cl-letf (((symbol-function 'reftex-do-parse)
                           (lambda (&rest args)
                             (cl-incf parse-calls)
                             (apply orig-do-parse args))))
                  (let ((cands1 (company-reftex-labels 'candidates "sec:")))
                    (should (equal (sort (mapcar #'substring-no-properties cands1) #'string<)
                                   '("sec:intro" "sec:methods")))
                    (should (= parse-calls 1)))
                  ;; Subsequent calls must NOT re-parse the document
                  (let ((cands2 (company-reftex-labels 'candidates "sec:in")))
                    (should (equal (mapcar #'substring-no-properties cands2)
                                   '("sec:intro")))
                    (should (= parse-calls 1)))))))
        (when (buffer-live-p buf)
          (kill-buffer buf))))))

(ert-deftest company-reftex-labels-rescan-options ()
  "Verify `one', `all', cold-start, and custom function rescan modes."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (inhibit-message t)
           buf)
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\section{Intro}\\label{sec:intro}\n"
                "\\end{document}\n"))
      (unwind-protect
          (progn
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              ;; Cold-start with `one' works without prior scan
              (let ((company-reftex-labels-rescan 'one))
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-labels 'candidates "sec:"))
                               '("sec:intro"))))
              ;; Add a new label without saving
              (goto-char (point-min))
              (search-forward "\\end{document}")
              (beginning-of-line)
              (insert "\\section{Added}\\label{sec:added}\n")
              ;; Default nil uses cached docstruct
              (let ((company-reftex-labels-rescan nil))
                (should-not (member "sec:added"
                                    (mapcar #'substring-no-properties
                                            (company-reftex-labels 'candidates "sec:")))))
              ;; Mode `all' rescans and finds the new label
              (let ((company-reftex-labels-rescan 'all))
                (should (member "sec:added"
                                (mapcar #'substring-no-properties
                                        (company-reftex-labels 'candidates "sec:")))))
              ;; Mode `one' invokes `reftex-parse-one'
              (let ((one-called nil)
                    (company-reftex-labels-rescan 'one))
                (cl-letf (((symbol-function 'reftex-parse-one)
                           (lambda () (setq one-called t))))
                  (company-reftex-labels 'candidates "sec:")
                  (should one-called)))
              ;; Custom function mode handles nil docstruct and unbound symbol
              (let* ((custom-called 0)
                     (company-reftex-labels-rescan (lambda () (cl-incf custom-called))))
                (set reftex-docstruct-symbol nil)
                (let ((cands (company-reftex-labels 'candidates "sec:")))
                  (should (= custom-called 1))
                  (should (member "sec:added"
                                  (mapcar #'substring-no-properties cands))))
                (setq-local reftex-docstruct-symbol (make-symbol "unbound-docstruct"))
                (let ((cands (company-reftex-labels 'candidates "sec:")))
                  (should (= custom-called 2))
                  (should (member "sec:added"
                                  (mapcar #'substring-no-properties cands)))))))
        (when (buffer-live-p buf)
          (set-buffer-modified-p nil)
          (kill-buffer buf))))))

(ert-deftest company-reftex-labels-multifile ()
  "Verify multi-file label completion initializes once across chapters."
  (company-reftex-test--with-temp-dir dir
    (let* ((main-file (expand-file-name "main.tex" dir))
           (ch1-file (expand-file-name "ch1.tex" dir))
           (ch2-file (expand-file-name "ch2.tex" dir))
           (inhibit-message t)
           mbuf cbuf)
      (with-temp-file main-file
        (insert "\\documentclass{book}\n\\begin{document}\n"
                "\\include{ch1}\n\\include{ch2}\n\\end{document}\n"))
      (with-temp-file ch1-file
        (insert "\\chapter{One}\\label{ch:one}\n"))
      (with-temp-file ch2-file
        (insert "\\chapter{Two}\\label{ch:two}\n"))
      (unwind-protect
          (progn
            (setq mbuf (find-file-noselect main-file))
            (setq cbuf (find-file-noselect ch1-file))
            (with-current-buffer cbuf
              (latex-mode)
              (setq-local TeX-master "main")
              (reftex-mode 1)
              (let ((company-reftex-labels-rescan nil))
                (let ((cands (mapcar #'substring-no-properties
                                     (company-reftex-labels 'candidates "ch:"))))
                  (should (equal (sort cands #'string<) '("ch:one" "ch:two")))))))
        (dolist (b (list cbuf mbuf))
          (when (buffer-live-p b)
            (kill-buffer b)))))))

(defun company-reftex-test--candidates-equal-p (a b)
  "Compare candidate lists A and B including nested `reftex-annotation' properties."
  (and (= (length a) (length b))
       (cl-every
        (lambda (ca cb)
          (and (equal-including-properties ca cb)
               (equal-including-properties
                (get-text-property 0 'reftex-annotation ca)
                (get-text-property 0 'reftex-annotation cb))))
        a b)))

(ert-deftest company-reftex-citations-non-file-buffer ()
  "Non-file buffers return nil instead of signaling RefTeX errors."
  (company-reftex-test--with-latex-buffer "\\cite{foo"
    (should-not (company-reftex-citations 'candidates "foo"))))

(ert-deftest company-reftex-citations-cache-hit-and-parity ()
  "Verify citation cache matches uncached behavior (including annotations)."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (bib-file (expand-file-name "refs.bib" dir))
           (inhibit-message t)
           (extract-calls 0)
           buf)
      (with-temp-file bib-file
        (insert "@article{einstein1905,\n"
                "  author = {Albert Einstein and Nathan Rosen},\n"
                "  title = {On the Electrodynamics of Moving Bodies},\n"
                "  year = {1905}\n"
                "}\n\n"
                "@book{knuth1984,\n"
                "  author = {Donald E. Knuth},\n"
                "  title = {The TeXbook},\n"
                "  year = {1984}\n"
                "}\n"))
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n\\bibliography{refs}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              (let* ((uncached-all
                      (let ((company-reftex-cache-citations nil))
                        (company-reftex-citations 'candidates "")))
                     (uncached-space
                      (let ((company-reftex-cache-citations nil))
                        (company-reftex-citations 'candidates " ")))
                     (uncached-newline
                      (let ((company-reftex-cache-citations nil))
                        (company-reftex-citations 'candidates "\n  ")))
                     (uncached-author
                      (let ((company-reftex-cache-citations nil))
                        (company-reftex-citations 'candidates "Knuth")))
                     (uncached-title
                      (let ((company-reftex-cache-citations nil))
                        (company-reftex-citations 'candidates "Electrodynamics")))
                     (orig-extract (symbol-function 'reftex-extract-bib-entries)))
                (should (company-reftex-test--candidates-equal-p uncached-all uncached-space))
                (should (company-reftex-test--candidates-equal-p uncached-all uncached-newline))
                (cl-letf (((symbol-function 'reftex-extract-bib-entries)
                           (lambda (&rest args)
                             (cl-incf extract-calls)
                             (apply orig-extract args))))
                  (let ((company-reftex-cache-citations t))
                    ;; First call populates cache
                    (let ((c1 (company-reftex-citations 'candidates "")))
                      (should (company-reftex-test--candidates-equal-p c1 uncached-all))
                      (should (= extract-calls 1)))
                    ;; Subsequent calls hit cache, including whitespace-only prefixes
                    (should (company-reftex-test--candidates-equal-p
                             (company-reftex-citations 'candidates " ") uncached-all))
                    (should (company-reftex-test--candidates-equal-p
                             (company-reftex-citations 'candidates "\t\n ") uncached-all))
                    (should (company-reftex-test--candidates-equal-p
                             (company-reftex-citations 'candidates "Knuth") uncached-author))
                    (should (company-reftex-test--candidates-equal-p
                             (company-reftex-citations 'candidates "Electrodynamics") uncached-title))
                    (should (company-reftex-test--candidates-equal-p
                             (company-reftex-citations 'candidates "1984") uncached-author))
                    (should (equal (company-reftex-citations 'candidates "nonexistent") nil))
                    (should (= extract-calls 1))
                    ;; Mutating a returned candidate must not pollute cached entries
                    (let ((mut (company-reftex-citations 'candidates "Knuth")))
                      (put-text-property 0 1 'reftex-annotation "MUTATED" (car mut)))
                    (should (company-reftex-test--candidates-equal-p
                             (company-reftex-citations 'candidates "Knuth") uncached-author))
                    ;; Changing annotation format invalidates cache
                    (let ((company-reftex-annotate-citations "%a (%y)"))
                      (let ((c-fmt (company-reftex-citations 'candidates "knuth")))
                        (should (= extract-calls 2))
                        (should (equal (substring-no-properties
                                        (get-text-property 0 'reftex-annotation (car c-fmt)))
                                       "Donald Knuth (1984)"))))
                    ;; Changing RefTeX formatting variables invalidates cache
                    (let ((company-reftex-annotate-citations "%a")
                          (reftex-cite-punctuation '(", " " / " " et al.")))
                      (let ((c-punc (company-reftex-citations 'candidates "einstein")))
                        (should (= extract-calls 3))
                        (should (equal (substring-no-properties
                                        (get-text-property 0 'reftex-annotation (car c-punc)))
                                       "Albert Einstein / Nathan Rosen"))))
                    (let ((company-reftex-annotate-citations "%l")
                          (reftex-comment-citations t)
                          (reftex-cite-comment-format " %% %t"))
                      (let ((c-comm (company-reftex-citations 'candidates "knuth")))
                        (should (= extract-calls 4))
                        (should (string-match-p "knuth1984"
                                                (get-text-property 0 'reftex-annotation (car c-comm))))))
                    ;; Changing ONLY `reftex-use-fonts' must invalidate cache
                    ;; (warm first under identical settings so only font flag changes)
                    (let ((reftex-use-fonts t))
                      (company-reftex-citations 'candidates "knuth"))
                    (let ((before-font extract-calls)
                          (reftex-use-fonts nil))
                      (let ((uncached-nofont
                             (let ((company-reftex-cache-citations nil))
                               (company-reftex-citations 'candidates "knuth")))
                            (cached-nofont
                             (company-reftex-citations 'candidates "knuth")))
                        (should (= extract-calls (+ before-font 2)))
                        (should (company-reftex-test--candidates-equal-p
                                 cached-nofont uncached-nofont))
                        (should-not (text-properties-at
                                     0 (get-text-property 0 'reftex-annotation
                                                          (car cached-nofont))))))
                    ;; Changing sort order invalidates cache
                    (let ((reftex-sort-bibtex-matches 'year))
                      (let ((c-year (mapcar #'substring-no-properties
                                            (company-reftex-citations 'candidates ""))))
                        (should (equal c-year '("einstein1905" "knuth1984")))))
                    ;; Clearing cache forces re-extraction
                    (let ((before-clear extract-calls))
                      (company-reftex-clear-citation-cache)
                      (company-reftex-citations 'candidates "einstein")
                      (should (= extract-calls (1+ before-clear)))))))))
        (company-reftex-clear-citation-cache)
        (dolist (f (list tex-file bib-file))
          (let ((b (find-buffer-visiting f)))
            (when (buffer-live-p b)
              (kill-buffer b))))))))

(ert-deftest company-reftex-citations-single-line-and-special-entries ()
  "Regression test for single-line entries with trailing spaces/comments, @string, @comment, crossref."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (bib-file (expand-file-name "tricky.bib" dir))
           (inhibit-message t)
           buf)
      (with-temp-file bib-file
        (insert "% leading comment (paren) {brace}\n"
                "@string{J = \"Journal\"}\n"
                "@comment{ignored entry}\n"
                "@c{ignored c entry}\n"
                "@article{Alpha,title={Foo}}  \n"
                "@article{Beta,title={Bar}}\n"
                "@article{Gamma,title={Baz}} % comment {with brace}\n"
                "@inproceedings{Eps,\n"
                "  author = {E. Epsilon},\n"
                "  title = {With Crossref},\n"
                "  crossref = {Proc2020}\n"
                "}\n"
                "@proceedings{Proc2020,\n"
                "  booktitle = {Proceedings 2020},\n"
                "  year = {2020}\n"
                "}\n"))
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n\\bibliography{tricky}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              (let ((company-reftex-annotate-citations "%t %b"))
                (dolist (pfx '("" "Alpha" "Beta" "Gamma" "Eps" "Proc2020"
                               "article" "art" "article{" "inproceedings" "proceedings"))
                  (let ((uncached (let ((company-reftex-cache-citations nil))
                                    (company-reftex-citations 'candidates pfx)))
                        (cached (let ((company-reftex-cache-citations t))
                                  (company-reftex-citations 'candidates pfx))))
                    (should (company-reftex-test--candidates-equal-p cached uncached))))
                ;; Entry-type header alone must not match
                (should-not (let ((company-reftex-cache-citations t))
                              (company-reftex-citations 'candidates "article")))
                (let ((all-keys (sort (mapcar #'substring-no-properties
                                              (let ((company-reftex-cache-citations t))
                                                (company-reftex-citations 'candidates "")))
                                      #'string<)))
                  (should (equal all-keys '("Alpha" "Beta" "Eps" "Gamma" "Proc2020")))))))
        (company-reftex-clear-citation-cache)
        (dolist (f (list tex-file bib-file))
          (let ((b (find-buffer-visiting f)))
            (when (buffer-live-p b)
              (kill-buffer b))))))))

(ert-deftest company-reftex-citations-buffer-local-case-fold-parity ()
  "Verify cached search matches RefTeX's buffer-local `case-fold-search' semantics."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (bib-file (expand-file-name "refs.bib" dir))
           (inhibit-message t)
           buf bib-buf)
      (with-temp-file bib-file
        (insert "@article{Beta,\n  author = {Bob Beta},\n  title = {Case Test},\n  year = {2020}\n}\n"))
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n\\bibliography{refs}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq bib-buf (find-file-noselect bib-file))
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer bib-buf
              (setq-local case-fold-search t))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (setq-local case-fold-search nil)
              (reftex-access-scan-info)
              ;; .tex has case-fold-search nil, .bib has case-fold-search t:
              ;; both uncached and cached must match "beta" against "Beta".
              (let ((uncached (let ((company-reftex-cache-citations nil))
                                (company-reftex-citations 'candidates "beta")))
                    (cached (let ((company-reftex-cache-citations t))
                              (company-reftex-citations 'candidates "beta"))))
                (should (= (length uncached) 1))
                (should (company-reftex-test--candidates-equal-p cached uncached)))
              ;; Now set case-fold-search nil in the .bib buffer:
              ;; cache must invalidate and match case-sensitively.
              (with-current-buffer bib-buf
                (setq-local case-fold-search nil))
              (let ((uncached (let ((company-reftex-cache-citations nil))
                                (company-reftex-citations 'candidates "beta")))
                    (cached (let ((company-reftex-cache-citations t))
                              (company-reftex-citations 'candidates "beta"))))
                (should-not uncached)
                (should-not cached))
              (should (= (length (let ((company-reftex-cache-citations t))
                                   (company-reftex-citations 'candidates "Beta")))
                         1))))
        (company-reftex-clear-citation-cache)
        (dolist (b (list buf bib-buf))
          (when (buffer-live-p b)
            (kill-buffer b)))))))

(ert-deftest company-reftex-citations-temp-buffer-hook-and-unicode-case-fold ()
  "Verify temp-buffer `case-fold-search' hooks and Unicode case folding match RefTeX."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (bib-file (expand-file-name "refs.bib" dir))
           (inhibit-message t)
           buf)
      (with-temp-file bib-file
        (insert "@article{Smith,\n  title = {Hello ς World}\n}\n"))
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n\\bibliography{refs}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              ;; Unicode case folding: Greek sigma (σ) matches final sigma (ς)
              (let ((reftex-keep-temporary-buffers nil))
                (let ((uncached (let ((company-reftex-cache-citations nil))
                                  (company-reftex-citations 'candidates "σ")))
                      (cached (let ((company-reftex-cache-citations t))
                                (company-reftex-citations 'candidates "σ"))))
                  (should (= (length uncached) 1))
                  (should (company-reftex-test--candidates-equal-p cached uncached))))
              ;; Temp buffer hook setting case-fold-search nil must be preserved
              (let ((reftex-keep-temporary-buffers nil)
                    (reftex-initialize-temporary-buffers
                     (list (lambda () (setq-local case-fold-search nil)))))
                (let ((uncached (let ((company-reftex-cache-citations nil))
                                  (company-reftex-citations 'candidates "smith")))
                      (cached (let ((company-reftex-cache-citations t))
                                (company-reftex-citations 'candidates "smith"))))
                  (should-not uncached)
                  (should-not cached))
                (let ((uncached (let ((company-reftex-cache-citations nil))
                                  (company-reftex-citations 'candidates "Smith")))
                      (cached (let ((company-reftex-cache-citations t))
                                (company-reftex-citations 'candidates "Smith"))))
                  (should (= (length uncached) 1))
                  (should (company-reftex-test--candidates-equal-p cached uncached))))))
        (company-reftex-clear-citation-cache)
        (dolist (f (list tex-file bib-file))
          (let ((b (find-buffer-visiting f)))
            (when (buffer-live-p b)
              (kill-buffer b))))))))

(ert-deftest company-reftex-citations-narrowing-invalidation ()
  "Verify narrowing and widening a bibliography buffer invalidates the cache."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (bib-file (expand-file-name "refs.bib" dir))
           (inhibit-message t)
           buf bib-buf split-pos)
      (with-temp-file bib-file
        (insert "@article{first2020,\n  title = {First}\n}\n\n"
                "@article{second2021,\n  title = {Second}\n}\n"))
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n\\bibliography{refs}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq bib-buf (find-file-noselect bib-file))
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer bib-buf
              (goto-char (point-min))
              (search-forward "@article{second2021")
              (beginning-of-line)
              (setq split-pos (point))
              (narrow-to-region (point-min) split-pos))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              (let ((company-reftex-cache-citations t))
                ;; Narrowed to first entry only
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-citations 'candidates ""))
                               '("first2020")))
                ;; Widen -> second entry must appear
                (with-current-buffer bib-buf (widen))
                (should (equal (sort (mapcar #'substring-no-properties
                                             (company-reftex-citations 'candidates ""))
                                     #'string<)
                               '("first2020" "second2021")))
                ;; Re-narrow -> second entry must disappear
                (with-current-buffer bib-buf
                  (narrow-to-region (point-min) split-pos))
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-citations 'candidates ""))
                               '("first2020"))))))
        (company-reftex-clear-citation-cache)
        (dolist (b (list buf bib-buf))
          (when (buffer-live-p b)
            (kill-buffer b)))))))

(ert-deftest company-reftex-citations-cache-invalidation-on-edit ()
  "Verify cache invalidation on disk edit, symlink target edit, unsaved edit, and buffer kill/reopen."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (real-bib (expand-file-name "real.bib" dir))
           (link-bib (expand-file-name "refs.bib" dir))
           (inhibit-message t)
           buf)
      (with-temp-file real-bib
        (insert "@article{alpha2020,\n"
                "  author = {Alpha Author},\n"
                "  title = {First Paper},\n"
                "  year = {2020}\n"
                "}\n"))
      (make-symbolic-link real-bib link-bib)
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n\\bibliography{refs}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              (let ((company-reftex-cache-citations t)
                    (reftex-keep-temporary-buffers nil))
                ;; Initial read through symlink (no live .bib buffer kept)
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-citations 'candidates ""))
                               '("alpha2020")))
                ;; Modify symlink target on disk -> cache must invalidate
                (with-temp-file real-bib
                  (insert "@article{alpha2020,\n"
                          "  author = {Alpha Author},\n"
                          "  title = {First Paper},\n"
                          "  year = {2020}\n"
                          "}\n\n"
                          "@article{beta2021,\n"
                          "  author = {Beta Author},\n"
                          "  title = {Second Paper},\n"
                          "  year = {2021}\n"
                          "}\n"))
                (should (equal (sort (mapcar #'substring-no-properties
                                             (company-reftex-citations 'candidates ""))
                                     #'string<)
                               '("alpha2020" "beta2021")))
                ;; Unsaved edit in a live buffer visiting refs.bib
                (let ((bib-buf (find-file-noselect link-bib)))
                  (with-current-buffer bib-buf
                    (goto-char (point-max))
                    (insert "\n@article{gamma2022,\n"
                            "  author = {Gamma Author},\n"
                            "  title = {Third Paper},\n"
                            "  year = {2022}\n"
                            "}\n"))
                  (should (equal (sort (mapcar #'substring-no-properties
                                               (company-reftex-citations 'candidates ""))
                                       #'string<)
                                 '("alpha2020" "beta2021" "gamma2022")))
                  ;; Kill and reopen buffer with a different single unsaved edit
                  ;; (same modification tick, different buffer object)
                  (with-current-buffer bib-buf (set-buffer-modified-p nil))
                  (kill-buffer bib-buf)
                  (let ((bib-buf2 (find-file-noselect link-bib)))
                    (with-current-buffer bib-buf2
                      (goto-char (point-max))
                      (insert "\n@article{delta2023,\n"
                              "  author = {Delta Author},\n"
                              "  title = {Fourth Paper},\n"
                              "  year = {2023}\n"
                              "}\n"))
                    (should (equal (sort (mapcar #'substring-no-properties
                                                 (company-reftex-citations 'candidates ""))
                                         #'string<)
                                   '("alpha2020" "beta2021" "delta2023"))))))))
        (company-reftex-clear-citation-cache)
        (dolist (f (list tex-file link-bib real-bib))
          (let ((b (find-buffer-visiting f)))
            (when (buffer-live-p b)
              (with-current-buffer b (set-buffer-modified-p nil))
              (kill-buffer b))))))))

(ert-deftest company-reftex-citations-retained-buffer-external-edit ()
  "Verify retained .bib buffer handles declined vs accepted reread and `revert-buffer'."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (bib-file (expand-file-name "refs.bib" dir))
           (inhibit-message t)
           buf)
      (with-temp-file bib-file
        (insert "@article{orig2020,\n  title = {Original}\n}\n"))
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n\\bibliography{refs}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              (let ((company-reftex-cache-citations t)
                    (reftex-keep-temporary-buffers t))
                ;; Populates cache and keeps refs.bib buffer open
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-citations 'candidates ""))
                               '("orig2020")))
                (should (find-buffer-visiting bib-file))
                ;; Modify refs.bib externally with strictly newer mtime
                (with-temp-file bib-file
                  (insert "@article{orig2020,\n  title = {Original}\n}\n\n"
                          "@article{updated2025,\n  title = {Updated}\n}\n"))
                (set-file-times bib-file (time-add (current-time) 10))
                ;; Declining RefTeX's reread prompt must NOT cache stale data under new disk sig
                (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) nil)))
                  (should (equal (mapcar #'substring-no-properties
                                         (company-reftex-citations 'candidates ""))
                                 '("orig2020"))))
                ;; Next lookup when user accepts reread must pick up updated2025
                (cl-letf (((symbol-function 'y-or-n-p) (lambda (&rest _) t)))
                  (should (equal (sort (mapcar #'substring-no-properties
                                               (company-reftex-citations 'candidates ""))
                                       #'string<)
                                 '("orig2020" "updated2025"))))
                ;; Subsequent external edit + explicit revert-buffer invalidates cache
                (with-temp-file bib-file
                  (insert "@article{reverted2026,\n  title = {Reverted}\n}\n"))
                (set-file-times bib-file (time-add (current-time) 20))
                (with-current-buffer (find-buffer-visiting bib-file)
                  (revert-buffer t t))
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-citations 'candidates ""))
                               '("reverted2026"))))))
        (company-reftex-clear-citation-cache)
        (dolist (f (list tex-file bib-file))
          (let ((b (find-buffer-visiting f)))
            (when (buffer-live-p b)
              (with-current-buffer b (set-buffer-modified-p nil))
              (kill-buffer b))))))))

(ert-deftest company-reftex-citations-default-bibliography-and-eviction ()
  "Verify `reftex-default-bibliography' support and bounded LRU cache eviction."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "doc.tex" dir))
           (bib1 (expand-file-name "def1.bib" dir))
           (bib2 (expand-file-name "def2.bib" dir))
           (bib3 (expand-file-name "def3.bib" dir))
           (inhibit-message t)
           buf)
      (with-temp-file bib1 (insert "@article{d1,\n  title = {One}\n}\n"))
      (with-temp-file bib2 (insert "@article{d2,\n  title = {Two}\n}\n"))
      (with-temp-file bib3 (insert "@article{d3,\n  title = {Three}\n}\n"))
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n\\cite{}\n\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              (let ((company-reftex-cache-citations t)
                    (company-reftex--citation-cache-max-entries 2)
                    (reftex-keep-temporary-buffers nil))
                (let ((reftex-default-bibliography (list bib1)))
                  (should (equal (mapcar #'substring-no-properties
                                         (company-reftex-citations 'candidates ""))
                                 '("d1"))))
                (let ((reftex-default-bibliography (list bib2)))
                  (should (equal (mapcar #'substring-no-properties
                                         (company-reftex-citations 'candidates ""))
                                 '("d2"))))
                (should (= (hash-table-count company-reftex--citation-cache) 2))
                (let ((reftex-default-bibliography (list bib3)))
                  (should (equal (mapcar #'substring-no-properties
                                         (company-reftex-citations 'candidates ""))
                                 '("d3"))))
                ;; Cache size must stay bounded at max-entries (2)
                (should (= (hash-table-count company-reftex--citation-cache) 2))
                (should-not (gethash (list 'bib bib1) company-reftex--citation-cache)))))
        (company-reftex-clear-citation-cache)
        (when (buffer-live-p buf)
          (kill-buffer buf))))))

(ert-deftest company-reftex-citations-thebibliography ()
  "Verify caching and invalidation work for `thebibliography' environments."
  (company-reftex-test--with-temp-dir dir
    (let* ((tex-file (expand-file-name "thebib.tex" dir))
           (inhibit-message t)
           buf)
      (with-temp-file tex-file
        (insert "\\documentclass{article}\n\\begin{document}\n"
                "\\cite{}\n"
                "\\begin{thebibliography}{9}\n"
                "\\bibitem{lamport94} Leslie Lamport, LaTeX, 1994.\n"
                "\\end{thebibliography}\n"
                "\\end{document}\n"))
      (unwind-protect
          (progn
            (company-reftex-clear-citation-cache)
            (setq buf (find-file-noselect tex-file))
            (with-current-buffer buf
              (latex-mode)
              (reftex-mode 1)
              (reftex-access-scan-info)
              (let ((company-reftex-cache-citations t))
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-citations 'candidates "Lamport"))
                               '("lamport94")))
                ;; Edit buffer to add another bibitem without saving
                (goto-char (point-min))
                (search-forward "\\end{thebibliography}")
                (beginning-of-line)
                (insert "\\bibitem{mittelbach04} Frank Mittelbach, The LaTeX Companion, 2004.\n")
                (should (equal (mapcar #'substring-no-properties
                                       (company-reftex-citations 'candidates "Companion"))
                               '("mittelbach04"))))))
        (company-reftex-clear-citation-cache)
        (when (buffer-live-p buf)
          (with-current-buffer buf (set-buffer-modified-p nil))
          (kill-buffer buf))))))

(provide 'company-reftex-test)
;;; company-reftex-test.el ends here
