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

(provide 'company-reftex-test)
;;; company-reftex-test.el ends here
