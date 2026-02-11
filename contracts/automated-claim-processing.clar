;; Automated Claim Processing Contract
;; Manages insurance policies and automated claim payouts based on parametric triggers

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-authorized (err u201))
(define-constant err-invalid-policy (err u202))
(define-constant err-insufficient-funds (err u203))
(define-constant err-policy-expired (err u204))
(define-constant err-policy-not-active (err u205))
(define-constant err-claim-already-processed (err u206))
(define-constant err-trigger-not-met (err u207))
(define-constant err-invalid-parameters (err u208))

;; Policy status constants
(define-constant status-active u1)
(define-constant status-expired u2)
(define-constant status-claimed u3)
(define-constant status-cancelled u4)

;; Data Variables
(define-data-var contract-admin principal contract-owner)
(define-data-var total-policies uint u0)
(define-data-var total-claims-paid uint u0)
(define-data-var total-premium-collected uint u0)
(define-data-var reserve-pool uint u0)
(define-data-var minimum-premium uint u100000) ;; 0.1 STX in micro-STX

;; Data Maps
;; Store insurance policies
(define-map insurance-policies
  { policy-id: uint }
  {
    policy-holder: principal,
    coverage-amount: uint,
    premium-paid: uint,
    location-id: uint,
    trigger-type: (string-ascii 20),
    trigger-threshold: uint,
    start-date: uint,
    end-date: uint,
    status: uint,
    created-at: uint
  }
)

;; Store claims
(define-map claims
  { claim-id: uint }
  {
    policy-id: uint,
    claimant: principal,
    claim-amount: uint,
    trigger-data: uint,
    filed-at: uint,
    processed-at: uint,
    approved: bool,
    paid: bool
  }
)

;; Track policy holder's policies
(define-map holder-policies
  { holder: principal, index: uint }
  { policy-id: uint }
)

(define-map holder-policy-count
  { holder: principal }
  { count: uint }
)

;; Track claim history
(define-map policy-claims
  { policy-id: uint }
  { claim-count: uint, total-paid: uint }
)

;; Payout multipliers based on severity (in percentage)
(define-map severity-multipliers
  { severity: uint }
  { multiplier: uint }
)

;; Read-only functions
(define-read-only (get-policy (policy-id uint))
  (map-get? insurance-policies { policy-id: policy-id })
)

(define-read-only (get-claim (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

(define-read-only (get-holder-policy-count (holder principal))
  (default-to { count: u0 } (map-get? holder-policy-count { holder: holder }))
)

(define-read-only (get-holder-policy (holder principal) (index uint))
  (map-get? holder-policies { holder: holder, index: index })
)

(define-read-only (get-policy-claims (policy-id uint))
  (map-get? policy-claims { policy-id: policy-id })
)

(define-read-only (get-reserve-pool)
  (ok (var-get reserve-pool))
)

(define-read-only (get-total-policies)
  (ok (var-get total-policies))
)

(define-read-only (get-total-claims-paid)
  (ok (var-get total-claims-paid))
)

(define-read-only (is-policy-active (policy-id uint))
  (match (get-policy policy-id)
    policy
      (ok (and 
        (is-eq (get status policy) status-active)
        (>= stacks-block-height (get start-date policy))
        (<= stacks-block-height (get end-date policy))
      ))
    (ok false)
  )
)

(define-read-only (calculate-payout (policy-id uint) (severity uint))
  (match (get-policy policy-id)
    policy
      (let
        (
          (base-amount (get coverage-amount policy))
          (multiplier (default-to u100 (get multiplier (map-get? severity-multipliers { severity: severity }))))
        )
        (ok (/ (* base-amount multiplier) u100))
      )
    (err err-invalid-policy)
  )
)

;; Public functions - Policy Management
(define-public (create-policy 
  (location-id uint)
  (coverage-amount uint)
  (premium uint)
  (trigger-type (string-ascii 20))
  (trigger-threshold uint)
  (duration-blocks uint))
  (let
    (
      (policy-id (+ (var-get total-policies) u1))
      (holder-count (get count (get-holder-policy-count tx-sender)))
    )
    (asserts! (>= premium (var-get minimum-premium)) err-invalid-parameters)
    (asserts! (> coverage-amount u0) err-invalid-parameters)
    (asserts! (> duration-blocks u0) err-invalid-parameters)
    
    ;; Transfer premium to contract
    (try! (stx-transfer? premium tx-sender (as-contract tx-sender)))
    
    ;; Create policy
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        policy-holder: tx-sender,
        coverage-amount: coverage-amount,
        premium-paid: premium,
        location-id: location-id,
        trigger-type: trigger-type,
        trigger-threshold: trigger-threshold,
        start-date: stacks-block-height,
        end-date: (+ stacks-block-height duration-blocks),
        status: status-active,
        created-at: stacks-block-height
      }
    )
    
    ;; Track holder's policies
    (map-set holder-policies
      { holder: tx-sender, index: holder-count }
      { policy-id: policy-id }
    )
    
    (map-set holder-policy-count
      { holder: tx-sender }
      { count: (+ holder-count u1) }
    )
    
    ;; Update totals
    (var-set total-policies policy-id)
    (var-set total-premium-collected (+ (var-get total-premium-collected) premium))
    (var-set reserve-pool (+ (var-get reserve-pool) premium))
    
    (ok policy-id)
  )
)

(define-public (file-claim 
  (policy-id uint)
  (trigger-data uint))
  (let
    (
      (policy (unwrap! (get-policy policy-id) err-invalid-policy))
      (claim-id (+ (var-get total-claims-paid) u1))
    )
    (asserts! (is-eq (get policy-holder policy) tx-sender) err-not-authorized)
    (asserts! (is-eq (get status policy) status-active) err-policy-not-active)
    (asserts! (>= stacks-block-height (get start-date policy)) err-policy-not-active)
    (asserts! (<= stacks-block-height (get end-date policy)) err-policy-expired)
    
    ;; Verify trigger condition is met
    (asserts! (>= trigger-data (get trigger-threshold policy)) err-trigger-not-met)
    
    ;; Create claim
    (map-set claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        claimant: tx-sender,
        claim-amount: (get coverage-amount policy),
        trigger-data: trigger-data,
        filed-at: stacks-block-height,
        processed-at: u0,
        approved: false,
        paid: false
      }
    )
    
    (ok claim-id)
  )
)

(define-public (process-claim (claim-id uint) (approved bool))
  (let
    (
      (claim (unwrap! (get-claim claim-id) err-invalid-policy))
      (policy (unwrap! (get-policy (get policy-id claim)) err-invalid-policy))
    )
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (is-eq (get processed-at claim) u0) err-claim-already-processed)
    
    (if approved
      (begin
        ;; Process payout
        (let
          (
            (payout-amount (get claim-amount claim))
          )
          (asserts! (>= (var-get reserve-pool) payout-amount) err-insufficient-funds)
          
          ;; Transfer payout
          (try! (as-contract (stx-transfer? payout-amount tx-sender (get claimant claim))))
          
          ;; Update claim status
          (map-set claims
            { claim-id: claim-id }
            (merge claim { 
              processed-at: stacks-block-height,
              approved: true,
              paid: true
            })
          )
          
          ;; Update policy status
          (map-set insurance-policies
            { policy-id: (get policy-id claim) }
            (merge policy { status: status-claimed })
          )
          
          ;; Update claim history
          (match (get-policy-claims (get policy-id claim))
            history
              (map-set policy-claims
                { policy-id: (get policy-id claim) }
                {
                  claim-count: (+ (get claim-count history) u1),
                  total-paid: (+ (get total-paid history) payout-amount)
                }
              )
            (map-set policy-claims
              { policy-id: (get policy-id claim) }
              { claim-count: u1, total-paid: payout-amount }
            )
          )
          
          ;; Update totals
          (var-set total-claims-paid (+ (var-get total-claims-paid) u1))
          (var-set reserve-pool (- (var-get reserve-pool) payout-amount))
          
          (ok true)
        )
      )
      (begin
        ;; Reject claim
        (map-set claims
          { claim-id: claim-id }
          (merge claim { 
            processed-at: stacks-block-height,
            approved: false,
            paid: false
          })
        )
        (ok false)
      )
    )
  )
)

(define-public (cancel-policy (policy-id uint))
  (let
    (
      (policy (unwrap! (get-policy policy-id) err-invalid-policy))
    )
    (asserts! (is-eq (get policy-holder policy) tx-sender) err-not-authorized)
    (asserts! (is-eq (get status policy) status-active) err-policy-not-active)
    
    ;; Update policy status
    (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy { status: status-cancelled })
    )
    
    (ok true)
  )
)

(define-public (set-severity-multiplier (severity uint) (multiplier uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (asserts! (and (> multiplier u0) (<= multiplier u200)) err-invalid-parameters)
    
    (map-set severity-multipliers
      { severity: severity }
      { multiplier: multiplier }
    )
    (ok true)
  )
)

(define-public (update-minimum-premium (new-minimum uint))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set minimum-premium new-minimum)
    (ok true)
  )
)

(define-public (update-contract-admin (new-admin principal))
  (begin
    (asserts! (is-eq tx-sender (var-get contract-admin)) err-owner-only)
    (var-set contract-admin new-admin)
    (ok true)
  )
)

(define-public (add-to-reserve (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set reserve-pool (+ (var-get reserve-pool) amount))
    (ok true)
  )
)

;; Initialize severity multipliers
(map-set severity-multipliers { severity: u1 } { multiplier: u50 })  ;; Low severity = 50%
(map-set severity-multipliers { severity: u2 } { multiplier: u100 }) ;; Medium severity = 100%
(map-set severity-multipliers { severity: u3 } { multiplier: u150 }) ;; High severity = 150%

;; title: automated-claim-processing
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

