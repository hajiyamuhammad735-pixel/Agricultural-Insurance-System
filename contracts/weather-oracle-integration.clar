;; Weather Oracle Integration Contract
;; Manages weather data feeds and oracle integration for parametric insurance
;; Implements drought and flood detection mechanisms

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-invalid-data (err u102))
(define-constant err-location-not-found (err u103))
(define-constant err-already-exists (err u104))
(define-constant err-threshold-exceeded (err u105))

;; Threshold constants for weather events (in millimeters)
(define-constant drought-threshold u50)  ;; Less than 50mm in 30 days = drought
(define-constant flood-threshold u200)   ;; More than 200mm in 24 hours = flood
(define-constant severe-drought-threshold u25) ;; Less than 25mm in 30 days = severe drought

;; Data Variables
(define-data-var oracle-authority principal contract-owner)
(define-data-var total-locations uint u0)
(define-data-var total-weather-reports uint u0)

;; Data Maps
;; Store weather data by location and date
(define-map weather-data
  { location-id: uint, date: uint }
  {
    rainfall: uint,
    temperature: uint,
    humidity: uint,
    reporter: principal,
    timestamp: uint,
    verified: bool
  }
)

;; Store cumulative rainfall for drought detection
(define-map rainfall-accumulation
  { location-id: uint, period-start: uint }
  {
    total-rainfall: uint,
    days-count: uint,
    last-updated: uint
  }
)

;; Store location registry
(define-map location-registry
  { location-id: uint }
  {
    name: (string-ascii 50),
    latitude: int,
    longitude: int,
    active: bool,
    registered-at: uint
  }
)

;; Store authorized oracles
(define-map authorized-oracles
  { oracle: principal }
  { authorized: bool, reports-count: uint }
)

;; Store weather alerts
(define-map weather-alerts
  { location-id: uint, alert-id: uint }
  {
    alert-type: (string-ascii 20),
    severity: uint,
    triggered-at: uint,
    active: bool
  }
)

;; Read-only functions
(define-read-only (get-weather-data (location-id uint) (date uint))
  (map-get? weather-data { location-id: location-id, date: date })
)

(define-read-only (get-location-info (location-id uint))
  (map-get? location-registry { location-id: location-id })
)

(define-read-only (get-rainfall-accumulation (location-id uint) (period-start uint))
  (map-get? rainfall-accumulation { location-id: location-id, period-start: period-start })
)

(define-read-only (is-authorized-oracle (oracle principal))
  (default-to false (get authorized (map-get? authorized-oracles { oracle: oracle })))
)

(define-read-only (get-alert (location-id uint) (alert-id uint))
  (map-get? weather-alerts { location-id: location-id, alert-id: alert-id })
)

(define-read-only (check-drought-condition (location-id uint) (period-start uint))
  (let
    (
      (accumulation (get-rainfall-accumulation location-id period-start))
    )
    (match accumulation
      acc
        (if (< (get total-rainfall acc) drought-threshold)
          (ok true)
          (ok false)
        )
      (ok false)
    )
  )
)

(define-read-only (check-flood-condition (location-id uint) (date uint))
  (let
    (
      (weather (get-weather-data location-id date))
    )
    (match weather
      data
        (if (> (get rainfall data) flood-threshold)
          (ok true)
          (ok false)
        )
      (ok false)
    )
  )
)

(define-read-only (get-total-locations)
  (ok (var-get total-locations))
)

(define-read-only (get-total-reports)
  (ok (var-get total-weather-reports))
)

;; Public functions
(define-public (register-location (location-id uint) (name (string-ascii 50)) (latitude int) (longitude int))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-authority)) err-owner-only)
    (asserts! (is-none (map-get? location-registry { location-id: location-id })) err-already-exists)
    (map-set location-registry
      { location-id: location-id }
      {
        name: name,
        latitude: latitude,
        longitude: longitude,
        active: true,
        registered-at: stacks-block-height
      }
    )
    (var-set total-locations (+ (var-get total-locations) u1))
    (ok true)
  )
)

(define-public (authorize-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-authority)) err-owner-only)
    (map-set authorized-oracles
      { oracle: oracle }
      { authorized: true, reports-count: u0 }
    )
    (ok true)
  )
)

(define-public (revoke-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-authority)) err-owner-only)
    (map-set authorized-oracles
      { oracle: oracle }
      { authorized: false, reports-count: u0 }
    )
    (ok true)
  )
)

(define-public (submit-weather-data 
  (location-id uint) 
  (date uint) 
  (rainfall uint) 
  (temperature uint) 
  (humidity uint))
  (let
    (
      (location (map-get? location-registry { location-id: location-id }))
      (is-oracle (is-authorized-oracle tx-sender))
    )
    (asserts! is-oracle err-not-authorized)
    (asserts! (is-some location) err-location-not-found)
    (asserts! (and (<= humidity u100) (<= temperature u500)) err-invalid-data)
    
    (map-set weather-data
      { location-id: location-id, date: date }
      {
        rainfall: rainfall,
        temperature: temperature,
        humidity: humidity,
        reporter: tx-sender,
        timestamp: stacks-block-height,
        verified: true
      }
    )
    
    ;; Update oracle report count
    (match (map-get? authorized-oracles { oracle: tx-sender })
      oracle-data
        (map-set authorized-oracles
          { oracle: tx-sender }
          { 
            authorized: (get authorized oracle-data), 
            reports-count: (+ (get reports-count oracle-data) u1) 
          }
        )
      false
    )
    
    (var-set total-weather-reports (+ (var-get total-weather-reports) u1))
    
    ;; Check for flood condition
    (if (> rainfall flood-threshold)
      (trigger-weather-alert location-id date "flood" u3)
      (ok true)
    )
  )
)

(define-public (update-rainfall-accumulation 
  (location-id uint) 
  (period-start uint) 
  (rainfall-amount uint))
  (let
    (
      (current-acc (get-rainfall-accumulation location-id period-start))
    )
    (asserts! (is-authorized-oracle tx-sender) err-not-authorized)
    
    (match current-acc
      acc
        (map-set rainfall-accumulation
          { location-id: location-id, period-start: period-start }
          {
            total-rainfall: (+ (get total-rainfall acc) rainfall-amount),
            days-count: (+ (get days-count acc) u1),
            last-updated: stacks-block-height
          }
        )
      (map-set rainfall-accumulation
        { location-id: location-id, period-start: period-start }
        {
          total-rainfall: rainfall-amount,
          days-count: u1,
          last-updated: stacks-block-height
        }
      )
    )
    
    ;; Check for drought condition
    (let
      (
        (updated-acc (unwrap-panic (get-rainfall-accumulation location-id period-start)))
      )
      (if (and 
            (>= (get days-count updated-acc) u30)
            (< (get total-rainfall updated-acc) drought-threshold))
        (trigger-weather-alert location-id period-start "drought" u2)
        (ok true)
      )
    )
  )
)

(define-public (trigger-weather-alert 
  (location-id uint) 
  (alert-id uint) 
  (alert-type (string-ascii 20)) 
  (severity uint))
  (begin
    (asserts! (is-authorized-oracle tx-sender) err-not-authorized)
    (map-set weather-alerts
      { location-id: location-id, alert-id: alert-id }
      {
        alert-type: alert-type,
        severity: severity,
        triggered-at: stacks-block-height,
        active: true
      }
    )
    (ok true)
  )
)

(define-public (deactivate-alert (location-id uint) (alert-id uint))
  (let
    (
      (alert (map-get? weather-alerts { location-id: location-id, alert-id: alert-id }))
    )
    (asserts! (is-eq tx-sender (var-get oracle-authority)) err-owner-only)
    (asserts! (is-some alert) err-invalid-data)
    
    (map-set weather-alerts
      { location-id: location-id, alert-id: alert-id }
      (merge (unwrap-panic alert) { active: false })
    )
    (ok true)
  )
)

(define-public (update-oracle-authority (new-authority principal))
  (begin
    (asserts! (is-eq tx-sender (var-get oracle-authority)) err-owner-only)
    (var-set oracle-authority new-authority)
    (ok true)
  )
)

;; title: weather-oracle-integration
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

