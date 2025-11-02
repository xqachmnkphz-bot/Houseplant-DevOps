;; Leaf Health Observability Contract
;; Instrument leaves with vision-based SLOs

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-invalid-value (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-already-exists (err u104))

;; Health score thresholds
(define-constant min-health-score u0)
(define-constant max-health-score u100)
(define-constant critical-threshold u30)
(define-constant warning-threshold u50)
(define-constant healthy-threshold u70)

;; Data Variables
(define-data-var observation-counter uint u0)
(define-data-var alert-counter uint u0)
(define-data-var slo-target uint u80)

;; Data Maps
(define-map plant-registry
  { plant-id: uint }
  {
    owner: principal,
    name: (string-ascii 64),
    species: (string-ascii 64),
    registered-at: uint,
    active: bool
  }
)

(define-map health-observations
  { observation-id: uint }
  {
    plant-id: uint,
    observer: principal,
    health-score: uint,
    color-index: uint,
    vitality-score: uint,
    leaf-count: uint,
    timestamp: uint,
    notes: (string-ascii 256)
  }
)

(define-map plant-current-health
  { plant-id: uint }
  {
    latest-score: uint,
    last-updated: uint,
    observation-count: uint,
    average-score: uint
  }
)

(define-map slo-definitions
  { slo-id: uint }
  {
    plant-id: uint,
    metric-name: (string-ascii 64),
    target-value: uint,
    measurement-window: uint,
    created-by: principal,
    active: bool
  }
)

(define-map alerts
  { alert-id: uint }
  {
    plant-id: uint,
    severity: (string-ascii 16),
    message: (string-ascii 256),
    triggered-at: uint,
    acknowledged: bool
  }
)

(define-map authorized-observers
  { observer: principal }
  { authorized: bool }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-observer (observer principal))
  (default-to false (get authorized (map-get? authorized-observers { observer: observer })))
)

(define-private (calculate-aggregate-score (health uint) (color uint) (vitality uint))
  (/ (+ health (+ color vitality)) u3)
)

(define-private (determine-severity (score uint))
  (if (<= score critical-threshold)
    "critical"
    (if (<= score warning-threshold)
      "warning"
      "info"
    )
  )
)

;; Public Functions - Administration
(define-public (register-plant (plant-id uint) (name (string-ascii 64)) (species (string-ascii 64)))
  (let
    (
      (existing-plant (map-get? plant-registry { plant-id: plant-id }))
    )
    (asserts! (is-none existing-plant) err-already-exists)
    (ok (map-set plant-registry
      { plant-id: plant-id }
      {
        owner: tx-sender,
        name: name,
        species: species,
        registered-at: stacks-block-height,
        active: true
      }
    ))
  )
)

(define-public (authorize-observer (observer principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set authorized-observers
      { observer: observer }
      { authorized: true }
    ))
  )
)

(define-public (revoke-observer (observer principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set authorized-observers
      { observer: observer }
      { authorized: false }
    ))
  )
)

(define-public (set-slo-target (new-target uint))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (asserts! (and (>= new-target min-health-score) (<= new-target max-health-score)) err-invalid-value)
    (ok (var-set slo-target new-target))
  )
)

;; Public Functions - Observations
(define-public (record-observation 
    (plant-id uint)
    (health-score uint)
    (color-index uint)
    (vitality-score uint)
    (leaf-count uint)
    (notes (string-ascii 256))
  )
  (let
    (
      (observation-id (+ (var-get observation-counter) u1))
      (plant (unwrap! (map-get? plant-registry { plant-id: plant-id }) err-not-found))
      (aggregate-score (calculate-aggregate-score health-score color-index vitality-score))
      (current-health (map-get? plant-current-health { plant-id: plant-id }))
    )
    (asserts! (or (is-contract-owner) (is-authorized-observer tx-sender)) err-unauthorized)
    (asserts! (get active plant) err-invalid-value)
    (asserts! (and (<= health-score max-health-score) (<= color-index max-health-score)) err-invalid-value)
    (asserts! (<= vitality-score max-health-score) err-invalid-value)
    
    ;; Store observation
    (map-set health-observations
      { observation-id: observation-id }
      {
        plant-id: plant-id,
        observer: tx-sender,
        health-score: health-score,
        color-index: color-index,
        vitality-score: vitality-score,
        leaf-count: leaf-count,
        timestamp: stacks-block-height,
        notes: notes
      }
    )
    
    ;; Update current health
    (match current-health
      health-data
      (map-set plant-current-health
        { plant-id: plant-id }
        {
          latest-score: aggregate-score,
          last-updated: stacks-block-height,
          observation-count: (+ (get observation-count health-data) u1),
          average-score: (/ (+ (* (get average-score health-data) (get observation-count health-data)) aggregate-score)
                           (+ (get observation-count health-data) u1))
        }
      )
      (map-set plant-current-health
        { plant-id: plant-id }
        {
          latest-score: aggregate-score,
          last-updated: stacks-block-height,
          observation-count: u1,
          average-score: aggregate-score
        }
      )
    )
    
    (var-set observation-counter observation-id)
    
    ;; Check if alert needed
    (if (<= aggregate-score warning-threshold)
      (unwrap! (create-alert plant-id aggregate-score) err-invalid-value)
      u0
    )
    
    (ok observation-id)
  )
)

(define-public (create-slo
    (plant-id uint)
    (metric-name (string-ascii 64))
    (target-value uint)
    (measurement-window uint)
  )
  (let
    (
      (slo-id (+ u1 (default-to u0 (some (var-get observation-counter)))))
      (plant (unwrap! (map-get? plant-registry { plant-id: plant-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner plant)) err-unauthorized)
    (asserts! (and (>= target-value min-health-score) (<= target-value max-health-score)) err-invalid-value)
    
    (ok (map-set slo-definitions
      { slo-id: slo-id }
      {
        plant-id: plant-id,
        metric-name: metric-name,
        target-value: target-value,
        measurement-window: measurement-window,
        created-by: tx-sender,
        active: true
      }
    ))
  )
)

;; Public Functions - Alerts
(define-public (create-alert (plant-id uint) (score uint))
  (let
    (
      (alert-id (+ (var-get alert-counter) u1))
      (severity (determine-severity score))
      (message (concat "Plant health degraded: score " (unwrap-panic (to-string score))))
    )
    (map-set alerts
      { alert-id: alert-id }
      {
        plant-id: plant-id,
        severity: severity,
        message: message,
        triggered-at: stacks-block-height,
        acknowledged: false
      }
    )
    (var-set alert-counter alert-id)
    (ok alert-id)
  )
)

(define-public (acknowledge-alert (alert-id uint))
  (let
    (
      (alert (unwrap! (map-get? alerts { alert-id: alert-id }) err-not-found))
    )
    (ok (map-set alerts
      { alert-id: alert-id }
      (merge alert { acknowledged: true })
    ))
  )
)

;; Read-Only Functions
(define-read-only (get-plant-info (plant-id uint))
  (map-get? plant-registry { plant-id: plant-id })
)

(define-read-only (get-current-health (plant-id uint))
  (map-get? plant-current-health { plant-id: plant-id })
)

(define-read-only (get-observation (observation-id uint))
  (map-get? health-observations { observation-id: observation-id })
)

(define-read-only (get-slo (slo-id uint))
  (map-get? slo-definitions { slo-id: slo-id })
)

(define-read-only (get-alert (alert-id uint))
  (map-get? alerts { alert-id: alert-id })
)

(define-read-only (get-slo-target)
  (var-get slo-target)
)

(define-read-only (is-observer-authorized (observer principal))
  (is-authorized-observer observer)
)

(define-read-only (get-observation-count)
  (var-get observation-counter)
)

(define-read-only (get-alert-count)
  (var-get alert-counter)
)

;; Helper function to convert uint to string (simplified)
(define-private (to-string (value uint))
  (if (is-eq value u0) (some "0")
  (if (is-eq value u1) (some "1")
  (if (is-eq value u2) (some "2")
  (if (is-eq value u3) (some "3")
  (if (is-eq value u4) (some "4")
  (if (is-eq value u5) (some "5")
  (some "N/A")))))))
)

;; title: leaf-health-observability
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

