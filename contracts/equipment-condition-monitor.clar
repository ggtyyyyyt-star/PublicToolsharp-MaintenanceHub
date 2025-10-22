;; Equipment Condition Monitor Contract
;; Track stone wear, coordinate replacement, and manage lubricant supplies

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-insufficient-funds (err u105))

;; Data Variables
(define-data-var equipment-id-nonce uint u0)
(define-data-var maintenance-id-nonce uint u0)

;; Equipment condition levels
(define-constant condition-excellent u5)
(define-constant condition-good u4)
(define-constant condition-fair u3)
(define-constant condition-poor u2)
(define-constant condition-critical u1)

;; Equipment types
(define-constant type-stone u1)
(define-constant type-honing-guide u2)
(define-constant type-lubricant u3)
(define-constant type-safety-gear u4)

;; Data Maps
(define-map equipment
  { equipment-id: uint }
  {
    station-id: uint,
    equipment-type: uint,
    name: (string-ascii 100),
    condition: uint,
    wear-level: uint,
    last-maintenance: uint,
    maintenance-due: uint,
    inspector: principal,
    created-at: uint,
    updated-at: uint
  }
)

(define-map lubricant-inventory
  { station-id: uint }
  {
    quantity: uint,
    unit: (string-ascii 20),
    last-refill: uint,
    reorder-threshold: uint,
    supplier: principal
  }
)

(define-map maintenance-records
  { maintenance-id: uint }
  {
    equipment-id: uint,
    maintenance-type: (string-ascii 100),
    performed-by: principal,
    notes: (string-ascii 500),
    cost: uint,
    performed-at: uint
  }
)

(define-map replacement-requests
  { equipment-id: uint }
  {
    requested-by: principal,
    reason: (string-ascii 200),
    priority: uint,
    approved: bool,
    requested-at: uint
  }
)

(define-map station-equipment-count
  { station-id: uint }
  { count: uint }
)

;; Read-only functions
(define-read-only (get-equipment (equipment-id uint))
  (ok (map-get? equipment { equipment-id: equipment-id }))
)

(define-read-only (get-lubricant-inventory (station-id uint))
  (ok (map-get? lubricant-inventory { station-id: station-id }))
)

(define-read-only (get-maintenance-record (maintenance-id uint))
  (ok (map-get? maintenance-records { maintenance-id: maintenance-id }))
)

(define-read-only (get-replacement-request (equipment-id uint))
  (ok (map-get? replacement-requests { equipment-id: equipment-id }))
)

(define-read-only (get-station-equipment-count (station-id uint))
  (ok (default-to { count: u0 } (map-get? station-equipment-count { station-id: station-id })))
)

(define-read-only (get-current-equipment-id)
  (ok (var-get equipment-id-nonce))
)

(define-read-only (needs-maintenance (equipment-id uint))
  (ok false)
)

(define-read-only (needs-lubricant-refill (station-id uint))
  (match (map-get? lubricant-inventory { station-id: station-id })
    inventory (ok (<= (get quantity inventory) (get reorder-threshold inventory)))
    (ok true)
  )
)

;; Private functions
(define-private (increment-equipment-count (station-id uint))
  (let
    (
      (current (default-to { count: u0 } (map-get? station-equipment-count { station-id: station-id })))
    )
    (map-set station-equipment-count
      { station-id: station-id }
      { count: (+ (get count current) u1) }
    )
  )
)

;; Public functions
(define-public (register-equipment
  (station-id uint)
  (equipment-type uint)
  (name (string-ascii 100))
  (maintenance-interval uint)
)
  (let
    (
      (new-equipment-id (+ (var-get equipment-id-nonce) u1))
    )
    (asserts! (> (len name) u0) err-invalid-input)
    (asserts! (or (is-eq equipment-type type-stone)
                  (or (is-eq equipment-type type-honing-guide)
                      (or (is-eq equipment-type type-lubricant)
                          (is-eq equipment-type type-safety-gear)))) err-invalid-input)
    
    (map-set equipment
      { equipment-id: new-equipment-id }
      {
        station-id: station-id,
        equipment-type: equipment-type,
        name: name,
        condition: condition-excellent,
        wear-level: u0,
        last-maintenance: stacks-block-height,
        maintenance-due: (+ stacks-block-height maintenance-interval),
        inspector: tx-sender,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    (increment-equipment-count station-id)
    (var-set equipment-id-nonce new-equipment-id)
    (ok new-equipment-id)
  )
)

(define-public (update-equipment-condition
  (equipment-id uint)
  (new-condition uint)
  (wear-level uint)
)
  (let
    (
      (equip (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (or (is-eq (get inspector equip) tx-sender)
                  (is-eq contract-owner tx-sender)) err-unauthorized)
    (asserts! (<= new-condition condition-excellent) err-invalid-input)
    (asserts! (>= new-condition condition-critical) err-invalid-input)
    (asserts! (<= wear-level u100) err-invalid-input)
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equip {
        condition: new-condition,
        wear-level: wear-level,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (record-maintenance
  (equipment-id uint)
  (maintenance-type (string-ascii 100))
  (notes (string-ascii 500))
  (cost uint)
  (maintenance-interval uint)
)
  (let
    (
      (equip (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
      (new-maintenance-id (+ (var-get maintenance-id-nonce) u1))
    )
    (map-set maintenance-records
      { maintenance-id: new-maintenance-id }
      {
        equipment-id: equipment-id,
        maintenance-type: maintenance-type,
        performed-by: tx-sender,
        notes: notes,
        cost: cost,
        performed-at: stacks-block-height
      }
    )
    
    (map-set equipment
      { equipment-id: equipment-id }
      (merge equip {
        last-maintenance: stacks-block-height,
        maintenance-due: (+ stacks-block-height maintenance-interval),
        updated-at: stacks-block-height
      })
    )
    
    (var-set maintenance-id-nonce new-maintenance-id)
    (ok new-maintenance-id)
  )
)

(define-public (initialize-lubricant-inventory
  (station-id uint)
  (quantity uint)
  (unit (string-ascii 20))
  (reorder-threshold uint)
)
  (begin
    (asserts! (is-none (map-get? lubricant-inventory { station-id: station-id })) err-already-exists)
    (asserts! (> quantity u0) err-invalid-input)
    
    (map-set lubricant-inventory
      { station-id: station-id }
      {
        quantity: quantity,
        unit: unit,
        last-refill: stacks-block-height,
        reorder-threshold: reorder-threshold,
        supplier: tx-sender
      }
    )
    (ok true)
  )
)

(define-public (update-lubricant-inventory
  (station-id uint)
  (quantity-change int)
)
  (let
    (
      (inventory (unwrap! (map-get? lubricant-inventory { station-id: station-id }) err-not-found))
      (current-qty (get quantity inventory))
      (new-qty (if (>= quantity-change 0)
                   (+ current-qty (to-uint quantity-change))
                   (if (>= current-qty (to-uint (* quantity-change -1)))
                       (- current-qty (to-uint (* quantity-change -1)))
                       u0)))
    )
    (map-set lubricant-inventory
      { station-id: station-id }
      (merge inventory {
        quantity: new-qty,
        last-refill: (if (>= quantity-change 0) stacks-block-height (get last-refill inventory))
      })
    )
    (ok new-qty)
  )
)

(define-public (request-replacement
  (equipment-id uint)
  (reason (string-ascii 200))
  (priority uint)
)
  (let
    (
      (equip (unwrap! (map-get? equipment { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-none (map-get? replacement-requests { equipment-id: equipment-id })) err-already-exists)
    (asserts! (<= priority u5) err-invalid-input)
    (asserts! (>= priority u1) err-invalid-input)
    
    (map-set replacement-requests
      { equipment-id: equipment-id }
      {
        requested-by: tx-sender,
        reason: reason,
        priority: priority,
        approved: false,
        requested-at: stacks-block-height
      }
    )
    (ok true)
  )
)

(define-public (approve-replacement (equipment-id uint))
  (let
    (
      (request (unwrap! (map-get? replacement-requests { equipment-id: equipment-id }) err-not-found))
    )
    (asserts! (is-eq contract-owner tx-sender) err-unauthorized)
    
    (map-set replacement-requests
      { equipment-id: equipment-id }
      (merge request { approved: true })
    )
    (ok true)
  )
)

;; title: equipment-condition-monitor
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


