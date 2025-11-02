;; Irrigation Rollout Controller Contract
;; Canary releases moisture with auto-rollbacks

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-invalid-value (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-deployment-active (err u204))
(define-constant err-deployment-failed (err u205))

;; Irrigation levels (ml per day)
(define-constant min-irrigation-level u0)
(define-constant max-irrigation-level u1000)
(define-constant safe-increment u50)
(define-constant emergency-threshold u30)

;; Deployment strategies
(define-constant strategy-canary "canary")
(define-constant strategy-blue-green "blue-green")
(define-constant strategy-progressive "progressive")

;; Data Variables
(define-data-var deployment-counter uint u0)
(define-data-var rollback-counter uint u0)
(define-data-var global-safety-mode bool false)

;; Data Maps
(define-map irrigation-zones
  { zone-id: uint }
  {
    name: (string-ascii 64),
    owner: principal,
    current-level: uint,
    target-level: uint,
    plant-count: uint,
    active: bool,
    created-at: uint
  }
)

(define-map deployment-history
  { deployment-id: uint }
  {
    zone-id: uint,
    strategy: (string-ascii 32),
    initial-level: uint,
    target-level: uint,
    current-step: uint,
    total-steps: uint,
    started-at: uint,
    completed-at: (optional uint),
    status: (string-ascii 16),
    deployed-by: principal
  }
)

(define-map canary-metrics
  { deployment-id: uint }
  {
    zone-id: uint,
    canary-percentage: uint,
    health-before: uint,
    health-after: uint,
    measured-at: uint,
    passed: bool
  }
)

(define-map rollback-records
  { rollback-id: uint }
  {
    deployment-id: uint,
    zone-id: uint,
    reason: (string-ascii 256),
    previous-level: uint,
    restored-level: uint,
    triggered-at: uint,
    automatic: bool
  }
)

(define-map zone-health-snapshots
  { zone-id: uint, snapshot-time: uint }
  {
    average-health: uint,
    plant-count: uint,
    irrigation-level: uint
  }
)

(define-map authorized-operators
  { operator: principal }
  { authorized: bool }
)

;; Private Functions
(define-private (is-contract-owner)
  (is-eq tx-sender contract-owner)
)

(define-private (is-authorized-operator (operator principal))
  (default-to false (get authorized (map-get? authorized-operators { operator: operator })))
)

(define-private (calculate-next-level (current uint) (target uint) (steps uint) (current-step uint))
  (let
    (
      (total-change (if (> target current) (- target current) (- current target)))
      (step-size (/ total-change steps))
      (increment (* step-size current-step))
    )
    (if (> target current)
      (+ current increment)
      (- current increment)
    )
  )
)

(define-private (is-safe-change (current uint) (proposed uint))
  (let
    (
      (change (if (> proposed current) (- proposed current) (- current proposed)))
    )
    (<= change safe-increment)
  )
)

(define-private (should-rollback (health-score uint))
  (<= health-score emergency-threshold)
)

;; Public Functions - Zone Management
(define-public (create-zone (zone-id uint) (name (string-ascii 64)) (initial-level uint) (plant-count uint))
  (let
    (
      (existing-zone (map-get? irrigation-zones { zone-id: zone-id }))
    )
    (asserts! (is-none existing-zone) err-deployment-active)
    (asserts! (<= initial-level max-irrigation-level) err-invalid-value)
    (asserts! (> plant-count u0) err-invalid-value)
    
    (ok (map-set irrigation-zones
      { zone-id: zone-id }
      {
        name: name,
        owner: tx-sender,
        current-level: initial-level,
        target-level: initial-level,
        plant-count: plant-count,
        active: true,
        created-at: stacks-block-height
      }
    ))
  )
)

(define-public (authorize-operator (operator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set authorized-operators
      { operator: operator }
      { authorized: true }
    ))
  )
)

(define-public (revoke-operator (operator principal))
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (map-set authorized-operators
      { operator: operator }
      { authorized: false }
    ))
  )
)

(define-public (enable-safety-mode)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (var-set global-safety-mode true))
  )
)

(define-public (disable-safety-mode)
  (begin
    (asserts! (is-contract-owner) err-owner-only)
    (ok (var-set global-safety-mode false))
  )
)

;; Public Functions - Deployments
(define-public (start-deployment
    (zone-id uint)
    (strategy (string-ascii 32))
    (target-level uint)
    (steps uint)
  )
  (let
    (
      (deployment-id (+ (var-get deployment-counter) u1))
      (zone (unwrap! (map-get? irrigation-zones { zone-id: zone-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-authorized-operator tx-sender)) err-unauthorized)
    (asserts! (get active zone) err-invalid-value)
    (asserts! (<= target-level max-irrigation-level) err-invalid-value)
    (asserts! (> steps u0) err-invalid-value)
    (asserts! (not (var-get global-safety-mode)) err-deployment-failed)
    
    (map-set deployment-history
      { deployment-id: deployment-id }
      {
        zone-id: zone-id,
        strategy: strategy,
        initial-level: (get current-level zone),
        target-level: target-level,
        current-step: u0,
        total-steps: steps,
        started-at: stacks-block-height,
        completed-at: none,
        status: "in-progress",
        deployed-by: tx-sender
      }
    )
    
    (map-set irrigation-zones
      { zone-id: zone-id }
      (merge zone { target-level: target-level })
    )
    
    (var-set deployment-counter deployment-id)
    (ok deployment-id)
  )
)

(define-public (advance-deployment (deployment-id uint))
  (let
    (
      (deployment (unwrap! (map-get? deployment-history { deployment-id: deployment-id }) err-not-found))
      (zone (unwrap! (map-get? irrigation-zones { zone-id: (get zone-id deployment) }) err-not-found))
      (next-step (+ (get current-step deployment) u1))
      (next-level (calculate-next-level 
                    (get initial-level deployment)
                    (get target-level deployment)
                    (get total-steps deployment)
                    next-step))
    )
    (asserts! (or (is-contract-owner) (is-authorized-operator tx-sender)) err-unauthorized)
    (asserts! (is-eq (get status deployment) "in-progress") err-deployment-failed)
    (asserts! (< (get current-step deployment) (get total-steps deployment)) err-deployment-failed)
    
    ;; Update zone level
    (map-set irrigation-zones
      { zone-id: (get zone-id deployment) }
      (merge zone { current-level: next-level })
    )
    
    ;; Update deployment status
    (if (is-eq next-step (get total-steps deployment))
      (map-set deployment-history
        { deployment-id: deployment-id }
        (merge deployment {
          current-step: next-step,
          status: "completed",
          completed-at: (some stacks-block-height)
        })
      )
      (map-set deployment-history
        { deployment-id: deployment-id }
        (merge deployment { current-step: next-step })
      )
    )
    
    (ok next-level)
  )
)

(define-public (record-canary-result
    (deployment-id uint)
    (canary-percentage uint)
    (health-before uint)
    (health-after uint)
  )
  (let
    (
      (deployment (unwrap! (map-get? deployment-history { deployment-id: deployment-id }) err-not-found))
      (passed (>= health-after health-before))
    )
    (asserts! (or (is-contract-owner) (is-authorized-operator tx-sender)) err-unauthorized)
    (asserts! (<= canary-percentage u100) err-invalid-value)
    
    (map-set canary-metrics
      { deployment-id: deployment-id }
      {
        zone-id: (get zone-id deployment),
        canary-percentage: canary-percentage,
        health-before: health-before,
        health-after: health-after,
        measured-at: stacks-block-height,
        passed: passed
      }
    )
    
    ;; Auto-rollback if health degraded
    (if (not passed)
      (begin
        (try! (trigger-rollback deployment-id "Canary health check failed" true))
        true
      )
      true
    )
    
    (ok passed)
  )
)

(define-public (trigger-rollback (deployment-id uint) (reason (string-ascii 256)) (automatic bool))
  (let
    (
      (rollback-id (+ (var-get rollback-counter) u1))
      (deployment (unwrap! (map-get? deployment-history { deployment-id: deployment-id }) err-not-found))
      (zone (unwrap! (map-get? irrigation-zones { zone-id: (get zone-id deployment) }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-authorized-operator tx-sender)) err-unauthorized)
    
    ;; Restore previous level
    (map-set irrigation-zones
      { zone-id: (get zone-id deployment) }
      (merge zone { 
        current-level: (get initial-level deployment),
        target-level: (get initial-level deployment)
      })
    )
    
    ;; Update deployment status
    (map-set deployment-history
      { deployment-id: deployment-id }
      (merge deployment {
        status: "rolled-back",
        completed-at: (some stacks-block-height)
      })
    )
    
    ;; Record rollback
    (map-set rollback-records
      { rollback-id: rollback-id }
      {
        deployment-id: deployment-id,
        zone-id: (get zone-id deployment),
        reason: reason,
        previous-level: (get current-level zone),
        restored-level: (get initial-level deployment),
        triggered-at: stacks-block-height,
        automatic: automatic
      }
    )
    
    (var-set rollback-counter rollback-id)
    (ok rollback-id)
  )
)

(define-public (snapshot-zone-health (zone-id uint) (average-health uint))
  (let
    (
      (zone (unwrap! (map-get? irrigation-zones { zone-id: zone-id }) err-not-found))
    )
    (asserts! (or (is-contract-owner) (is-authorized-operator tx-sender)) err-unauthorized)
    
    ;; Auto-rollback check
    (if (should-rollback average-health)
      (var-set global-safety-mode true)
      true
    )
    
    (ok (map-set zone-health-snapshots
      { zone-id: zone-id, snapshot-time: stacks-block-height }
      {
        average-health: average-health,
        plant-count: (get plant-count zone),
        irrigation-level: (get current-level zone)
      }
    ))
  )
)

;; Read-Only Functions
(define-read-only (get-zone-info (zone-id uint))
  (map-get? irrigation-zones { zone-id: zone-id })
)

(define-read-only (get-deployment (deployment-id uint))
  (map-get? deployment-history { deployment-id: deployment-id })
)

(define-read-only (get-canary-metrics (deployment-id uint))
  (map-get? canary-metrics { deployment-id: deployment-id })
)

(define-read-only (get-rollback (rollback-id uint))
  (map-get? rollback-records { rollback-id: rollback-id })
)

(define-read-only (get-zone-snapshot (zone-id uint) (snapshot-time uint))
  (map-get? zone-health-snapshots { zone-id: zone-id, snapshot-time: snapshot-time })
)

(define-read-only (is-operator-authorized (operator principal))
  (is-authorized-operator operator)
)

(define-read-only (get-deployment-count)
  (var-get deployment-counter)
)

(define-read-only (get-rollback-count)
  (var-get rollback-counter)
)

(define-read-only (is-safety-mode-enabled)
  (var-get global-safety-mode)
)

;; title: irrigation-rollout-controller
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

