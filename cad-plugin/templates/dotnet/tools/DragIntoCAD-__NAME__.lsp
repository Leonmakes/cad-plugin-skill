;;; Temporary use only. Run Verify.bat, then select the DLL in that folder.
(vl-load-com)
(setq __NAME__:version "__VERSION__")
;; folder, minimum release, target framework, MVID, maximum minor, content ID
(setq __NAME__:bands '(__BUILT_BANDS__))

(defun __NAME__:band (/ host dot major minor row result)
  (setq host (getvar "ACADVER"))   ; e.g. "23.1s (LMS Tech)"
  (if (setq dot (vl-string-search "." host))
    (progn
      (setq major (atoi host) minor (atoi (substr host (+ dot 2))))
      (foreach row __NAME__:bands
        (if (and (= major (atoi (cadr row))) (<= minor (nth 4 row))
                 (>= minor (atoi (substr (cadr row) (+ 2 (vl-string-search "." (cadr row)))))))
          (setq result row)))))
  result)

(defun __NAME__:same-path (a b)
  (and a b (= (strcase (vl-string-translate "/" "\\" a))
              (strcase (vl-string-translate "/" "\\" b)))))

;; The package check covers the DLL and resources. Here we check the selection.
(defun __NAME__:matches (path row / dir root f version mvid tfm digest)
  (and path (setq dir (vl-filename-directory path))
       (setq root (vl-filename-directory dir))
       (__NAME__:same-path path (findfile (strcat root "\\" (car row) "\\__NAME__.dll")))
       (setq f (open (strcat root "\\version.txt") "r"))
       (progn (setq version (read-line f)) (close f) (equal version __NAME__:version))
       (setq f (open (strcat dir "\\build-id.txt") "r"))
       (progn
         (setq mvid (read-line f) tfm (read-line f) digest (read-line f))
         (close f)
         (and (equal mvid (nth 3 row)) (equal tfm (caddr row)) (equal digest (nth 5 row))))))

;; The running DLL can have been loaded by the registry, NETLOAD or another drawing.
;; Missing probe = no evidence. A registered but broken probe must block a reload.
(defun __NAME__:probe (/ fn answer)
  (if (setq fn (car (atoms-family 0 (list (strcase "CADPLUGIN___NAME___IDENTITY")))))
    (progn
      (setq answer (vl-catch-all-apply fn nil))
      (if (eq (type answer) 'STR) answer 'invalid))))

(defun __NAME__:verified (answer row / marker path)
  (setq marker (strcat (nth 3 row) "|" (caddr row) "|" (nth 5 row) "|"))
  (if (and (eq (type answer) 'STR)
           (= marker (substr answer 1 (strlen marker)))
           (setq path (substr answer (1+ (strlen marker))))
           (__NAME__:matches path row))
    path))

;; A registered copy takes precedence, even outside the default install folder.
(defun __NAME__:installed (row / user machine key base)
  (setq user (vlax-user-product-key) machine (vlax-machine-product-key)
        key "\\Applications\\__NAME__" base (getenv "APPDATA"))
  (or (not user) (not machine) (= user "") (= machine "")
      (vl-registry-read (strcat "HKEY_CURRENT_USER\\" user key) "LOADER")
      (vl-registry-read (strcat "HKEY_LOCAL_MACHINE\\" machine key) "LOADER")
      (and base (/= base "")
           (findfile (strcat base "\\CadPlugins\\__NAME__\\" (car row) "\\__NAME__.dll")))))

(defun __NAME__:load (/ row answer active path)
  (cond
    ((not (setq row (__NAME__:band)))
     (princ "\n__NAME__: this package does not support this AutoCAD version."))
    ((setq answer (__NAME__:probe))
     (if (setq active (__NAME__:verified answer row))
       (princ (strcat "\n__NAME__: already loaded from " active "."))
       (princ "\n__NAME__: another copy may be active. Check __PREFIX__INFO and restart to switch.")))
    ((getcname "___PREFIX__INFO")
     (princ "\n__NAME__: command already exists. Check __PREFIX__INFO."))
    ((and (= 25 (atoi (cadr row))) (= "net10.0-windows" (caddr row)))
     (princ "\n__NAME__: use Install.bat for this build or get the net8 package."))
    ((vl-catch-all-apply '__NAME__:installed (list row))
     (princ "\n__NAME__: cannot rule out an installation. Restart AutoCAD or update with Install.bat."))
    ((not (setq path (getfiled (strcat "Select " (car row) "\\__NAME__.dll in the verified folder") "" "dll" 0)))
     (princ "\n__NAME__: cancelled."))
    ((not (__NAME__:matches path row))
     (princ "\n__NAME__: wrong DLL or package. Check the folder and drag again."))
    (T
     (command "_.NETLOAD" path)
     (setq answer (__NAME__:probe))
     (if (__NAME__:same-path path (__NAME__:verified answer row))
       (princ "\n__NAME__ loaded. Type __PREFIX__INFO for details.")
       (princ "\n__NAME__: load not confirmed. Check __PREFIX__INFO and trusted locations.")))))

(__NAME__:load)
(princ)
