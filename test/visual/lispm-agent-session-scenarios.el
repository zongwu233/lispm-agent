;;; lispm-agent-session-scenarios.el --- Session and window visual checks  -*- lexical-binding: t; -*-

;; Copyright (C) 2027  Ryan.K
;; SPDX-License-Identifier: AGPL-3.0-or-later
;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Exercise live sessions in the private graphical test frame.  Only the
;; choice of a session file is supplied by the fixture when resuming.

;;; Code:

(require 'ert)
(require 'lispm-chat)
(require 'lispm-chat-view)
(require 'lispm-session)
(require 'lispm-transcript-reader)
(require 'lispm-desktop-automation-input)
(require 'lispm-desktop-visual)

(declare-function lispm-agent-visual--open "lispm-agent-visual" (role))

(defun lispm-agent-visual--resume (agent draft)
  "Resume AGENT in the current chat and check its unsent DRAFT."
  (let* ((file (buffer-file-name (lispm-agent-buffer agent)))
         (lispm-read-session-function (lambda (_prompt) (list :file file))))
    (lispm-chat-command lispm-chat-agent "/resume")
    (should (eq lispm-chat-agent agent))
    (should (eq (window-buffer) (lispm-agent-view agent)))
    (should (equal (lispm-chat--input) draft))
    (lispm-desktop-visual-wait-for-text (lispm-chat-rule))
    (lispm-desktop-visual-wait-for-text draft)))

(ert-deftest lispm-agent-workflow-session-switch ()
  "Resume two sessions in place without sharing drafts or effort settings."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'writer)
  (lispm-desktop-automation-type "Review the outline")
  (let ((writer lispm-chat-agent)
        (window (selected-window))
        (first (lispm-desktop-visual-capture "writer")))
    (lispm-agent-visual--open 'editor)
    (should (string-empty-p (lispm-chat--input)))
    (lispm-use-effort lispm-chat-agent "low")
    (lispm-desktop-automation-type "Check the appendix")
    (lispm-desktop-visual-wait-for-text "effort: low")
    (let ((editor lispm-chat-agent)
          (second (lispm-desktop-visual-capture "editor")))
      (lispm-desktop-visual-compare first second :min 32 :max nil)
      (lispm-agent-visual--resume writer "Review the outline")
      (should (eq window (selected-window)))
      (lispm-desktop-visual-wait-for-text "effort: high")
      (lispm-desktop-visual-compare first (lispm-desktop-visual-capture "back"))
      (lispm-agent-visual--resume editor "Check the appendix")
      (should (eq window (selected-window)))
      (lispm-desktop-visual-wait-for-text "effort: low")
      (lispm-desktop-visual-compare second (lispm-desktop-visual-capture "again")))))

(defun lispm-agent-visual--pane (window)
  "Return the logical frame rectangle occupied by WINDOW's contents."
  (pcase-let ((`(,x ,y ,right ,bottom) (window-inside-pixel-edges window)))
    (list x y (- right x) (- bottom y))))

(defun lispm-agent-visual--wait-for-reflow (window)
  "Wait for the drawn header to fit WINDOW after a resize."
  (lispm-desktop-visual-wait
   "Reflow the welcome box"
   (lambda ()
     (with-current-buffer (window-buffer window)
       (save-excursion
         (goto-char (point-min))
         (= (string-width (buffer-substring (point) (line-end-position)))
            (min (lispm-chat-width) 64)))))))

(defun lispm-agent-visual--split-chats (chat)
  "Split the current chat and show CHAT in the new right pane."
  (let ((left (selected-window)))
    (lispm-desktop-automation-key "C-x 3")
    (lispm-desktop-automation-key "C-x o")
    (should-not (eq left (selected-window)))
    (lispm-switch-to-buffer-in-place chat)
    (lispm-agent-visual--wait-for-reflow left)
    (lispm-agent-visual--wait-for-reflow (selected-window))
    (should (eq left (posn-window (lispm-desktop-visual-wait-for-text "Left note"))))
    (should (eq (selected-window)
                (posn-window (lispm-desktop-visual-wait-for-text "south@project"))))))

(ert-deftest lispm-agent-workflow-split ()
  "Route typing to the focused chat and reflow it when the split closes."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'south)
  (let ((other-chat (current-buffer))
        (left (selected-window))
        (wide (lispm-chat-width)))
    (lispm-agent-visual--open 'north)
    (lispm-desktop-automation-type "Left note")
    (lispm-agent-visual--split-chats other-chat)
    (let* ((right (selected-window))
           (lhs (lispm-agent-visual--pane left))
           (rhs (lispm-agent-visual--pane right))
           (split (lispm-desktop-visual-capture "split")))
      (should (< (car lhs) (car rhs)))
      (should (< (lispm-chat-width) wide))
      (lispm-desktop-automation-type "Right note")
      (should (eq right (posn-window (lispm-desktop-visual-wait-for-text "Right note"))))
      (let ((typed (lispm-desktop-visual-capture "right")))
        (lispm-desktop-visual-compare split typed :region lhs)
        (lispm-desktop-visual-compare split typed :region rhs :min 16 :max nil)
        (lispm-desktop-automation-key "C-x o")
        (should (eq left (selected-window)))
        ;; The key driver restores the caller's buffer after each macro.
        (set-buffer (window-buffer left))
        (lispm-desktop-automation-type " revised")
        (should (equal (lispm-chat--input) "Left note revised"))
        (let ((edited (lispm-desktop-visual-capture "left")))
          (lispm-desktop-visual-compare typed edited :region rhs)
          (lispm-desktop-visual-compare typed edited :region lhs :min 16 :max nil)
          (lispm-desktop-automation-key "C-x 1")
          (should (one-window-p))
          (should (= wide (lispm-chat-width)))
          (lispm-agent-visual--wait-for-reflow left)
          (lispm-desktop-visual-wait-for-text "Left note revised")
          (should-not (lispm-desktop-automation-text-positions "Right note"))
          (lispm-desktop-visual-compare
           edited (lispm-desktop-visual-capture "wide") :min 100 :max nil))))))

(ert-deftest lispm-agent-workflow-transcript ()
  "Open the transcript from chat and preview a message without editing it."
  :tags '(lispm-visual)
  (let* ((project (expand-file-name "~/project/"))
         (lispm-transcript-reader-enabled t)
         (display-buffer-overriding-action '(display-buffer-same-window)))
    (make-directory project t)
    (lispm-register-role 'archivist)
    ;; The reader shows its session ID and source name on screen.
    (let* ((agent (lispm-make-agent 'archivist project :id "archive-demo"))
           (source (lispm-session-buffer agent)))
      (with-current-buffer source
        (goto-char (point-max))
        (insert "Which chapter is next?\n* Assistant\n** Reply\nChapter three.\n"))
      (switch-to-buffer (lispm-chat agent))
      (lispm-desktop-automation-type "Unsent comment")
      (lispm-desktop-automation-key "C-c C-t")
      (set-buffer (window-buffer))
      (should (derived-mode-p 'lispm-transcript-reader-mode))
      (should buffer-read-only)
      (should (eq source lispm-transcript-reader-source))
      (setq-local mode-line-format nil cursor-type nil)
      (lispm-desktop-visual-wait-for-text "Chapter three.")
      (should-not (lispm-desktop-automation-text-positions "Unsent comment"))
      (let ((tick (buffer-chars-modified-tick source))
            (page (lispm-desktop-visual-capture "timeline")))
        (goto-char (posn-point (lispm-desktop-visual-wait-for-text "+ User")))
        (lispm-desktop-automation-key "RET")
        (lispm-desktop-visual-wait-for-text "Public message preview")
        (let ((preview (lispm-desktop-visual-capture "preview")))
          (lispm-desktop-visual-compare page preview :min 100 :max nil)
          (lispm-desktop-automation-key "l")
          (lispm-desktop-visual-compare page (lispm-desktop-visual-capture "latest")))
        (should (= tick (buffer-chars-modified-tick source)))
        (with-current-buffer (lispm-agent-view agent)
          (should (equal (lispm-chat--input) "Unsent comment")))))))

(provide 'lispm-agent-session-scenarios)
;;; lispm-agent-session-scenarios.el ends here
