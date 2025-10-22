;; Skill Preservation Rewards Contract
;; Token incentives for equipment donors, workshop instructors, and station maintainers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-claimed (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-insufficient-balance (err u105))

;; Token settings
(define-constant token-name "ToolSharp Rewards")
(define-constant token-symbol "TSHARP")
(define-constant token-decimals u6)

;; Reward amounts (in micro-tokens)
(define-constant reward-equipment-donor u1000000)
(define-constant reward-instructor-base u2000000)
(define-constant reward-station-maintainer u1500000)
(define-constant reward-guide-author u500000)
(define-constant reward-workshop-participant u250000)
(define-constant reward-safety-reporter u300000)

;; Data Variables
(define-data-var total-supply uint u0)
(define-data-var reward-pool uint u100000000000)
(define-data-var contribution-id-nonce uint u0)

;; Data Maps
(define-map token-balances
  { owner: principal }
  { balance: uint }
)

(define-map token-allowances
  { owner: principal, spender: principal }
  { allowance: uint }
)

(define-map contributions
  { contribution-id: uint }
  {
    contributor: principal,
    contribution-type: (string-ascii 50),
    description: (string-ascii 200),
    reward-amount: uint,
    claimed: bool,
    verified: bool,
    verifier: (optional principal),
    submitted-at: uint,
    claimed-at: (optional uint)
  }
)

(define-map user-contributions
  { user: principal }
  {
    total-contributions: uint,
    total-rewards: uint,
    contribution-ids: (list 100 uint)
  }
)

(define-map reward-multipliers
  { user: principal }
  {
    multiplier: uint,
    earned-from: uint,
    expires-at: uint
  }
)

(define-map station-maintainer-rewards
  { station-id: uint, maintainer: principal }
  {
    total-maintenance-tasks: uint,
    total-rewards-earned: uint,
    last-reward-claim: uint
  }
)

(define-map instructor-rewards
  { instructor: principal }
  {
    workshops-conducted: uint,
    total-rewards-earned: uint,
    average-rating: uint
  }
)

(define-map leaderboard
  { rank: uint }
  { user: principal, total-contribution-score: uint }
)

;; Read-only functions
(define-read-only (get-balance (owner principal))
  (ok (default-to u0 (get balance (map-get? token-balances { owner: owner }))))
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (get-reward-pool)
  (ok (var-get reward-pool))
)

(define-read-only (get-contribution (contribution-id uint))
  (ok (map-get? contributions { contribution-id: contribution-id }))
)

(define-read-only (get-user-contributions (user principal))
  (ok (map-get? user-contributions { user: user }))
)

(define-read-only (get-reward-multiplier (user principal))
  (ok (map-get? reward-multipliers { user: user }))
)

(define-read-only (get-station-maintainer-stats (station-id uint) (maintainer principal))
  (ok (map-get? station-maintainer-rewards { station-id: station-id, maintainer: maintainer }))
)

(define-read-only (get-instructor-stats (instructor principal))
  (ok (map-get? instructor-rewards { instructor: instructor }))
)

(define-read-only (get-allowance (owner principal) (spender principal))
  (ok (default-to u0 (get allowance (map-get? token-allowances { owner: owner, spender: spender }))))
)

(define-read-only (calculate-reward-with-multiplier (base-reward uint) (user principal))
  (ok base-reward)
)

;; Private functions
(define-private (add-contribution-to-user (user principal) (contribution-id uint))
  (let
    (
      (current-data (default-to 
        { total-contributions: u0, total-rewards: u0, contribution-ids: (list) }
        (map-get? user-contributions { user: user })))
      (contrib-list (get contribution-ids current-data))
    )
    (map-set user-contributions
      { user: user }
      (merge current-data {
        total-contributions: (+ (get total-contributions current-data) u1),
        contribution-ids: (unwrap-panic (as-max-len? (append contrib-list contribution-id) u100))
      })
    )
  )
)

(define-private (mint-tokens (recipient principal) (amount uint))
  (let
    (
      (current-balance (default-to u0 (get balance (map-get? token-balances { owner: recipient }))))
    )
    (map-set token-balances
      { owner: recipient }
      { balance: (+ current-balance amount) }
    )
    (var-set total-supply (+ (var-get total-supply) amount))
    (var-set reward-pool (- (var-get reward-pool) amount))
  )
)

;; Public functions - Token operations
(define-public (transfer (amount uint) (sender principal) (recipient principal))
  (let
    (
      (sender-balance (default-to u0 (get balance (map-get? token-balances { owner: sender }))))
    )
    (asserts! (is-eq tx-sender sender) err-unauthorized)
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    
    (map-set token-balances
      { owner: sender }
      { balance: (- sender-balance amount) }
    )
    
    (let
      (
        (recipient-balance (default-to u0 (get balance (map-get? token-balances { owner: recipient }))))
      )
      (map-set token-balances
        { owner: recipient }
        { balance: (+ recipient-balance amount) }
      )
    )
    (ok true)
  )
)

(define-public (approve (spender principal) (amount uint))
  (begin
    (map-set token-allowances
      { owner: tx-sender, spender: spender }
      { allowance: amount }
    )
    (ok true)
  )
)

;; Public functions - Contribution tracking
(define-public (submit-contribution
  (contribution-type (string-ascii 50))
  (description (string-ascii 200))
)
  (let
    (
      (new-contribution-id (+ (var-get contribution-id-nonce) u1))
      (reward-amount (if (is-eq contribution-type "equipment-donation")
                         reward-equipment-donor
                         (if (is-eq contribution-type "workshop-instruction")
                             reward-instructor-base
                             (if (is-eq contribution-type "station-maintenance")
                                 reward-station-maintainer
                                 (if (is-eq contribution-type "guide-authoring")
                                     reward-guide-author
                                     reward-workshop-participant)))))
    )
    (asserts! (> (len contribution-type) u0) err-invalid-input)
    
    (map-set contributions
      { contribution-id: new-contribution-id }
      {
        contributor: tx-sender,
        contribution-type: contribution-type,
        description: description,
        reward-amount: reward-amount,
        claimed: false,
        verified: false,
        verifier: none,
        submitted-at: stacks-block-height,
        claimed-at: none
      }
    )
    
    (add-contribution-to-user tx-sender new-contribution-id)
    (var-set contribution-id-nonce new-contribution-id)
    (ok new-contribution-id)
  )
)

(define-public (verify-contribution (contribution-id uint))
  (let
    (
      (contribution (unwrap! (map-get? contributions { contribution-id: contribution-id }) err-not-found))
    )
    (asserts! (is-eq contract-owner tx-sender) err-unauthorized)
    (asserts! (not (get verified contribution)) err-already-claimed)
    
    (map-set contributions
      { contribution-id: contribution-id }
      (merge contribution {
        verified: true,
        verifier: (some tx-sender)
      })
    )
    (ok true)
  )
)

(define-public (claim-reward (contribution-id uint))
  (let
    (
      (contribution (unwrap! (map-get? contributions { contribution-id: contribution-id }) err-not-found))
      (contributor (get contributor contribution))
      (reward-amount (get reward-amount contribution))
    )
    (asserts! (is-eq tx-sender contributor) err-unauthorized)
    (asserts! (get verified contribution) err-unauthorized)
    (asserts! (not (get claimed contribution)) err-already-claimed)
    (asserts! (>= (var-get reward-pool) reward-amount) err-insufficient-balance)
    
    (let
      (
        (final-reward (unwrap! (calculate-reward-with-multiplier reward-amount tx-sender) err-invalid-input))
      )
      (mint-tokens tx-sender final-reward)
      
      (map-set contributions
        { contribution-id: contribution-id }
        (merge contribution {
          claimed: true,
          claimed-at: (some stacks-block-height)
        })
      )
      
      (let
        (
          (user-data (unwrap! (map-get? user-contributions { user: tx-sender }) err-not-found))
        )
        (map-set user-contributions
          { user: tx-sender }
          (merge user-data {
            total-rewards: (+ (get total-rewards user-data) final-reward)
          })
        )
      )
      (ok final-reward)
    )
  )
)

(define-public (reward-station-maintenance (station-id uint) (maintainer principal))
  (let
    (
      (current-stats (default-to 
        { total-maintenance-tasks: u0, total-rewards-earned: u0, last-reward-claim: u0 }
        (map-get? station-maintainer-rewards { station-id: station-id, maintainer: maintainer })))
    )
    (asserts! (is-eq contract-owner tx-sender) err-unauthorized)
    (asserts! (>= (var-get reward-pool) reward-station-maintainer) err-insufficient-balance)
    
    (mint-tokens maintainer reward-station-maintainer)
    
    (map-set station-maintainer-rewards
      { station-id: station-id, maintainer: maintainer }
      {
        total-maintenance-tasks: (+ (get total-maintenance-tasks current-stats) u1),
        total-rewards-earned: (+ (get total-rewards-earned current-stats) reward-station-maintainer),
        last-reward-claim: stacks-block-height
      }
    )
    (ok reward-station-maintainer)
  )
)

(define-public (reward-workshop-instructor (instructor principal) (workshop-rating uint))
  (let
    (
      (current-stats (default-to 
        { workshops-conducted: u0, total-rewards-earned: u0, average-rating: u0 }
        (map-get? instructor-rewards { instructor: instructor })))
      (bonus-multiplier (if (>= workshop-rating u5) u150 (if (>= workshop-rating u4) u125 u100)))
      (final-reward (/ (* reward-instructor-base bonus-multiplier) u100))
      (new-workshop-count (+ (get workshops-conducted current-stats) u1))
      (new-avg-rating (if (> new-workshop-count u0)
                          (/ (+ (* (get average-rating current-stats) (get workshops-conducted current-stats)) workshop-rating) new-workshop-count)
                          workshop-rating))
    )
    (asserts! (is-eq contract-owner tx-sender) err-unauthorized)
    (asserts! (>= (var-get reward-pool) final-reward) err-insufficient-balance)
    (asserts! (<= workshop-rating u5) err-invalid-input)
    
    (mint-tokens instructor final-reward)
    
    (map-set instructor-rewards
      { instructor: instructor }
      {
        workshops-conducted: new-workshop-count,
        total-rewards-earned: (+ (get total-rewards-earned current-stats) final-reward),
        average-rating: new-avg-rating
      }
    )
    (ok final-reward)
  )
)

(define-public (set-reward-multiplier (user principal) (multiplier uint) (duration uint))
  (begin
    (asserts! (is-eq contract-owner tx-sender) err-unauthorized)
    (asserts! (>= multiplier u100) err-invalid-input)
    (asserts! (<= multiplier u300) err-invalid-input)
    
    (map-set reward-multipliers
      { user: user }
      {
        multiplier: multiplier,
        earned-from: stacks-block-height,
        expires-at: (+ stacks-block-height duration)
      }
    )
    (ok true)
  )
)

(define-public (replenish-reward-pool (amount uint))
  (begin
    (asserts! (is-eq contract-owner tx-sender) err-unauthorized)
    (var-set reward-pool (+ (var-get reward-pool) amount))
    (ok (var-get reward-pool))
  )
)

;; title: skill-preservation-rewards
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


