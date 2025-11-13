;; Test Utilization Manager Smart Contract
;; Analyze test ordering patterns, identify overutilization, implement restrictions,
;; educate providers, and optimize testing appropriateness

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-restricted (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-duplicate-order (err u105))

;; Restriction types
(define-constant restriction-hard-stop u1)
(define-constant restriction-soft-stop u2)
(define-constant restriction-interval u3)
(define-constant restriction-indication u4)

;; Order status
(define-constant status-pending u0)
(define-constant status-approved u1)
(define-constant status-restricted u2)
(define-constant status-override u3)
(define-constant status-cancelled u4)

;; Data Variables
(define-data-var test-nonce uint u0)
(define-data-var order-nonce uint u0)
(define-data-var provider-nonce uint u0)
(define-data-var restriction-nonce uint u0)
(define-data-var education-nonce uint u0)

;; Data Maps

;; Test catalog
(define-map tests
  { test-id: uint }
  {
    test-code: (string-ascii 32),
    test-name: (string-ascii 128),
    category: (string-ascii 64),
    cost: uint,
    requires-indication: bool,
    active: bool
  }
)

;; Provider registry
(define-map providers
  { provider-id: uint }
  {
    npi: (string-ascii 16),
    name: (string-ascii 128),
    department: (string-ascii 64),
    active: bool,
    total-orders: uint
  }
)

;; Test orders
(define-map orders
  { order-id: uint }
  {
    test-id: uint,
    provider-id: uint,
    patient-id: (string-ascii 64),
    order-date: uint,
    indication: (optional (string-ascii 256)),
    status: uint,
    override-reason: (optional (string-ascii 256)),
    approved-by: (optional principal)
  }
)

;; Restriction rules
(define-map restrictions
  { restriction-id: uint }
  {
    test-id: uint,
    restriction-type: uint,
    interval-blocks: uint,
    requires-override: bool,
    active: bool,
    description: (string-ascii 256)
  }
)

;; Educational interventions
(define-map education-log
  { education-id: uint }
  {
    provider-id: uint,
    intervention-date: uint,
    topic: (string-ascii 128),
    acknowledged: bool,
    follow-up-required: bool
  }
)

;; Provider utilization metrics
(define-map provider-metrics
  { provider-id: uint, period: uint }
  {
    total-orders: uint,
    restricted-orders: uint,
    override-requests: uint,
    total-cost: uint
  }
)

;; Test utilization tracking
(define-map test-utilization
  { test-id: uint, period: uint }
  {
    order-count: uint,
    unique-providers: uint,
    total-cost: uint,
    restriction-hits: uint
  }
)

;; Last order tracking for interval restrictions
(define-map last-test-order
  { patient-id: (string-ascii 64), test-id: uint }
  { order-date: uint, order-id: uint }
)

;; Read-only functions

(define-read-only (get-test (test-id uint))
  (map-get? tests { test-id: test-id })
)

(define-read-only (get-provider (provider-id uint))
  (map-get? providers { provider-id: provider-id })
)

(define-read-only (get-order (order-id uint))
  (map-get? orders { order-id: order-id })
)

(define-read-only (get-restriction (restriction-id uint))
  (map-get? restrictions { restriction-id: restriction-id })
)

(define-read-only (get-provider-metrics (provider-id uint) (period uint))
  (map-get? provider-metrics { provider-id: provider-id, period: period })
)

(define-read-only (get-test-utilization (test-id uint) (period uint))
  (map-get? test-utilization { test-id: test-id, period: period })
)

(define-read-only (get-last-test-order (patient-id (string-ascii 64)) (test-id uint))
  (map-get? last-test-order { patient-id: patient-id, test-id: test-id })
)

(define-read-only (check-interval-restriction
  (patient-id (string-ascii 64))
  (test-id uint)
  (required-interval uint)
  )
  (let
    (
      (last-order (map-get? last-test-order { patient-id: patient-id, test-id: test-id }))
    )
    (match last-order
      order-info (ok (>= (- block-height (get order-date order-info)) required-interval))
      (ok true)
    )
  )
)

;; Public functions

;; Register test in catalog
(define-public (register-test
  (test-code (string-ascii 32))
  (test-name (string-ascii 128))
  (category (string-ascii 64))
  (cost uint)
  (requires-indication bool)
  )
  (let
    (
      (test-id (+ (var-get test-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set tests
      { test-id: test-id }
      {
        test-code: test-code,
        test-name: test-name,
        category: category,
        cost: cost,
        requires-indication: requires-indication,
        active: true
      }
    )
    
    (var-set test-nonce test-id)
    (ok test-id)
  )
)

;; Register provider
(define-public (register-provider
  (npi (string-ascii 16))
  (name (string-ascii 128))
  (department (string-ascii 64))
  )
  (let
    (
      (provider-id (+ (var-get provider-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set providers
      { provider-id: provider-id }
      {
        npi: npi,
        name: name,
        department: department,
        active: true,
        total-orders: u0
      }
    )
    
    (var-set provider-nonce provider-id)
    (ok provider-id)
  )
)

;; Create restriction rule
(define-public (create-restriction
  (test-id uint)
  (restriction-type uint)
  (interval-blocks uint)
  (requires-override bool)
  (description (string-ascii 256))
  )
  (let
    (
      (restriction-id (+ (var-get restriction-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? tests { test-id: test-id })) err-not-found)
    
    (map-set restrictions
      { restriction-id: restriction-id }
      {
        test-id: test-id,
        restriction-type: restriction-type,
        interval-blocks: interval-blocks,
        requires-override: requires-override,
        active: true,
        description: description
      }
    )
    
    (var-set restriction-nonce restriction-id)
    (ok restriction-id)
  )
)

;; Submit test order
(define-public (submit-order
  (test-id uint)
  (provider-id uint)
  (patient-id (string-ascii 64))
  (indication-opt (optional (string-ascii 256)))
  )
  (let
    (
      (order-id (+ (var-get order-nonce) u1))
      (test (unwrap! (map-get? tests { test-id: test-id }) err-not-found))
      (provider (unwrap! (map-get? providers { provider-id: provider-id }) err-not-found))
    )
    (asserts! (get active test) err-invalid-status)
    (asserts! (get active provider) err-unauthorized)
    
    ;; Check if indication required
    (if (get requires-indication test)
      (asserts! (is-some indication-opt) err-restricted)
      true
    )
    
    ;; Record order
    (map-set orders
      { order-id: order-id }
      {
        test-id: test-id,
        provider-id: provider-id,
        patient-id: patient-id,
        order-date: block-height,
        indication: indication-opt,
        status: status-approved,
        override-reason: none,
        approved-by: none
      }
    )
    
    ;; Update last order tracking
    (map-set last-test-order
      { patient-id: patient-id, test-id: test-id }
      { order-date: block-height, order-id: order-id }
    )
    
    ;; Update provider total orders
    (map-set providers
      { provider-id: provider-id }
      (merge provider { total-orders: (+ (get total-orders provider) u1) })
    )
    
    (var-set order-nonce order-id)
    (ok order-id)
  )
)

;; Request override for restricted test
(define-public (request-override
  (order-id uint)
  (override-reason (string-ascii 256))
  )
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
    )
    (asserts! (is-eq (get status order) status-restricted) err-invalid-status)
    
    (map-set orders
      { order-id: order-id }
      (merge order {
        status: status-override,
        override-reason: (some override-reason)
      })
    )
    
    (ok true)
  )
)

;; Approve override
(define-public (approve-override (order-id uint))
  (let
    (
      (order (unwrap! (map-get? orders { order-id: order-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-eq (get status order) status-override) err-invalid-status)
    
    (map-set orders
      { order-id: order-id }
      (merge order {
        status: status-approved,
        approved-by: (some tx-sender)
      })
    )
    
    (ok true)
  )
)

;; Record educational intervention
(define-public (record-education
  (provider-id uint)
  (topic (string-ascii 128))
  (follow-up-required bool)
  )
  (let
    (
      (education-id (+ (var-get education-nonce) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (is-some (map-get? providers { provider-id: provider-id })) err-not-found)
    
    (map-set education-log
      { education-id: education-id }
      {
        provider-id: provider-id,
        intervention-date: block-height,
        topic: topic,
        acknowledged: false,
        follow-up-required: follow-up-required
      }
    )
    
    (var-set education-nonce education-id)
    (ok education-id)
  )
)

;; Acknowledge education
(define-public (acknowledge-education (education-id uint))
  (let
    (
      (education (unwrap! (map-get? education-log { education-id: education-id }) err-not-found))
    )
    (map-set education-log
      { education-id: education-id }
      (merge education { acknowledged: true })
    )
    
    (ok true)
  )
)

;; Update utilization metrics
(define-public (update-metrics
  (provider-id uint)
  (period uint)
  (total-orders uint)
  (restricted-orders uint)
  (override-requests uint)
  (total-cost uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set provider-metrics
      { provider-id: provider-id, period: period }
      {
        total-orders: total-orders,
        restricted-orders: restricted-orders,
        override-requests: override-requests,
        total-cost: total-cost
      }
    )
    
    (ok true)
  )
)

;; Deactivate restriction
(define-public (deactivate-restriction (restriction-id uint))
  (let
    (
      (restriction (unwrap! (map-get? restrictions { restriction-id: restriction-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set restrictions
      { restriction-id: restriction-id }
      (merge restriction { active: false })
    )
    
    (ok true)
  )
)


;; title: test-utilization-manager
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

