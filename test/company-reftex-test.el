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

(provide 'company-reftex-test)
;;; company-reftex-test.el ends here
