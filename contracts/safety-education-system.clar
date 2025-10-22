;; Safety Education System Contract
;; Provide sharpening guides, coordinate workshops, and track accident prevention

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-full (err u105))

;; Data Variables
(define-data-var guide-id-nonce uint u0)
(define-data-var workshop-id-nonce uint u0)
(define-data-var certification-id-nonce uint u0)
(define-data-var incident-id-nonce uint u0)

;; Guide difficulty levels
(define-constant level-beginner u1)
(define-constant level-intermediate u2)
(define-constant level-advanced u3)
(define-constant level-expert u4)

;; Incident severity levels
(define-constant severity-minor u1)
(define-constant severity-moderate u2)
(define-constant severity-serious u3)
(define-constant severity-critical u4)

;; Data Maps
(define-map educational-guides
  { guide-id: uint }
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    content-hash: (buff 32),
    difficulty: uint,
    author: principal,
    views: uint,
    rating: uint,
    rating-count: uint,
    created-at: uint,
    updated-at: uint
  }
)

(define-map workshops
  { workshop-id: uint }
  {
    title: (string-ascii 100),
    instructor: principal,
    station-id: uint,
    max-participants: uint,
    current-participants: uint,
    scheduled-at: uint,
    duration: uint,
    difficulty: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

(define-map workshop-participants
  { workshop-id: uint, participant: principal }
  { enrolled-at: uint, attended: bool, certified: bool }
)

(define-map safety-certifications
  { certification-id: uint }
  {
    holder: principal,
    workshop-id: uint,
    certification-type: (string-ascii 100),
    issued-at: uint,
    expires-at: uint,
    instructor: principal
  }
)

(define-map user-certifications
  { user: principal }
  { certification-ids: (list 20 uint) }
)

(define-map incident-reports
  { incident-id: uint }
  {
    station-id: uint,
    reporter: principal,
    severity: uint,
    description: (string-ascii 500),
    lessons-learned: (string-ascii 500),
    reported-at: uint,
    resolved: bool
  }
)

(define-map station-safety-score
  { station-id: uint }
  {
    total-incidents: uint,
    safety-score: uint,
    last-incident: uint
  }
)

;; Read-only functions
(define-read-only (get-guide (guide-id uint))
  (ok (map-get? educational-guides { guide-id: guide-id }))
)

(define-read-only (get-workshop (workshop-id uint))
  (ok (map-get? workshops { workshop-id: workshop-id }))
)

(define-read-only (get-workshop-participant (workshop-id uint) (participant principal))
  (ok (map-get? workshop-participants { workshop-id: workshop-id, participant: participant }))
)

(define-read-only (get-certification (certification-id uint))
  (ok (map-get? safety-certifications { certification-id: certification-id }))
)

(define-read-only (get-user-certifications (user principal))
  (ok (map-get? user-certifications { user: user }))
)

(define-read-only (get-incident-report (incident-id uint))
  (ok (map-get? incident-reports { incident-id: incident-id }))
)

(define-read-only (get-station-safety-score (station-id uint))
  (ok (map-get? station-safety-score { station-id: station-id }))
)

(define-read-only (is-certified (user principal) (workshop-id uint))
  (match (map-get? workshop-participants { workshop-id: workshop-id, participant: user })
    participant-data (ok (get certified participant-data))
    (ok false)
  )
)

(define-read-only (is-workshop-full (workshop-id uint))
  (match (map-get? workshops { workshop-id: workshop-id })
    workshop (ok (>= (get current-participants workshop) (get max-participants workshop)))
    (ok true)
  )
)

;; Private functions
(define-private (add-certification-to-user (user principal) (certification-id uint))
  (let
    (
      (current-certs (default-to { certification-ids: (list) } (map-get? user-certifications { user: user })))
      (cert-list (get certification-ids current-certs))
    )
    (map-set user-certifications
      { user: user }
      { certification-ids: (unwrap-panic (as-max-len? (append cert-list certification-id) u20)) }
    )
  )
)

(define-private (update-safety-score (station-id uint) (severity uint))
  (let
    (
      (current-score (default-to { total-incidents: u0, safety-score: u100, last-incident: u0 }
                                  (map-get? station-safety-score { station-id: station-id })))
      (new-incident-count (+ (get total-incidents current-score) u1))
      (penalty (if (is-eq severity severity-critical) u20
                   (if (is-eq severity severity-serious) u15
                       (if (is-eq severity severity-moderate) u10 u5))))
      (new-score (if (>= (get safety-score current-score) penalty)
                     (- (get safety-score current-score) penalty)
                     u0))
    )
    (ok (map-set station-safety-score
      { station-id: station-id }
      {
        total-incidents: new-incident-count,
        safety-score: new-score,
        last-incident: u0
      }
    ))
  )
)

;; Public functions
(define-public (create-educational-guide
  (title (string-ascii 100))
  (description (string-ascii 500))
  (content-hash (buff 32))
  (difficulty uint)
)
  (let
    (
      (new-guide-id (+ (var-get guide-id-nonce) u1))
    )
    (asserts! (> (len title) u0) err-invalid-input)
    (asserts! (<= difficulty level-expert) err-invalid-input)
    (asserts! (>= difficulty level-beginner) err-invalid-input)
    
    (map-set educational-guides
      { guide-id: new-guide-id }
      {
        title: title,
        description: description,
        content-hash: content-hash,
        difficulty: difficulty,
        author: tx-sender,
        views: u0,
        rating: u0,
        rating-count: u0,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    (var-set guide-id-nonce new-guide-id)
    (ok new-guide-id)
  )
)

(define-public (rate-guide (guide-id uint) (rating uint))
  (let
    (
      (guide (unwrap! (map-get? educational-guides { guide-id: guide-id }) err-not-found))
      (new-total (+ (get rating guide) rating))
      (new-count (+ (get rating-count guide) u1))
    )
    (asserts! (<= rating u5) err-invalid-input)
    (asserts! (>= rating u1) err-invalid-input)
    
    (map-set educational-guides
      { guide-id: guide-id }
      (merge guide {
        rating: new-total,
        rating-count: new-count,
        updated-at: stacks-block-height
      })
    )
    (ok (/ new-total new-count))
  )
)

(define-public (schedule-workshop
  (title (string-ascii 100))
  (station-id uint)
  (max-participants uint)
  (scheduled-at uint)
  (duration uint)
  (difficulty uint)
)
  (let
    (
      (new-workshop-id (+ (var-get workshop-id-nonce) u1))
    )
    (asserts! (> (len title) u0) err-invalid-input)
    (asserts! (> max-participants u0) err-invalid-input)
    (asserts! (> scheduled-at stacks-block-height) err-invalid-input)
    (asserts! (<= difficulty level-expert) err-invalid-input)
    (asserts! (>= difficulty level-beginner) err-invalid-input)
    
    (map-set workshops
      { workshop-id: new-workshop-id }
      {
        title: title,
        instructor: tx-sender,
        station-id: station-id,
        max-participants: max-participants,
        current-participants: u0,
        scheduled-at: scheduled-at,
        duration: duration,
        difficulty: difficulty,
        status: "scheduled",
        created-at: stacks-block-height
      }
    )
    
    (var-set workshop-id-nonce new-workshop-id)
    (ok new-workshop-id)
  )
)

(define-public (enroll-in-workshop (workshop-id uint))
  (let
    (
      (workshop (unwrap! (map-get? workshops { workshop-id: workshop-id }) err-not-found))
    )
    (asserts! (< (get current-participants workshop) (get max-participants workshop)) err-full)
    (asserts! (is-none (map-get? workshop-participants { workshop-id: workshop-id, participant: tx-sender })) err-already-exists)
    
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: tx-sender }
      { enrolled-at: stacks-block-height, attended: false, certified: false }
    )
    
    (map-set workshops
      { workshop-id: workshop-id }
      (merge workshop { current-participants: (+ (get current-participants workshop) u1) })
    )
    (ok true)
  )
)

(define-public (mark-attendance (workshop-id uint) (participant principal))
  (let
    (
      (workshop (unwrap! (map-get? workshops { workshop-id: workshop-id }) err-not-found))
      (participant-data (unwrap! (map-get? workshop-participants { workshop-id: workshop-id, participant: participant }) err-not-found))
    )
    (asserts! (is-eq (get instructor workshop) tx-sender) err-unauthorized)
    
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: participant }
      (merge participant-data { attended: true })
    )
    (ok true)
  )
)

(define-public (issue-certification
  (workshop-id uint)
  (participant principal)
  (certification-type (string-ascii 100))
  (validity-period uint)
)
  (let
    (
      (workshop (unwrap! (map-get? workshops { workshop-id: workshop-id }) err-not-found))
      (participant-data (unwrap! (map-get? workshop-participants { workshop-id: workshop-id, participant: participant }) err-not-found))
      (new-cert-id (+ (var-get certification-id-nonce) u1))
    )
    (asserts! (is-eq (get instructor workshop) tx-sender) err-unauthorized)
    (asserts! (get attended participant-data) err-invalid-input)
    
    (map-set safety-certifications
      { certification-id: new-cert-id }
      {
        holder: participant,
        workshop-id: workshop-id,
        certification-type: certification-type,
        issued-at: stacks-block-height,
        expires-at: (+ stacks-block-height validity-period),
        instructor: tx-sender
      }
    )
    
    (map-set workshop-participants
      { workshop-id: workshop-id, participant: participant }
      (merge participant-data { certified: true })
    )
    
    (add-certification-to-user participant new-cert-id)
    (var-set certification-id-nonce new-cert-id)
    (ok new-cert-id)
  )
)

(define-public (report-incident
  (station-id uint)
  (severity uint)
  (description (string-ascii 500))
  (lessons-learned (string-ascii 500))
)
  (let
    (
      (new-incident-id (+ (var-get incident-id-nonce) u1))
    )
    (asserts! (<= severity severity-critical) err-invalid-input)
    (asserts! (>= severity severity-minor) err-invalid-input)
    
    (map-set incident-reports
      { incident-id: new-incident-id }
      {
        station-id: station-id,
        reporter: tx-sender,
        severity: severity,
        description: description,
        lessons-learned: lessons-learned,
        reported-at: stacks-block-height,
        resolved: false
      }
    )
    
    (let
      ((score-result (update-safety-score station-id severity)))
      (var-set incident-id-nonce new-incident-id)
      (ok new-incident-id)
    )
  )
)

(define-public (resolve-incident (incident-id uint))
  (let
    (
      (incident (unwrap! (map-get? incident-reports { incident-id: incident-id }) err-not-found))
    )
    (asserts! (is-eq contract-owner tx-sender) err-unauthorized)
    
    (map-set incident-reports
      { incident-id: incident-id }
      (merge incident { resolved: true })
    )
    (ok true)
  )
)



