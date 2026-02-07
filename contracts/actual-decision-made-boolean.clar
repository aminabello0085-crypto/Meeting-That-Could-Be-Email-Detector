;; actual-decision-made-boolean
;; Binary output: did anything actionable result, or just another meeting to discuss the meeting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-invalid-record (err u201))
(define-constant err-record-not-found (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-already-exists (err u204))

;; Decision outcome types
(define-constant outcome-actionable-decision u1)
(define-constant outcome-another-meeting u2)
(define-constant outcome-no-conclusion u3)

;; Data Variables
(define-data-var record-counter uint u0)
(define-data-var total-meetings-recorded uint u0)
(define-data-var actionable-decisions-count uint u0)
(define-data-var follow-up-meetings-count uint u0)
(define-data-var no-conclusion-count uint u0)

;; Data Maps
(define-map meeting-records
  { record-id: uint }
  {
    recorder: principal,
    meeting-title: (string-ascii 100),
    meeting-description: (string-ascii 300),
    decision-made: bool,
    follow-up-scheduled: bool,
    actionable-items-count: uint,
    outcome-type: uint,
    timestamp: uint,
    participants-count: uint,
    duration-minutes: uint
  }
)

(define-map user-records
  { user: principal, record-id: uint }
  { exists: bool }
)

(define-map user-decision-stats
  { user: principal }
  {
    meetings-recorded: uint,
    decisions-made: uint,
    follow-ups-scheduled: uint,
    efficiency-rating: uint
  }
)

(define-map meeting-outcomes
  { outcome-type: uint }
  { description: (string-ascii 50), count: uint }
)

;; Read-only functions

(define-read-only (get-record (record-id uint))
  (ok (map-get? meeting-records { record-id: record-id }))
)

(define-read-only (get-record-counter)
  (ok (var-get record-counter))
)

(define-read-only (get-total-meetings-recorded)
  (ok (var-get total-meetings-recorded))
)

(define-read-only (get-actionable-decisions-count)
  (ok (var-get actionable-decisions-count))
)

(define-read-only (get-follow-up-meetings-count)
  (ok (var-get follow-up-meetings-count))
)

(define-read-only (get-no-conclusion-count)
  (ok (var-get no-conclusion-count))
)

(define-read-only (get-user-decision-stats (user principal))
  (ok (map-get? user-decision-stats { user: user }))
)

(define-read-only (get-outcome-stats (outcome-type uint))
  (ok (map-get? meeting-outcomes { outcome-type: outcome-type }))
)

(define-read-only (was-meeting-productive (record-id uint))
  (match (map-get? meeting-records { record-id: record-id })
    record-data 
      (ok (and 
            (get decision-made record-data) 
            (> (get actionable-items-count record-data) u0)))
    (err err-record-not-found)
  )
)

(define-read-only (calculate-meeting-efficiency (record-id uint))
  (match (map-get? meeting-records { record-id: record-id })
    record-data
      (let
        (
          (has-decision (get decision-made record-data))
          (has-follow-up (get follow-up-scheduled record-data))
          (actionable-items (get actionable-items-count record-data))
          (efficiency-score
            (if has-decision
              (if (> actionable-items u0)
                (if (not has-follow-up) u100 u70)
                u40)
              (if has-follow-up u20 u10)))
        )
        (ok efficiency-score)
      )
    (err err-record-not-found)
  )
)

(define-read-only (get-global-efficiency-rate)
  (let
    (
      (total (var-get total-meetings-recorded))
      (actionable (var-get actionable-decisions-count))
    )
    (if (> total u0)
      (ok (/ (* actionable u100) total))
      (ok u0)
    )
  )
)

;; Public functions

(define-public (record-meeting-outcome
    (meeting-title (string-ascii 100))
    (meeting-description (string-ascii 300))
    (decision-made bool)
    (follow-up-scheduled bool)
    (actionable-items-count uint)
    (participants-count uint)
    (duration-minutes uint))
  (let
    (
      (new-record-id (+ (var-get record-counter) u1))
      (outcome-type (determine-outcome-type decision-made follow-up-scheduled actionable-items-count))
    )
    ;; Update record counter
    (var-set record-counter new-record-id)
    
    ;; Store meeting record
    (map-set meeting-records
      { record-id: new-record-id }
      {
        recorder: tx-sender,
        meeting-title: meeting-title,
        meeting-description: meeting-description,
        decision-made: decision-made,
        follow-up-scheduled: follow-up-scheduled,
        actionable-items-count: actionable-items-count,
        outcome-type: outcome-type,
        timestamp: stacks-block-height,
        participants-count: participants-count,
        duration-minutes: duration-minutes
      }
    )
    
    ;; Update user-records mapping
    (map-set user-records
      { user: tx-sender, record-id: new-record-id }
      { exists: true }
    )
    
    ;; Update global statistics
    (var-set total-meetings-recorded (+ (var-get total-meetings-recorded) u1))
    
    (if decision-made
      (var-set actionable-decisions-count (+ (var-get actionable-decisions-count) u1))
      true
    )
    
    (if follow-up-scheduled
      (var-set follow-up-meetings-count (+ (var-get follow-up-meetings-count) u1))
      true
    )
    
    (if (and (not decision-made) (not follow-up-scheduled))
      (var-set no-conclusion-count (+ (var-get no-conclusion-count) u1))
      true
    )
    
    ;; Update user statistics
    (update-user-stats tx-sender decision-made follow-up-scheduled)
    
    ;; Update outcome statistics
    (update-outcome-stats outcome-type)
    
    (ok { record-id: new-record-id, outcome-type: outcome-type, efficiency: (unwrap-panic (calculate-meeting-efficiency new-record-id)) })
  )
)

;; Private functions

(define-private (determine-outcome-type (decision-made bool) (follow-up bool) (actionable-items uint))
  (if (and decision-made (> actionable-items u0))
    outcome-actionable-decision
    (if follow-up
      outcome-another-meeting
      outcome-no-conclusion))
)

(define-private (update-user-stats (user principal) (decision-made bool) (follow-up bool))
  (match (map-get? user-decision-stats { user: user })
    existing-stats
      (let
        (
          (new-meetings (+ (get meetings-recorded existing-stats) u1))
          (new-decisions (if decision-made (+ (get decisions-made existing-stats) u1) (get decisions-made existing-stats)))
          (new-follow-ups (if follow-up (+ (get follow-ups-scheduled existing-stats) u1) (get follow-ups-scheduled existing-stats)))
          (efficiency (if (> new-meetings u0) (/ (* new-decisions u100) new-meetings) u0))
        )
        (map-set user-decision-stats
          { user: user }
          {
            meetings-recorded: new-meetings,
            decisions-made: new-decisions,
            follow-ups-scheduled: new-follow-ups,
            efficiency-rating: efficiency
          }
        )
      )
    ;; First record for this user
    (map-set user-decision-stats
      { user: user }
      {
        meetings-recorded: u1,
        decisions-made: (if decision-made u1 u0),
        follow-ups-scheduled: (if follow-up u1 u0),
        efficiency-rating: (if decision-made u100 u0)
      }
    )
  )
)

(define-private (update-outcome-stats (outcome-type uint))
  (match (map-get? meeting-outcomes { outcome-type: outcome-type })
    existing-outcome
      (map-set meeting-outcomes
        { outcome-type: outcome-type }
        { 
          description: (get description existing-outcome),
          count: (+ (get count existing-outcome) u1) 
        }
      )
    (map-set meeting-outcomes
      { outcome-type: outcome-type }
      { 
        description: (get-outcome-description outcome-type),
        count: u1 
      }
    )
  )
)

(define-private (get-outcome-description (outcome-type uint))
  (if (is-eq outcome-type outcome-actionable-decision)
    "Actionable Decision Made"
    (if (is-eq outcome-type outcome-another-meeting)
      "Another Meeting Scheduled"
      "No Clear Conclusion"))
)

(define-public (bulk-get-records (record-ids (list 10 uint)))
  (ok (map get-record-data record-ids))
)

(define-private (get-record-data (record-id uint))
  (map-get? meeting-records { record-id: record-id })
)

(define-public (get-meeting-verdict (record-id uint))
  (match (map-get? meeting-records { record-id: record-id })
    record-data
      (let
        (
          (verdict
            (if (and (get decision-made record-data) (> (get actionable-items-count record-data) u0))
              "PRODUCTIVE: Decisions made with action items"
              (if (get follow-up-scheduled record-data)
                "UNPRODUCTIVE: Just scheduled another meeting"
                "WASTE: No decisions or follow-up")))
        )
        (ok verdict)
      )
    (err err-record-not-found)
  )
)

(define-public (compare-meetings (record-id-1 uint) (record-id-2 uint))
  (let
    (
      (efficiency-1 (unwrap! (calculate-meeting-efficiency record-id-1) (err err-record-not-found)))
      (efficiency-2 (unwrap! (calculate-meeting-efficiency record-id-2) (err err-record-not-found)))
    )
    (ok { 
      meeting-1-efficiency: efficiency-1,
      meeting-2-efficiency: efficiency-2,
      more-efficient: (if (> efficiency-1 efficiency-2) u1 u2)
    })
  )
)

;; title: actual-decision-made-boolean
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

