;;; __NAME__.lsp
;;; Drag this file into the AutoCAD drawing area, then type __PREFIX__CIRCLES.
;;; Loading by drag-and-drop applies to the current drawing; see the delivery notes
;;; in the skill for loading it in every drawing.
;;;
;;; Encoding: the legacy LISP engine (AutoCAD 2020 and older, or LISPSYS=0) reads .lsp
;;; in the system ANSI code page (GBK on Simplified Chinese Windows); LISPSYS=1/2 in
;;; AutoCAD 2021+ reads UTF-8. Check the encoding before editing.

(vl-load-com)

;; Draw concentric circles on the current UCS plane. One command = one undo step.
(defun c:__PREFIX__CIRCLES (/ *error* app doc old-cmdecho pt r n i zdir ok)
  ;; COM is absent in accoreconsole; undo marks are then simply skipped.
  (if (setq app (vlax-get-acad-object))
    (setq doc (vla-get-ActiveDocument app)))

  ;; Always restore state, even after Esc.
  ;; Do not call (command ...) in a local *error* (AutoCAD 2015+); use command-s or COM.
  (defun *error* (msg)
    (if old-cmdecho (setvar "CMDECHO" old-cmdecho))
    (if doc (vla-EndUndoMark doc))
    (if (not (wcmatch (strcase msg) "*CANCEL*,*QUIT*,*BREAK*"))
      (princ (strcat "\n错误: " msg)))
    (princ))

  (setq old-cmdecho (getvar "CMDECHO"))
  (setvar "CMDECHO" 0)
  (if doc (vla-StartUndoMark doc))

  (if (and (setq pt (getpoint "\n圆心: "))
           (progn (initget 7) (setq r (getdist pt "\n最小半径: ")))   ; 7 = no Enter, no 0, no negative
           (progn (initget 7) (setq n (getint "\n个数: "))))
    (progn
      ;; entmake instead of (command "CIRCLE" ...): no OSNAP surprises, no
      ;; dependence on command names that Tianzheng or users may redefine.
      ;; CIRCLE center (10) is in OCS of its normal (210): take the UCS Z axis as normal.
      (setq zdir (trans '(0 0 1) 1 0 T)
            i 1
            ok 0)
      (repeat n
        (if (entmake (list '(0 . "CIRCLE")
                           (cons 10 (trans pt 1 zdir))
                           (cons 40 (* r i))
                           (cons 210 zdir)))
          (setq ok (1+ ok)))
        (setq i (1+ i)))
      (princ (strcat "\n已画 " (itoa ok) " 个圆"
                     (if (< ok n) (strcat "，" (itoa (- n ok)) " 个失败。") "。")))))

  (if doc (vla-EndUndoMark doc))
  (setvar "CMDECHO" old-cmdecho)
  (princ))

(princ "\n__NAME__ 已加载，输入 __PREFIX__CIRCLES。")
(princ)
