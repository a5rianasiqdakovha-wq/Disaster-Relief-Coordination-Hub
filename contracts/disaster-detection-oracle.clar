;; Disaster Detection Oracle
;; Multi-source disaster detection using satellite imagery, seismic data, and social media

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-DISASTER-NOT-FOUND (err u101))
(define-constant ERR-INVALID-SEVERITY (err u102))
(define-constant ERR-INVALID-COORDINATES (err u103))
(define-constant ERR-SOURCE-NOT-VERIFIED (err u104))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Disaster severity levels
(define-constant SEVERITY-LOW u1)
(define-constant SEVERITY-MEDIUM u2)
(define-constant SEVERITY-HIGH u3)
(define-constant SEVERITY-CRITICAL u4)

;; Data source types
(define-constant SOURCE-SATELLITE u1)
(define-constant SOURCE-SEISMIC u2)
(define-constant SOURCE-SOCIAL-MEDIA u3)
(define-constant SOURCE-GOVERNMENT u4)

;; Data variables
(define-data-var disaster-counter uint u0)
(define-data-var oracle-admin principal CONTRACT-OWNER)

;; Verified data sources map
(define-map verified-sources principal bool)

;; Disasters map - stores disaster information
(define-map disasters
    uint ;; disaster-id
    {
        disaster-type: (string-ascii 50),
        severity: uint,
        latitude: int,
        longitude: int,
        affected-area-radius: uint, ;; in kilometers
        timestamp: uint,
        source-type: uint,
        source-address: principal,
        is-active: bool,
        verification-count: uint
    }
)

;; Disaster alerts map - for subscriptions
(define-map disaster-alerts
    { subscriber: principal, disaster-id: uint }
    { alert-timestamp: uint, acknowledged: bool }
)

;; Region watch list - areas being monitored
(define-map region-watchlist
    { latitude: int, longitude: int, radius: uint }
    { watcher: principal, watch-timestamp: uint }
)

;; Initialize verified sources
(map-set verified-sources CONTRACT-OWNER true)

;; Public functions

;; Add a new verified data source
(define-public (add-verified-source (source principal))
    (begin
        (asserts! (is-eq tx-sender (var-get oracle-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-set verified-sources source true))
    )
)

;; Remove a verified data source
(define-public (remove-verified-source (source principal))
    (begin
        (asserts! (is-eq tx-sender (var-get oracle-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-delete verified-sources source))
    )
)

;; Report a new disaster
(define-public (report-disaster 
    (disaster-type (string-ascii 50))
    (severity uint)
    (latitude int)
    (longitude int)
    (affected-area-radius uint)
    (source-type uint)
    )
    (let
        (
            (disaster-id (+ (var-get disaster-counter) u1))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? verified-sources tx-sender)) ERR-SOURCE-NOT-VERIFIED)
        (asserts! (and (>= severity SEVERITY-LOW) (<= severity SEVERITY-CRITICAL)) ERR-INVALID-SEVERITY)
        (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
        (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
        
        (map-set disasters disaster-id {
            disaster-type: disaster-type,
            severity: severity,
            latitude: latitude,
            longitude: longitude,
            affected-area-radius: affected-area-radius,
            timestamp: current-timestamp,
            source-type: source-type,
            source-address: tx-sender,
            is-active: true,
            verification-count: u1
        })
        
        (var-set disaster-counter disaster-id)
        (ok disaster-id)
    )
)

;; Update disaster severity or status
(define-public (update-disaster-status (disaster-id uint) (new-severity uint) (is-active bool))
    (let
        (
            (disaster (unwrap! (map-get? disasters disaster-id) ERR-DISASTER-NOT-FOUND))
        )
        (asserts! (default-to false (map-get? verified-sources tx-sender)) ERR-SOURCE-NOT-VERIFIED)
        (asserts! (and (>= new-severity SEVERITY-LOW) (<= new-severity SEVERITY-CRITICAL)) ERR-INVALID-SEVERITY)
        
        (map-set disasters disaster-id
            (merge disaster {
                severity: new-severity,
                is-active: is-active,
                verification-count: (+ (get verification-count disaster) u1)
            })
        )
        (ok true)
    )
)

;; Subscribe to disaster alerts for a specific area
(define-public (subscribe-to-alerts (latitude int) (longitude int) (radius uint))
    (begin
        (map-set region-watchlist 
            { latitude: latitude, longitude: longitude, radius: radius }
            { watcher: tx-sender, watch-timestamp: u1 }
        )
        (ok true)
    )
)

;; Acknowledge a disaster alert
(define-public (acknowledge-alert (disaster-id uint))
    (begin
        (map-set disaster-alerts
            { subscriber: tx-sender, disaster-id: disaster-id }
            { 
                alert-timestamp: u1,
                acknowledged: true
            }
        )
        (ok true)
    )
)

;; Transfer oracle admin rights
(define-public (transfer-admin (new-admin principal))
    (begin
        (asserts! (is-eq tx-sender (var-get oracle-admin)) ERR-NOT-AUTHORIZED)
        (var-set oracle-admin new-admin)
        (ok true)
    )
)

;; Read-only functions

;; Get disaster information by ID
(define-read-only (get-disaster (disaster-id uint))
    (map-get? disasters disaster-id)
)

;; Get active disasters by checking recent entries
(define-read-only (get-active-disasters)
    (let ((counter (var-get disaster-counter)))
        (filter-active-disasters counter)
    )
)

;; Check if a source is verified
(define-read-only (is-verified-source (source principal))
    (default-to false (map-get? verified-sources source))
)

;; Get current disaster counter
(define-read-only (get-disaster-count)
    (var-get disaster-counter)
)

;; Get oracle admin
(define-read-only (get-oracle-admin)
    (var-get oracle-admin)
)

;; Check if user is subscribed to alerts in a region
(define-read-only (is-subscribed-to-region (subscriber principal) (latitude int) (longitude int) (radius uint))
    (is-some (map-get? region-watchlist { latitude: latitude, longitude: longitude, radius: radius }))
)

;; Get disaster alert status
(define-read-only (get-alert-status (subscriber principal) (disaster-id uint))
    (map-get? disaster-alerts { subscriber: subscriber, disaster-id: disaster-id })
)

;; Private functions

;; Filter active disasters (simplified implementation)
(define-private (filter-active-disasters (counter uint))
    (if (> counter u0)
        (let ((disaster (map-get? disasters counter)))
            (if (and (is-some disaster) (get is-active (unwrap-panic disaster)))
                (list disaster)
                (list)
            )
        )
        (list)
    )
)
