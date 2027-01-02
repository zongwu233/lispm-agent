;;; lispm-agent-content-scenarios.el --- Chat history on Xvfb  -*- lexical-binding: t; -*-

;; Copyright (C) 2027  Ryan.K
;; SPDX-License-Identifier: AGPL-3.0-or-later
;; Package-Requires: ((emacs "30.1"))

;;; Commentary:

;; Populate a disposable session using the normal transcript writers.  No
;; tool runs or model requests are needed to exercise the chat keymaps.

;;; Code:

(require 'ert)
(require 'lispm-chat)
(require 'lispm-chat-view)
(require 'lispm-session)
(require 'lispm-transcript)
(require 'lispm-turns-request)
(require 'lispm-desktop-automation-input)
(require 'lispm-desktop-visual)

(declare-function lispm-agent-visual--open "lispm-agent-visual" (role))
(declare-function lispm-agent-visual--row "lispm-agent-visual" (text))

(defun lispm-agent-visual--record-call (id name input state result)
  "Record synthetic tool call ID with NAME, INPUT, STATE and RESULT at point."
  (lispm-transcript-insert-blocks
   (list `((type . "tool_use") (id . ,id) (name . ,name) (input . ,input)))
   (lambda (_) state))
  (insert (lispm-transcript-result result (member state '("FAILED" "DENIED")))))

(defun lispm-agent-visual--toggle-item (label)
  "Move to the visible item LABEL and use the chat's actual TAB binding."
  (goto-char (posn-point (lispm-desktop-visual-wait-for-text label)))
  (should (get-text-property (point) 'lispm-chat-key))
  (lispm-desktop-automation-key "TAB"))

(defun lispm-agent-visual--stream-code (text)
  "Capture the unfinished Markdown reply TEXT before its copy button appears."
  (let ((agent lispm-chat-agent))
    (lispm-turns-live-begin agent)
    (unwind-protect
        (progn
          (lispm-turns-live-insert agent 'text text)
          (lispm-chat-redraw-now)
          (lispm-desktop-visual-wait-for-text "def double(value):")
          (should-not (string-search "[Copy]" (buffer-string)))
          (lispm-desktop-visual-capture "streaming"))
      (lispm-turns-live-delete agent))))

(ert-deftest lispm-agent-workflow-markdown ()
  "Keep a multiline question stable while rendering and copying a fenced reply."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'scribe)
  (lispm-in-session lispm-chat-agent
    (lispm-session-newline)
    (insert (lispm-transcript-section "User" "How do I double a value?\nUse a function.")))
  (lispm-chat-redraw-now)
  (lispm-desktop-automation-type "Try this: ")
  (let* ((code "def double(value):\n    return value * 2")
         (partial (concat "# Example\nUse **multiplication** with `2`.\n```python\n" code))
         (answer (concat partial "\n```\nThe input stays unchanged."))
         (question (lispm-agent-visual--row "How do I double a value?"))
         (second (lispm-agent-visual--row "Use a function."))
         (asked (lispm-desktop-visual-capture "question"))
         (streaming (lispm-agent-visual--stream-code partial)))
    (lispm-in-session lispm-chat-agent
      (insert (lispm-transcript-heading 'assistant))
      (lispm-transcript-insert-blocks (list `((type . "text") (text . ,answer))) #'ignore))
    (lispm-chat-redraw-now)
    (let* ((title (lispm-agent-visual--row "Example"))
           (badge (lispm-agent-visual--row "python · [Copy]"))
           (body (lispm-agent-visual--row "def double(value):"))
           (draft (lispm-agent-visual--row "Try this:"))
           (reply (lispm-desktop-visual-capture "reply")))
      (should (< (cadr question) (cadr second) (cadr title) (cadr badge)
                 (cadr body) (cadr draft)))
      (lispm-desktop-visual-wait-for-text "Use multiplication with 2.")
      (should-not (string-search "```" (buffer-string)))
      (lispm-desktop-visual-compare asked reply :region question)
      (lispm-desktop-visual-compare asked streaming :region title :min 16 :max nil)
      (lispm-desktop-visual-compare streaming reply :region badge :min 16 :max nil)
      (let ((kill-ring nil) (kill-ring-yank-pointer nil)
            (interprogram-cut-function nil) (interprogram-paste-function nil))
        (lispm-desktop-automation-key "C-c M-w")
        (should (equal (current-kill 0 t) code))
        (lispm-desktop-automation-key "C-y"))
      (should (equal (lispm-chat--input) (concat "Try this: " code)))
      (let ((pasted (lispm-desktop-visual-capture "pasted")))
        (lispm-desktop-visual-compare reply pasted :region body)
        (lispm-desktop-visual-compare reply pasted :region draft :min 16 :max nil)))))

(ert-deftest lispm-agent-workflow-summary ()
  "Reveal compacted history while keeping a later peer message visible."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'planner)
  (lispm-in-session lispm-chat-agent
    (lispm-session-newline)
    (insert (lispm-transcript-section "Summary" "Outline agreed.\nThree chapters remain.")
            (lispm-transcript-section (lispm-transcript-title 'message "proofreader")
                                      "The appendix is ready.")))
  (lispm-chat-redraw-now)
  (let* ((label "Conversation compacted")
         (peer "[from proofreader] The appendix is ready.")
         (header (lispm-agent-visual--row "Welcome to LispM!"))
         (hint (lispm-agent-visual--row "(TAB for the summary)"))
         (message (lispm-agent-visual--row peer))
         (folded (lispm-desktop-visual-capture "folded")))
    (should-not (string-search "Three chapters remain." (buffer-string)))
    (lispm-agent-visual--toggle-item label)
    (let* ((detail (lispm-agent-visual--row "Three chapters remain."))
           (shifted (lispm-agent-visual--row peer))
           (open (lispm-desktop-visual-capture "open")))
      (should (< (cadr hint) (cadr detail) (cadr shifted)))
      (should (< (cadr message) (cadr shifted)))
      (lispm-desktop-visual-compare folded open :region header)
      (lispm-desktop-visual-compare folded open :region hint :min 16 :max nil))))

(ert-deftest lispm-agent-workflow-tool-group ()
  "Open a folded group and expand just the middle call without losing its draft."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'reader)
  (lispm-in-session lispm-chat-agent
    (lispm-session-newline)
    (insert (lispm-transcript-section "User" "Read the design notes.")
            (lispm-transcript-heading 'assistant))
    (dolist (file '("first.txt" "middle.txt" "last.txt"))
      (lispm-agent-visual--record-call
       file "read_file" `((path . ,file)) "DONE" (concat "1\tContents of " file))))
  (lispm-chat-redraw-now)
  (lispm-desktop-automation-type "Compare them")
  (let* ((label "3 tools completed")
         (row (lispm-agent-visual--row label))
         (closed (lispm-desktop-visual-capture "group")))
    (should-not (string-search "Read(middle.txt)" (buffer-string)))
    (lispm-agent-visual--toggle-item label)
    (lispm-desktop-visual-wait-for-text "(TAB to collapse)")
    (let* ((first (lispm-agent-visual--row "Read(first.txt)"))
           (middle (lispm-agent-visual--row "Read(middle.txt)"))
           (last (lispm-agent-visual--row "Read(last.txt)"))
           (opened (lispm-desktop-visual-capture "members")))
      (should (< (cadr row) (cadr first) (cadr middle) (cadr last)))
      (lispm-desktop-visual-compare closed opened :region row :min 8 :max nil)
      (lispm-agent-visual--toggle-item "Read(middle.txt)")
      (let* ((result (lispm-agent-visual--row "Contents of middle.txt"))
             (expanded (lispm-desktop-visual-capture "expanded")))
        (should-not (string-search "Contents of first.txt" (buffer-string)))
        (should-not (string-search "Contents of last.txt" (buffer-string)))
        (lispm-desktop-visual-compare opened expanded :region first)
        (lispm-desktop-visual-compare opened expanded :region result :min 16 :max nil)))
    (lispm-agent-visual--toggle-item label)
    (should (equal (lispm-chat--input) "Compare them"))
    (should-not (string-search "Read(middle.txt)" (buffer-string)))
    (lispm-desktop-visual-compare closed (lispm-desktop-visual-capture "refolded"))))

(ert-deftest lispm-agent-workflow-tool-errors ()
  "Show failure and denial as separate calls with expandable output."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'builder)
  (lispm-in-session lispm-chat-agent
    (lispm-session-newline)
    (insert (lispm-transcript-heading 'assistant))
    (lispm-agent-visual--record-call
     "publish" "run_shell" '((command . "make publish")) "DENIED" "Permission declined")
    (lispm-agent-visual--record-call
     "build" "run_shell" '((command . "make check")) "FAILED"
     "One test failed\nExpected two records\nReceived one record\nExit status 1"))
  (lispm-chat-redraw-now)
  (let* ((denied (lispm-agent-visual--row "Denied · Bash(make publish)"))
         (failed (lispm-agent-visual--row "Failed · Bash(make check)"))
         (more (lispm-agent-visual--row "+2 lines (TAB to expand)"))
         (preview (lispm-desktop-visual-capture "preview")))
    (should (< (cadr denied) (cadr failed) (cadr more)))
    (lispm-desktop-visual-wait-for-text "Permission declined")
    (lispm-desktop-visual-wait-for-text "Expected two records")
    (should-not (string-search "Exit status 1" (buffer-string)))
    (lispm-agent-visual--toggle-item "One test failed")
    (lispm-desktop-visual-wait-for-text "Exit status 1")
    (should-not (string-search "TAB to expand" (buffer-string)))
    (let ((full (lispm-desktop-visual-capture "details")))
      (lispm-desktop-visual-compare preview full :region denied)
      (lispm-desktop-visual-compare preview full :region more :min 16 :max nil))))

(ert-deftest lispm-agent-workflow-edit-preview ()
  "Reveal additions without changing the removal lines or touching the file."
  :tags '(lispm-visual)
  (lispm-agent-visual--open 'formatter)
  (lispm-in-session lispm-chat-agent
    (lispm-session-newline)
    (insert (lispm-transcript-heading 'assistant))
    (lispm-agent-visual--record-call
     "format" "edit_file"
     '((path . "style.ini") (old_text . "width = 80\nindent = 2")
       (new_text . "width = 96\nindent = 4"))
     "DONE" "Updated"))
  (let ((lispm-chat-diff-lines 2))
    (lispm-chat-redraw-now)
    (lispm-desktop-visual-wait-for-text "2 additions and 2 removals")
    (let* ((old (lispm-agent-visual--row "-width = 80"))
           (more (lispm-agent-visual--row "+2 lines (TAB to expand)"))
           (preview (lispm-desktop-visual-capture "compact")))
      (should-not (string-search "+width = 96" (buffer-string)))
      (lispm-agent-visual--toggle-item "Update(style.ini)")
      (let* ((new (lispm-agent-visual--row "+width = 96"))
             (full (lispm-desktop-visual-capture "diff")))
        (should (< (cadr old) (cadr new)))
        (lispm-desktop-visual-wait-for-text "+indent = 4")
        (lispm-desktop-visual-compare preview full :region old)
        (lispm-desktop-visual-compare preview full :region more :min 16 :max nil)))))

(provide 'lispm-agent-content-scenarios)
;;; lispm-agent-content-scenarios.el ends here
