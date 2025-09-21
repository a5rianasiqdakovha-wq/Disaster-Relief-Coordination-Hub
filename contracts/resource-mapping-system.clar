;; Resource Mapping System
;; Real-time mapping of available emergency resources and volunteer capabilities

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u200))
(define-constant ERR-RESOURCE-NOT-FOUND (err u201))
(define-constant ERR-VOLUNTEER-NOT-FOUND (err u202))
(define-constant ERR-INVALID-STATUS (err u203))
(define-constant ERR-INVALID-COORDINATES (err u204))
(define-constant ERR-RESOURCE-ALREADY-ALLOCATED (err u205))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Resource types
(define-constant RESOURCE-MEDICAL u1)
(define-constant RESOURCE-FOOD u2)
(define-constant RESOURCE-WATER u3)
(define-constant RESOURCE-SHELTER u4)
(define-constant RESOURCE-TRANSPORT u5)
(define-constant RESOURCE-EQUIPMENT u6)

;; Resource status
(define-constant STATUS-AVAILABLE u1)
(define-constant STATUS-ALLOCATED u2)
(define-constant STATUS-DEPLOYED u3)
(define-constant STATUS-MAINTENANCE u4)

;; Volunteer skills
(define-constant SKILL-MEDICAL u1)
(define-constant SKILL-RESCUE u2)
(define-constant SKILL-LOGISTICS u3)
(define-constant SKILL-COMMUNICATION u4)
(define-constant SKILL-TECHNICAL u5)

;; Data variables
(define-data-var resource-counter uint u0)
(define-data-var volunteer-counter uint u0)
(define-data-var system-admin principal CONTRACT-OWNER)

;; Resource providers map
(define-map resource-providers principal bool)

;; Resources map - stores resource information
(define-map resources
    uint ;; resource-id
    {
        resource-type: uint,
        name: (string-ascii 100),
        description: (string-ascii 200),
        quantity: uint,
        unit: (string-ascii 20),
        latitude: int,
        longitude: int,
        status: uint,
        provider: principal,
        contact-info: (string-ascii 100),
        last-updated: uint,
        allocated-to: (optional principal)
    }
)

;; Volunteers map - stores volunteer information
(define-map volunteers
    uint ;; volunteer-id
    {
        name: (string-ascii 100),
        skills: (list 10 uint),
        availability: bool,
        latitude: int,
        longitude: int,
        contact-info: (string-ascii 100),
        volunteer-address: principal,
        certification-level: uint,
        last-updated: uint,
        assigned-task: (optional uint)
    }
)

;; Resource allocation history
(define-map allocation-history
    { resource-id: uint, allocation-timestamp: uint }
    {
        allocated-by: principal,
        allocated-to: principal,
        allocation-reason: (string-ascii 200),
        expected-return: uint
    }
)

;; Geographic resource clusters
(define-map resource-clusters
    { latitude: int, longitude: int, radius: uint }
    { resource-count: uint, last-updated: uint }
)

;; Initialize system
(map-set resource-providers CONTRACT-OWNER true)

;; Public functions

;; Add authorized resource provider
(define-public (add-resource-provider (provider principal))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-set resource-providers provider true))
    )
)

;; Remove resource provider
(define-public (remove-resource-provider (provider principal))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-delete resource-providers provider))
    )
)

;; Register a new resource
(define-public (register-resource
    (resource-type uint)
    (name (string-ascii 100))
    (description (string-ascii 200))
    (quantity uint)
    (unit (string-ascii 20))
    (latitude int)
    (longitude int)
    (contact-info (string-ascii 100))
    )
    (let
        (
            (resource-id (+ (var-get resource-counter) u1))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? resource-providers tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
        (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
        
        (map-set resources resource-id {
            resource-type: resource-type,
            name: name,
            description: description,
            quantity: quantity,
            unit: unit,
            latitude: latitude,
            longitude: longitude,
            status: STATUS-AVAILABLE,
            provider: tx-sender,
            contact-info: contact-info,
            last-updated: current-timestamp,
            allocated-to: none
        })
        
        (var-set resource-counter resource-id)
        (ok resource-id)
    )
)

;; Register a volunteer
(define-public (register-volunteer
    (name (string-ascii 100))
    (skills (list 10 uint))
    (latitude int)
    (longitude int)
    (contact-info (string-ascii 100))
    (certification-level uint)
    )
    (let
        (
            (volunteer-id (+ (var-get volunteer-counter) u1))
            (current-timestamp u1)
        )
        (asserts! (and (>= latitude -90000000) (<= latitude 90000000)) ERR-INVALID-COORDINATES)
        (asserts! (and (>= longitude -180000000) (<= longitude 180000000)) ERR-INVALID-COORDINATES)
        
        (map-set volunteers volunteer-id {
            name: name,
            skills: skills,
            availability: true,
            latitude: latitude,
            longitude: longitude,
            contact-info: contact-info,
            volunteer-address: tx-sender,
            certification-level: certification-level,
            last-updated: current-timestamp,
            assigned-task: none
        })
        
        (var-set volunteer-counter volunteer-id)
        (ok volunteer-id)
    )
)

;; Update resource status
(define-public (update-resource-status (resource-id uint) (new-status uint))
    (let
        (
            (resource (unwrap! (map-get? resources resource-id) ERR-RESOURCE-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (is-eq tx-sender (get provider resource)) ERR-NOT-AUTHORIZED)
        (asserts! (and (>= new-status STATUS-AVAILABLE) (<= new-status STATUS-MAINTENANCE)) ERR-INVALID-STATUS)
        
        (map-set resources resource-id
            (merge resource {
                status: new-status,
                last-updated: current-timestamp
            })
        )
        (ok true)
    )
)

;; Update volunteer availability
(define-public (update-volunteer-availability (volunteer-id uint) (availability bool))
    (let
        (
            (volunteer (unwrap! (map-get? volunteers volunteer-id) ERR-VOLUNTEER-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (is-eq tx-sender (get volunteer-address volunteer)) ERR-NOT-AUTHORIZED)
        
        (map-set volunteers volunteer-id
            (merge volunteer {
                availability: availability,
                last-updated: current-timestamp
            })
        )
        (ok true)
    )
)

;; Allocate resource to a recipient
(define-public (allocate-resource 
    (resource-id uint) 
    (recipient principal) 
    (allocation-reason (string-ascii 200))
    (expected-return uint)
    )
    (let
        (
            (resource (unwrap! (map-get? resources resource-id) ERR-RESOURCE-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? resource-providers tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status resource) STATUS-AVAILABLE) ERR-RESOURCE-ALREADY-ALLOCATED)
        
        ;; Update resource status to allocated
        (map-set resources resource-id
            (merge resource {
                status: STATUS-ALLOCATED,
                allocated-to: (some recipient),
                last-updated: current-timestamp
            })
        )
        
        ;; Record allocation history
        (map-set allocation-history
            { resource-id: resource-id, allocation-timestamp: current-timestamp }
            {
                allocated-by: tx-sender,
                allocated-to: recipient,
                allocation-reason: allocation-reason,
                expected-return: expected-return
            }
        )
        
        (ok true)
    )
)

;; Assign task to volunteer
(define-public (assign-volunteer-task (volunteer-id uint) (task-id uint))
    (let
        (
            (volunteer (unwrap! (map-get? volunteers volunteer-id) ERR-VOLUNTEER-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? resource-providers tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (get availability volunteer) ERR-NOT-AUTHORIZED)
        
        (map-set volunteers volunteer-id
            (merge volunteer {
                assigned-task: (some task-id),
                availability: false,
                last-updated: current-timestamp
            })
        )
        (ok true)
    )
)

;; Transfer system admin rights
(define-public (transfer-admin (new-admin principal))
    (begin
        (asserts! (is-eq tx-sender (var-get system-admin)) ERR-NOT-AUTHORIZED)
        (var-set system-admin new-admin)
        (ok true)
    )
)

;; Read-only functions

;; Get resource information
(define-read-only (get-resource (resource-id uint))
    (map-get? resources resource-id)
)

;; Get volunteer information
(define-read-only (get-volunteer (volunteer-id uint))
    (map-get? volunteers volunteer-id)
)

;; Get available resources by type
(define-read-only (get-available-resources-by-type (resource-type uint))
    (filter-resources-by-type-and-status resource-type STATUS-AVAILABLE)
)

;; Get available volunteers by skill
(define-read-only (get-available-volunteers-by-skill (skill uint))
    (filter-volunteers-by-skill-and-availability skill true)
)

;; Get resources in geographic area
(define-read-only (get-resources-in-area (center-lat int) (center-lng int) (radius uint))
    (filter-resources-in-area center-lat center-lng radius)
)

;; Get volunteers in geographic area
(define-read-only (get-volunteers-in-area (center-lat int) (center-lng int) (radius uint))
    (filter-volunteers-in-area center-lat center-lng radius)
)

;; Check if provider is authorized
(define-read-only (is-authorized-provider (provider principal))
    (default-to false (map-get? resource-providers provider))
)

;; Get resource counter
(define-read-only (get-resource-count)
    (var-get resource-counter)
)

;; Get volunteer counter
(define-read-only (get-volunteer-count)
    (var-get volunteer-counter)
)

;; Get system admin
(define-read-only (get-system-admin)
    (var-get system-admin)
)

;; Get allocation history
(define-read-only (get-allocation-history (resource-id uint) (timestamp uint))
    (map-get? allocation-history { resource-id: resource-id, allocation-timestamp: timestamp })
)

;; Private functions

;; Filter resources by type and status (simplified)
(define-private (filter-resources-by-type-and-status (resource-type uint) (status uint))
    (let ((counter (var-get resource-counter)))
        (if (> counter u0)
            (let ((resource (map-get? resources counter)))
                (if (and (is-some resource) 
                        (is-eq (get resource-type (unwrap-panic resource)) resource-type)
                        (is-eq (get status (unwrap-panic resource)) status))
                    (list resource)
                    (list)
                )
            )
            (list)
        )
    )
)

;; Filter volunteers by skill and availability (simplified)
(define-private (filter-volunteers-by-skill-and-availability (skill uint) (availability bool))
    (let ((counter (var-get volunteer-counter)))
        (if (> counter u0)
            (let ((volunteer (map-get? volunteers counter)))
                (if (and (is-some volunteer) 
                        (is-eq (get availability (unwrap-panic volunteer)) availability))
                    (list volunteer)
                    (list)
                )
            )
            (list)
        )
    )
)

;; Filter resources in geographic area (simplified)
(define-private (filter-resources-in-area (center-lat int) (center-lng int) (radius uint))
    (let ((counter (var-get resource-counter)))
        (if (> counter u0)
            (let ((resource (map-get? resources counter)))
                (if (is-some resource)
                    (list resource)
                    (list)
                )
            )
            (list)
        )
    )
)

;; Filter volunteers in geographic area (simplified)
(define-private (filter-volunteers-in-area (center-lat int) (center-lng int) (radius uint))
    (let ((counter (var-get volunteer-counter)))
        (if (> counter u0)
            (let ((volunteer (map-get? volunteers counter)))
                (if (is-some volunteer)
                    (list volunteer)
                    (list)
                )
            )
            (list)
        )
    )
)
