;; buzzword-density-analyzer
;; Scores meeting agendas by counting 'synergy', 'leverage', 'deep dive', 'touch base', 'circle back'

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-invalid-meeting (err u101))
(define-constant err-meeting-not-found (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-buzzword (err u104))

;; Buzzword weights - each buzzword has a specific weight
(define-constant buzzword-synergy u10)
(define-constant buzzword-leverage u8)
(define-constant buzzword-deep-dive u12)
(define-constant buzzword-touch-base u6)
(define-constant buzzword-circle-back u9)

;; Data Variables
(define-data-var meeting-counter uint u0)
(define-data-var total-meetings-analyzed uint u0)
(define-data-var total-buzzwords-detected uint u0)

;; Data Maps
(define-map meetings
  { meeting-id: uint }
  {
    organizer: principal,
    title: (string-ascii 100),
    agenda: (string-ascii 500),
    synergy-count: uint,
    leverage-count: uint,
    deep-dive-count: uint,
    touch-base-count: uint,
    circle-back-count: uint,
    total-buzzwords: uint,
    density-score: uint,
    timestamp: uint,
    analyzed: bool
  }
)

(define-map user-meetings
  { user: principal, meeting-id: uint }
  { exists: bool }
)

(define-map user-stats
  { user: principal }
  {
    meetings-submitted: uint,
    total-buzzwords: uint,
    average-density: uint
  }
)

;; Global statistics map
(define-map global-buzzword-stats
  { buzzword-type: (string-ascii 20) }
  { count: uint }
)

;; Read-only functions

(define-read-only (get-meeting (meeting-id uint))
  (ok (map-get? meetings { meeting-id: meeting-id }))
)

(define-read-only (get-meeting-counter)
  (ok (var-get meeting-counter))
)

(define-read-only (get-total-meetings)
  (ok (var-get total-meetings-analyzed))
)

(define-read-only (get-total-buzzwords)
  (ok (var-get total-buzzwords-detected))
)

(define-read-only (get-user-stats (user principal))
  (ok (map-get? user-stats { user: user }))
)

(define-read-only (get-global-buzzword-count (buzzword (string-ascii 20)))
  (ok (map-get? global-buzzword-stats { buzzword-type: buzzword }))
)

(define-read-only (calculate-density-score 
    (synergy uint) 
    (leverage uint) 
    (deep-dive uint) 
    (touch-base uint) 
    (circle-back uint))
  (let
    (
      (weighted-synergy (* synergy buzzword-synergy))
      (weighted-leverage (* leverage buzzword-leverage))
      (weighted-deep-dive (* deep-dive buzzword-deep-dive))
      (weighted-touch-base (* touch-base buzzword-touch-base))
      (weighted-circle-back (* circle-back buzzword-circle-back))
      (total-score (+ weighted-synergy 
                     (+ weighted-leverage 
                       (+ weighted-deep-dive 
                         (+ weighted-touch-base weighted-circle-back)))))
    )
    (ok total-score)
  )
)

(define-read-only (is-high-density (meeting-id uint))
  (match (map-get? meetings { meeting-id: meeting-id })
    meeting-data (ok (> (get density-score meeting-data) u50))
    (err err-meeting-not-found)
  )
)

;; Public functions

(define-public (submit-meeting-for-analysis
    (title (string-ascii 100))
    (agenda (string-ascii 500))
    (synergy uint)
    (leverage uint)
    (deep-dive uint)
    (touch-base uint)
    (circle-back uint))
  (let
    (
      (new-meeting-id (+ (var-get meeting-counter) u1))
      (total-buzzwords (+ synergy (+ leverage (+ deep-dive (+ touch-base circle-back)))))
      (density-score-result (unwrap! (calculate-density-score synergy leverage deep-dive touch-base circle-back) (err u999)))
    )
    ;; Update meeting counter
    (var-set meeting-counter new-meeting-id)
    
    ;; Store meeting data
    (map-set meetings
      { meeting-id: new-meeting-id }
      {
        organizer: tx-sender,
        title: title,
        agenda: agenda,
        synergy-count: synergy,
        leverage-count: leverage,
        deep-dive-count: deep-dive,
        touch-base-count: touch-base,
        circle-back-count: circle-back,
        total-buzzwords: total-buzzwords,
        density-score: density-score-result,
        timestamp: stacks-block-height,
        analyzed: true
      }
    )
    
    ;; Update user-meetings mapping
    (map-set user-meetings
      { user: tx-sender, meeting-id: new-meeting-id }
      { exists: true }
    )
    
    ;; Update user statistics
    (match (map-get? user-stats { user: tx-sender })
      existing-stats
        (map-set user-stats
          { user: tx-sender }
          {
            meetings-submitted: (+ (get meetings-submitted existing-stats) u1),
            total-buzzwords: (+ (get total-buzzwords existing-stats) total-buzzwords),
            average-density: (/ (+ (get total-buzzwords existing-stats) total-buzzwords) 
                               (+ (get meetings-submitted existing-stats) u1))
          }
        )
      ;; First meeting for this user
      (map-set user-stats
        { user: tx-sender }
        {
          meetings-submitted: u1,
          total-buzzwords: total-buzzwords,
          average-density: total-buzzwords
        }
      )
    )
    
    ;; Update global statistics
    (var-set total-meetings-analyzed (+ (var-get total-meetings-analyzed) u1))
    (var-set total-buzzwords-detected (+ (var-get total-buzzwords-detected) total-buzzwords))
    
    ;; Update global buzzword counts
    (update-global-buzzword-count "synergy" synergy)
    (update-global-buzzword-count "leverage" leverage)
    (update-global-buzzword-count "deep-dive" deep-dive)
    (update-global-buzzword-count "touch-base" touch-base)
    (update-global-buzzword-count "circle-back" circle-back)
    
    (ok { meeting-id: new-meeting-id, density-score: density-score-result })
  )
)

;; Private functions

(define-private (update-global-buzzword-count (buzzword (string-ascii 20)) (count uint))
  (match (map-get? global-buzzword-stats { buzzword-type: buzzword })
    existing-count
      (map-set global-buzzword-stats
        { buzzword-type: buzzword }
        { count: (+ (get count existing-count) count) }
      )
    (map-set global-buzzword-stats
      { buzzword-type: buzzword }
      { count: count }
    )
  )
)

(define-public (get-meeting-efficiency-rating (meeting-id uint))
  (match (map-get? meetings { meeting-id: meeting-id })
    meeting-data
      (let
        (
          (score (get density-score meeting-data))
          (rating (if (<= score u20)
                     "Low - Likely productive"
                     (if (<= score u50)
                       "Medium - Potentially unnecessary"
                       "High - Strong candidate for email")))
        )
        (ok rating)
      )
    (err err-meeting-not-found)
  )
)

(define-public (bulk-analyze-meetings (meeting-ids (list 10 uint)))
  (ok (map get-meeting-density meeting-ids))
)

(define-private (get-meeting-density (meeting-id uint))
  (match (map-get? meetings { meeting-id: meeting-id })
    meeting-data (get density-score meeting-data)
    u0
  )
)

