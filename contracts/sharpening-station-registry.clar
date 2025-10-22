;; Sharpening Station Registry Contract
;; Maps stations with stone types, honing guide availability, and safety equipment

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-input (err u104))

;; Data Variables
(define-data-var station-id-nonce uint u0)

;; Station status types
(define-constant status-active u1)
(define-constant status-maintenance u2)
(define-constant status-inactive u3)

;; Data Maps
(define-map stations
  { station-id: uint }
  {
    owner: principal,
    name: (string-ascii 100),
    location: (string-ascii 200),
    stone-types: (list 10 (string-ascii 50)),
    has-honing-guides: bool,
    safety-equipment: (list 10 (string-ascii 50)),
    status: uint,
    capacity: uint,
    created-at: uint,
    updated-at: uint
  }
)

(define-map station-ratings
  { station-id: uint }
  {
    total-rating: uint,
    rating-count: uint,
    average-rating: uint
  }
)

(define-map user-stations
  { user: principal }
  { station-ids: (list 50 uint) }
)

(define-map station-visits
  { station-id: uint, user: principal }
  { visit-count: uint, last-visit: uint }
)

;; Read-only functions
(define-read-only (get-station (station-id uint))
  (ok (map-get? stations { station-id: station-id }))
)

(define-read-only (get-station-rating (station-id uint))
  (ok (map-get? station-ratings { station-id: station-id }))
)

(define-read-only (get-user-stations (user principal))
  (ok (map-get? user-stations { user: user }))
)

(define-read-only (get-station-visits (station-id uint) (user principal))
  (ok (map-get? station-visits { station-id: station-id, user: user }))
)

(define-read-only (get-current-station-id)
  (ok (var-get station-id-nonce))
)

(define-read-only (is-station-active (station-id uint))
  (match (map-get? stations { station-id: station-id })
    station (ok (is-eq (get status station) status-active))
    (ok false)
  )
)

;; Private functions
(define-private (add-station-to-user (user principal) (station-id uint))
  (let
    (
      (current-stations (default-to { station-ids: (list) } (map-get? user-stations { user: user })))
      (station-list (get station-ids current-stations))
    )
    (map-set user-stations
      { user: user }
      { station-ids: (unwrap-panic (as-max-len? (append station-list station-id) u50)) }
    )
  )
)

;; Public functions
(define-public (register-station
  (name (string-ascii 100))
  (location (string-ascii 200))
  (stone-types (list 10 (string-ascii 50)))
  (has-honing-guides bool)
  (safety-equipment (list 10 (string-ascii 50)))
  (capacity uint)
)
  (let
    (
      (new-station-id (+ (var-get station-id-nonce) u1))
    )
    (asserts! (> capacity u0) err-invalid-input)
    (asserts! (> (len name) u0) err-invalid-input)
    
    (map-set stations
      { station-id: new-station-id }
      {
        owner: tx-sender,
        name: name,
        location: location,
        stone-types: stone-types,
        has-honing-guides: has-honing-guides,
        safety-equipment: safety-equipment,
        status: status-active,
        capacity: capacity,
        created-at: stacks-block-height,
        updated-at: stacks-block-height
      }
    )
    
    (map-set station-ratings
      { station-id: new-station-id }
      { total-rating: u0, rating-count: u0, average-rating: u0 }
    )
    
    (add-station-to-user tx-sender new-station-id)
    (var-set station-id-nonce new-station-id)
    (ok new-station-id)
  )
)

(define-public (update-station
  (station-id uint)
  (name (string-ascii 100))
  (location (string-ascii 200))
  (stone-types (list 10 (string-ascii 50)))
  (has-honing-guides bool)
  (safety-equipment (list 10 (string-ascii 50)))
  (capacity uint)
)
  (let
    (
      (station (unwrap! (map-get? stations { station-id: station-id }) err-not-found))
    )
    (asserts! (is-eq (get owner station) tx-sender) err-unauthorized)
    (asserts! (> capacity u0) err-invalid-input)
    
    (map-set stations
      { station-id: station-id }
      (merge station {
        name: name,
        location: location,
        stone-types: stone-types,
        has-honing-guides: has-honing-guides,
        safety-equipment: safety-equipment,
        capacity: capacity,
        updated-at: stacks-block-height
      })
    )
    (ok true)
  )
)

(define-public (update-station-status (station-id uint) (new-status uint))
  (let
    (
      (station (unwrap! (map-get? stations { station-id: station-id }) err-not-found))
    )
    (asserts! (is-eq (get owner station) tx-sender) err-unauthorized)
    (asserts! (or (is-eq new-status status-active) 
                  (or (is-eq new-status status-maintenance) 
                      (is-eq new-status status-inactive))) err-invalid-input)
    
    (map-set stations
      { station-id: station-id }
      (merge station { status: new-status, updated-at: stacks-block-height })
    )
    (ok true)
  )
)

(define-public (rate-station (station-id uint) (rating uint))
  (let
    (
      (station (unwrap! (map-get? stations { station-id: station-id }) err-not-found))
      (current-ratings (unwrap! (map-get? station-ratings { station-id: station-id }) err-not-found))
      (new-total (+ (get total-rating current-ratings) rating))
      (new-count (+ (get rating-count current-ratings) u1))
      (new-average (/ new-total new-count))
    )
    (asserts! (<= rating u5) err-invalid-input)
    (asserts! (>= rating u1) err-invalid-input)
    
    (map-set station-ratings
      { station-id: station-id }
      {
        total-rating: new-total,
        rating-count: new-count,
        average-rating: new-average
      }
    )
    (ok new-average)
  )
)

(define-public (record-visit (station-id uint))
  (let
    (
      (station (unwrap! (map-get? stations { station-id: station-id }) err-not-found))
      (visit-data (default-to { visit-count: u0, last-visit: u0 } 
                              (map-get? station-visits { station-id: station-id, user: tx-sender })))
    )
    (asserts! (is-eq (get status station) status-active) err-unauthorized)
    
    (map-set station-visits
      { station-id: station-id, user: tx-sender }
      {
        visit-count: (+ (get visit-count visit-data) u1),
        last-visit: stacks-block-height
      }
    )
    (ok true)
  )
)

;; title: sharpening-station-registry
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


