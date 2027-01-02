;;; lispm-agent-ui-scenarios.el --- Settings and menus  -*- lexical-binding: t; -*-

;; Copyright (C) 2027  Ryan.K
;; SPDX-License-Identifier: AGPL-3.0-or-later
;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Exercise the real setup form and both kinds of menu in a private Emacs.
;; For the modal menu supply input at the event reader, after the child
;; frame has opened.  Capture the child itself, since X exports one frame.

;;; Code:

(require 'ert)
(require 'lispm-backend-form)
(require 'lispm-chat)
(require 'lispm-chat-commands)
(require 'lispm-desktop-automation-input)
(require 'lispm-desktop-visual)
(require 'lispm-ui-menu)

(declare-function lispm-agent-visual--open "lispm-agent-visual" (role))

(ert-deftest lispm-agent-workflow-model-setup ()
  "Reveal the server address, reject a duplicate provider and cancel safely."
  :tags '(lispm-visual)
  (let* ((lispm-secret-available-functions nil)
         (lispm-backends '((demo :api anthropic :model "mini" :key-source none
                                 :url "https://studio.invalid")))
         (original (copy-tree lispm-backends))
         (form (lispm-model-setup-form)))
    (unwind-protect
        (progn
          (lispm-backend-form-show form)
          (setq-local mode-line-format nil cursor-type nil)
          (should (equal (lispm-ui-form-value 'model) "mini"))
          (should-not (assq 'url (lispm-ui-form-widgets)))
          (let ((provider (lispm-desktop-visual-capture "provider")))
            (lispm-model-setup-form-toggle-address)
            (should (assq 'url (lispm-ui-form-widgets)))
            (lispm-desktop-visual-wait-for-text "https://studio.invalid")
            (let ((address (lispm-desktop-visual-capture "address")))
              (lispm-desktop-visual-compare provider address :min 32 :max nil)
              (lispm-ui-form-set 'provider 'custom)
              (lispm-model-setup-form--select-provider 'custom)
              (should (assq 'name (lispm-ui-form-widgets)))
              (should (string-empty-p (or (lispm-ui-form-value 'model) "")))
              (lispm-ui-form-set 'name "demo" 'url "https://sample.invalid" 'model "example")
              (let ((custom (lispm-desktop-visual-capture "custom")))
                (lispm-desktop-visual-compare address custom :min 32 :max nil)
                (should-error (lispm-ui-form-submit) :type 'user-error)
                (should (string-match-p "already a backend" (alist-get 'name (lispm-ui-form-errors))))
                (lispm-desktop-visual-compare
                 custom (lispm-desktop-visual-capture "invalid") :min 8 :max nil))))
          (lispm-ui-form-cancel)
          (should-not (buffer-live-p form))
          (should (equal lispm-backends original)))
      (when (buffer-live-p form) (kill-buffer form)))))

(defun lispm-agent-visual--popup (parent)
  "Find the visible menu child of PARENT, excluding its shadow."
  (seq-find (lambda (frame)
              (and (eq (frame-parent frame) parent)
                   (eq (frame-visible-p frame) t)
                   (frame-parameter frame 'lispm-ui-popup-buffer)))
            (frame-list)))

(defun lispm-agent-visual--choose-effort (events)
  "Drive the real effort menu with EVENTS, recording each named state."
  (let ((parent (selected-frame))
        (last-input-event ?\r)
        previous)
    (cl-letf (((symbol-function 'lispm-ui-modal-read)
               (lambda (&optional _timeout)
                 (should events)
                 (pcase-let* ((`(,name . ,key) (pop events))
                              (popup (lispm-agent-visual--popup parent)))
                   (should popup)
                   (when name
                     (let ((shot (lispm-desktop-visual-capture name :window popup)))
                       (when previous
                         (lispm-desktop-visual-compare previous shot :min 16 :max nil))
                       (setq previous shot)))
                   key))))
      (lispm-session-set-effort lispm-chat-agent))
    (should-not events)
    (should-not (lispm-agent-visual--popup parent))))

(ert-deftest lispm-agent-workflow-effort-popup ()
  "Check menu highlighting, dismissal, committed effort and draft survival."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'strategist)
  (lispm-desktop-automation-type "Unsent plan")
  (should (lispm-ui-popup-available-p))
  (let ((before (lispm-desktop-visual-capture "draft")))
    (lispm-agent-visual--choose-effort '(("opened" . down) ("moved" . escape)))
    (should (equal (lispm-agent-effort* lispm-chat-agent) "high"))
    (lispm-desktop-visual-compare before (lispm-desktop-visual-capture "dismissed"))
    (lispm-agent-visual--choose-effort '((nil . down) (nil . return)))
    (should (equal (lispm-agent-effort* lispm-chat-agent) "medium"))
    (lispm-desktop-visual-wait-for-text "effort: medium")
    (should (equal (lispm-chat--input) "Unsent plan"))
    (lispm-desktop-visual-compare
     before (lispm-desktop-visual-capture "confirmed") :min 16 :max nil)))

(ert-deftest lispm-agent-workflow-command-menu ()
  "Navigate slash commands and narrow the list without sending anything."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'navigator)
  (lispm-desktop-automation-type "/")
  (let ((opened (lispm-desktop-visual-capture "commands"))
        (menu (lispm-chat--menu)))
    (should (> (length menu) 2))
    (should (equal (lispm-chat--menu-command menu) (caar menu)))
    (lispm-desktop-automation-key "C-n")
    (should (equal (lispm-chat--menu-command menu) (car (nth 1 menu))))
    (lispm-desktop-visual-compare
     opened (lispm-desktop-visual-capture "next") :min 8 :max nil)
    (lispm-desktop-automation-key "C-p")
    (lispm-desktop-visual-compare opened (lispm-desktop-visual-capture "previous"))
    (lispm-desktop-automation-type "eff")
    (should (equal (lispm-chat--menu-command (lispm-chat--menu)) "effort"))
    (should (equal (lispm-chat--input) "/eff"))
    (lispm-desktop-visual-compare
     opened (lispm-desktop-visual-capture "filtered") :min 16 :max nil)))

(provide 'lispm-agent-ui-scenarios)
;;; lispm-agent-ui-scenarios.el ends here
