;; Need Assessment Engine
;; AI-powered assessment of disaster impact and resource requirements

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u300))
(define-constant ERR-ASSESSMENT-NOT-FOUND (err u301))
(define-constant ERR-INVALID-PRIORITY (err u302))
(define-constant ERR-INVALID-POPULATION (err u303))
(define-constant ERR-INVALID-COORDINATES (err u304))
(define-constant ERR-ASSESSMENT-ALREADY-EXISTS (err u305))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)

;; Infrastructure damage levels
(define-constant DAMAGE-NONE u0)
(define-constant DAMAGE-MINOR u1)
(define-constant DAMAGE-MODERATE u2)
(define-constant DAMAGE-SEVERE u3)
(define-constant DAMAGE-TOTAL u4)

;; Assessment status
(define-constant STATUS-PENDING u1)
(define-constant STATUS-IN-PROGRESS u2)
(define-constant STATUS-COMPLETED u3)
(define-constant STATUS-UPDATED u4)

;; Resource requirement types
(define-constant REQUIREMENT-MEDICAL u1)
(define-constant REQUIREMENT-FOOD u2)
(define-constant REQUIREMENT-WATER u3)
(define-constant REQUIREMENT-SHELTER u4)
(define-constant REQUIREMENT-TRANSPORT u5)
(define-constant REQUIREMENT-RESCUE u6)

;; Data variables
(define-data-var assessment-counter uint u0)
(define-data-var engine-admin principal CONTRACT-OWNER)
(define-data-var global-multiplier uint u100) ;; Base multiplier for calculations

;; Authorized assessors
(define-map authorized-assessors principal bool)

;; Need assessments map
(define-map assessments
    uint ;; assessment-id
    {
        disaster-id: uint,
        affected-area-lat: int,
        affected-area-lng: int,
        affected-radius: uint, ;; in kilometers
        population-affected: uint,
        infrastructure-damage: uint,
        assessment-timestamp: uint,
        assessor: principal,
        priority-score: uint,
        status: uint,
        last-updated: uint
    }
)

;; Resource requirements map
(define-map resource-requirements
    { assessment-id: uint, requirement-type: uint }
    {
        required-quantity: uint,
        required-unit: (string-ascii 20),
        urgency-hours: uint,
        estimated-cost: uint,
        justification: (string-ascii 300)
    }
)

;; Population impact factors
(define-map impact-factors
    uint ;; disaster-severity (from disaster oracle)
    {
        base-impact-rate: uint, ;; percentage of population affected per severity
        infrastructure-multiplier: uint,
        resource-multiplier: uint
    }
)

;; Regional vulnerability data
(define-map vulnerability-data
    { latitude: int, longitude: int, radius: uint }
    {
        population-density: uint,
        infrastructure-resilience: uint,
        resource-accessibility: uint,
        historical-impact-score: uint
    }
)

;; Initialize system
(map-set authorized-assessors CONTRACT-OWNER true)

;; Initialize default impact factors
(map-set impact-factors u1 { base-impact-rate: u10, infrastructure-multiplier: u110, resource-multiplier: u120 })
(map-set impact-factors u2 { base-impact-rate: u25, infrastructure-multiplier: u130, resource-multiplier: u150 })
(map-set impact-factors u3 { base-impact-rate: u50, infrastructure-multiplier: u160, resource-multiplier: u200 })
(map-set impact-factors u4 { base-impact-rate: u80, infrastructure-multiplier: u200, resource-multiplier: u300 })

;; Public functions

;; Add authorized assessor
(define-public (add-authorized-assessor (assessor principal))
    (begin
        (asserts! (is-eq tx-sender (var-get engine-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-set authorized-assessors assessor true))
    )
)

;; Remove authorized assessor
(define-public (remove-authorized-assessor (assessor principal))
    (begin
        (asserts! (is-eq tx-sender (var-get engine-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-delete authorized-assessors assessor))
    )
)

;; Create new disaster impact assessment
(define-public (create-assessment
    (disaster-id uint)
    (affected-area-lat int)
    (affected-area-lng int)
    (affected-radius uint)
    (population-affected uint)
    (infrastructure-damage uint)
    )
    (let
        (
            (assessment-id (+ (var-get assessment-counter) u1))
            (current-timestamp u1)
            (priority (calculate-priority-score population-affected infrastructure-damage affected-radius))
        )
        (asserts! (default-to false (map-get? authorized-assessors tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= affected-area-lat -90000000) (<= affected-area-lat 90000000)) ERR-INVALID-COORDINATES)
        (asserts! (and (>= affected-area-lng -180000000) (<= affected-area-lng 180000000)) ERR-INVALID-COORDINATES)
        (asserts! (> population-affected u0) ERR-INVALID-POPULATION)
        
        (map-set assessments assessment-id {
            disaster-id: disaster-id,
            affected-area-lat: affected-area-lat,
            affected-area-lng: affected-area-lng,
            affected-radius: affected-radius,
            population-affected: population-affected,
            infrastructure-damage: infrastructure-damage,
            assessment-timestamp: current-timestamp,
            assessor: tx-sender,
            priority-score: priority,
            status: STATUS-PENDING,
            last-updated: current-timestamp
        })
        
        (var-set assessment-counter assessment-id)
        (ok assessment-id)
    )
)

;; Add resource requirement to assessment
(define-public (add-resource-requirement
    (assessment-id uint)
    (requirement-type uint)
    (required-quantity uint)
    (required-unit (string-ascii 20))
    (urgency-hours uint)
    (estimated-cost uint)
    (justification (string-ascii 300))
    )
    (let
        (
            (assessment (unwrap! (map-get? assessments assessment-id) ERR-ASSESSMENT-NOT-FOUND))
        )
        (asserts! (default-to false (map-get? authorized-assessors tx-sender)) ERR-NOT-AUTHORIZED)
        
        (map-set resource-requirements
            { assessment-id: assessment-id, requirement-type: requirement-type }
            {
                required-quantity: required-quantity,
                required-unit: required-unit,
                urgency-hours: urgency-hours,
                estimated-cost: estimated-cost,
                justification: justification
            }
        )
        
        ;; Update assessment status
        (map-set assessments assessment-id
            (merge assessment {
                status: STATUS-IN-PROGRESS,
                last-updated: u1
            })
        )
        
        (ok true)
    )
)

;; Update assessment status
(define-public (update-assessment-status (assessment-id uint) (new-status uint))
    (let
        (
            (assessment (unwrap! (map-get? assessments assessment-id) ERR-ASSESSMENT-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? authorized-assessors tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= new-status STATUS-PENDING) (<= new-status STATUS-UPDATED)) ERR-INVALID-PRIORITY)
        
        (map-set assessments assessment-id
            (merge assessment {
                status: new-status,
                last-updated: current-timestamp
            })
        )
        (ok true)
    )
)

;; Update vulnerability data for a region
(define-public (update-vulnerability-data
    (latitude int)
    (longitude int)
    (radius uint)
    (population-density uint)
    (infrastructure-resilience uint)
    (resource-accessibility uint)
    (historical-impact-score uint)
    )
    (begin
        (asserts! (default-to false (map-get? authorized-assessors tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
        (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
        
        (map-set vulnerability-data
            { latitude: latitude, longitude: longitude, radius: radius }
            {
                population-density: population-density,
                infrastructure-resilience: infrastructure-resilience,
                resource-accessibility: resource-accessibility,
                historical-impact-score: historical-impact-score
            }
        )
        (ok true)
    )
)

;; Recalculate priority score for assessment
(define-public (recalculate-priority (assessment-id uint))
    (let
        (
            (assessment (unwrap! (map-get? assessments assessment-id) ERR-ASSESSMENT-NOT-FOUND))
            (new-priority (calculate-priority-score 
                (get population-affected assessment)
                (get infrastructure-damage assessment)
                (get affected-radius assessment)
            ))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? authorized-assessors tx-sender)) ERR-NOT-AUTHORIZED)
        
        (map-set assessments assessment-id
            (merge assessment {
                priority-score: new-priority,
                status: STATUS-UPDATED,
                last-updated: current-timestamp
            })
        )
        (ok new-priority)
    )
)

;; Transfer admin rights
(define-public (transfer-admin (new-admin principal))
    (begin
        (asserts! (is-eq tx-sender (var-get engine-admin)) ERR-NOT-AUTHORIZED)
        (var-set engine-admin new-admin)
        (ok true)
    )
)

;; Read-only functions

;; Get assessment by ID
(define-read-only (get-assessment (assessment-id uint))
    (map-get? assessments assessment-id)
)

;; Get resource requirement
(define-read-only (get-resource-requirement (assessment-id uint) (requirement-type uint))
    (map-get? resource-requirements { assessment-id: assessment-id, requirement-type: requirement-type })
)

;; Get high priority assessments
(define-read-only (get-high-priority-assessments)
    (filter-assessments-by-priority PRIORITY-HIGH)
)

;; Get critical priority assessments
(define-read-only (get-critical-assessments)
    (filter-assessments-by-priority PRIORITY-CRITICAL)
)

;; Check if assessor is authorized
(define-read-only (is-authorized-assessor (assessor principal))
    (default-to false (map-get? authorized-assessors assessor))
)

;; Get assessment counter
(define-read-only (get-assessment-count)
    (var-get assessment-counter)
)

;; Get engine admin
(define-read-only (get-engine-admin)
    (var-get engine-admin)
)

;; Get vulnerability data for region
(define-read-only (get-vulnerability-data (latitude int) (longitude int) (radius uint))
    (map-get? vulnerability-data { latitude: latitude, longitude: longitude, radius: radius })
)

;; Calculate total resource cost for assessment
(define-read-only (calculate-total-assessment-cost (assessment-id uint))
    (+ (get-requirement-cost assessment-id REQUIREMENT-MEDICAL)
       (get-requirement-cost assessment-id REQUIREMENT-FOOD)
       (get-requirement-cost assessment-id REQUIREMENT-WATER)
       (get-requirement-cost assessment-id REQUIREMENT-SHELTER)
       (get-requirement-cost assessment-id REQUIREMENT-TRANSPORT)
       (get-requirement-cost assessment-id REQUIREMENT-RESCUE)
    )
)

;; Get impact factor for disaster severity
(define-read-only (get-impact-factor (disaster-severity uint))
    (map-get? impact-factors disaster-severity)
)

;; Private functions

;; Calculate priority score based on multiple factors
(define-private (calculate-priority-score (population uint) (infrastructure-damage uint) (radius uint))
    (let
        (
            (population-score (* population u1))
            (damage-score (* infrastructure-damage u25))
            (area-score (* radius u2))
            (total-score (+ population-score damage-score area-score))
        )
        (if (>= total-score u1000)
            PRIORITY-CRITICAL
            (if (>= total-score u500)
                PRIORITY-HIGH
                (if (>= total-score u200)
                    PRIORITY-MEDIUM
                    PRIORITY-LOW
                )
            )
        )
    )
)

;; Filter assessments by priority (simplified)
(define-private (filter-assessments-by-priority (target-priority uint))
    (let ((counter (var-get assessment-counter)))
        (if (> counter u0)
            (let ((assessment (map-get? assessments counter)))
                (if (and (is-some assessment) 
                        (is-eq (get priority-score (unwrap-panic assessment)) target-priority))
                    (list assessment)
                    (list)
                )
            )
            (list)
        )
    )
)

;; Get resource requirement cost
(define-private (get-requirement-cost (assessment-id uint) (requirement-type uint))
    (let ((requirement (map-get? resource-requirements { assessment-id: assessment-id, requirement-type: requirement-type })))
        (if (is-some requirement)
            (get estimated-cost (unwrap-panic requirement))
            u0
        )
    )
)
