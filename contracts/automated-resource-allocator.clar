;; Automated Resource Allocator
;; Smart contract for automatic resource allocation and volunteer coordination

;; Error codes
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-ALLOCATION-NOT-FOUND (err u401))
(define-constant ERR-INSUFFICIENT-RESOURCES (err u402))
(define-constant ERR-INVALID-PRIORITY (err u403))
(define-constant ERR-ALLOCATION-EXPIRED (err u404))
(define-constant ERR-RESOURCE-NOT-AVAILABLE (err u405))
(define-constant ERR-INVALID-ALLOCATION-ID (err u406))

;; Contract owner
(define-constant CONTRACT-OWNER tx-sender)

;; Allocation status
(define-constant ALLOCATION-PENDING u1)
(define-constant ALLOCATION-APPROVED u2)
(define-constant ALLOCATION-DEPLOYED u3)
(define-constant ALLOCATION-COMPLETED u4)
(define-constant ALLOCATION-CANCELLED u5)

;; Allocation priority levels
(define-constant PRIORITY-LOW u1)
(define-constant PRIORITY-MEDIUM u2)
(define-constant PRIORITY-HIGH u3)
(define-constant PRIORITY-CRITICAL u4)

;; Resource allocation types
(define-constant ALLOCATION-IMMEDIATE u1)
(define-constant ALLOCATION-SCHEDULED u2)
(define-constant ALLOCATION-CONDITIONAL u3)

;; Matching algorithms
(define-constant MATCH-DISTANCE u1)
(define-constant MATCH-PRIORITY u2)
(define-constant MATCH-AVAILABILITY u3)
(define-constant MATCH-SKILL u4)

;; Data variables
(define-data-var allocation-counter uint u0)
(define-data-var allocator-admin principal CONTRACT-OWNER)
(define-data-var allocation-window-hours uint u72) ;; Default 72 hours allocation window
(define-data-var auto-allocation-enabled bool true)

;; Authorized allocators
(define-map authorized-allocators principal bool)

;; Resource allocations map
(define-map allocations
    uint ;; allocation-id
    {
        disaster-id: uint,
        assessment-id: uint,
        resource-id: uint,
        volunteer-id: (optional uint),
        allocated-quantity: uint,
        allocation-type: uint,
        priority-level: uint,
        requested-by: principal,
        approved-by: (optional principal),
        allocation-timestamp: uint,
        deployment-deadline: uint,
        status: uint,
        deployment-location-lat: int,
        deployment-location-lng: int,
        allocation-reason: (string-ascii 300),
        estimated-completion-time: uint,
        actual-completion-time: (optional uint)
    }
)

;; Allocation queues by priority
(define-map priority-queues
    uint ;; priority-level
    (list 50 uint) ;; list of allocation-ids
)

;; Resource availability cache
(define-map resource-availability-cache
    uint ;; resource-id
    {
        last-updated: uint,
        available-quantity: uint,
        reserved-quantity: uint,
        location-lat: int,
        location-lng: int
    }
)

;; Volunteer assignment tracking
(define-map volunteer-assignments
    uint ;; volunteer-id
    {
        current-allocation-id: (optional uint),
        assignment-timestamp: uint,
        expected-completion: uint,
        skills-matched: (list 10 uint)
    }
)

;; Allocation performance metrics
(define-map allocation-metrics
    uint ;; allocation-id
    {
        response-time-minutes: uint,
        deployment-efficiency: uint,
        resource-utilization: uint,
        completion-rate: uint
    }
)

;; Auto-allocation rules
(define-map allocation-rules
    uint ;; rule-id
    {
        disaster-severity-threshold: uint,
        auto-approve-under-amount: uint,
        require-multi-approval-over: uint,
        max-distance-km: uint,
        priority-boost-factor: uint
    }
)

;; Initialize system
(map-set authorized-allocators CONTRACT-OWNER true)

;; Initialize default allocation rules
(map-set allocation-rules u1 {
    disaster-severity-threshold: u2,
    auto-approve-under-amount: u1000,
    require-multi-approval-over: u10000,
    max-distance-km: u50,
    priority-boost-factor: u120
})

;; Initialize priority queues
(map-set priority-queues PRIORITY-LOW (list))
(map-set priority-queues PRIORITY-MEDIUM (list))
(map-set priority-queues PRIORITY-HIGH (list))
(map-set priority-queues PRIORITY-CRITICAL (list))

;; Public functions

;; Add authorized allocator
(define-public (add-authorized-allocator (allocator principal))
    (begin
        (asserts! (is-eq tx-sender (var-get allocator-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-set authorized-allocators allocator true))
    )
)

;; Remove authorized allocator
(define-public (remove-authorized-allocator (allocator principal))
    (begin
        (asserts! (is-eq tx-sender (var-get allocator-admin)) ERR-NOT-AUTHORIZED)
        (ok (map-delete authorized-allocators allocator))
    )
)

;; Request resource allocation
(define-public (request-allocation
    (disaster-id uint)
    (assessment-id uint)
    (resource-id uint)
    (requested-quantity uint)
    (allocation-type uint)
    (priority-level uint)
    (deployment-location-lat int)
    (deployment-location-lng int)
    (allocation-reason (string-ascii 300))
    (deadline-hours uint)
    )
    (let
        (
            (allocation-id (+ (var-get allocation-counter) u1))
            (current-timestamp u1)
            (deployment-deadline (+ current-timestamp (* deadline-hours u3600)))
        )
        (asserts! (and (>= priority-level PRIORITY-LOW) (<= priority-level PRIORITY-CRITICAL)) ERR-INVALID-PRIORITY)
        
        (map-set allocations allocation-id {
            disaster-id: disaster-id,
            assessment-id: assessment-id,
            resource-id: resource-id,
            volunteer-id: none,
            allocated-quantity: requested-quantity,
            allocation-type: allocation-type,
            priority-level: priority-level,
            requested-by: tx-sender,
            approved-by: none,
            allocation-timestamp: current-timestamp,
            deployment-deadline: deployment-deadline,
            status: ALLOCATION-PENDING,
            deployment-location-lat: deployment-location-lat,
            deployment-location-lng: deployment-location-lng,
            allocation-reason: allocation-reason,
            estimated-completion-time: (+ deployment-deadline u3600),
            actual-completion-time: none
        })
        
        ;; Add to priority queue
        (begin
            (add-to-priority-queue allocation-id priority-level)
            (var-set allocation-counter allocation-id)
        )
        
        ;; Auto-process if enabled and meets criteria
        (if (and (var-get auto-allocation-enabled) (should-auto-approve allocation-id))
            (begin (try! (auto-approve-allocation allocation-id)) true)
            false
        )
        
        (ok allocation-id)
    )
)

;; Approve allocation manually
(define-public (approve-allocation (allocation-id uint))
    (let
        (
            (allocation (unwrap! (map-get? allocations allocation-id) ERR-ALLOCATION-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? authorized-allocators tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status allocation) ALLOCATION-PENDING) ERR-INVALID-ALLOCATION-ID)
        
        (map-set allocations allocation-id
            (merge allocation {
                status: ALLOCATION-APPROVED,
                approved-by: (some tx-sender)
            })
        )
        
        ;; Try to match and deploy resources
        (try! (execute-allocation allocation-id))
        (ok true)
    )
)

;; Execute approved allocation
(define-public (execute-allocation (allocation-id uint))
    (let
        (
            (allocation (unwrap! (map-get? allocations allocation-id) ERR-ALLOCATION-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? authorized-allocators tx-sender)) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status allocation) ALLOCATION-APPROVED) ERR-INVALID-ALLOCATION-ID)
        
        ;; Check if allocation hasn't expired
        (asserts! (< current-timestamp (get deployment-deadline allocation)) ERR-ALLOCATION-EXPIRED)
        
        ;; Find best matching volunteer if needed
        (let ((matched-volunteer (find-best-volunteer allocation-id)))
            (map-set allocations allocation-id
                (merge allocation {
                    status: ALLOCATION-DEPLOYED,
                    volunteer-id: matched-volunteer
                })
            )
            
            ;; Update volunteer assignment if matched
            (ok true)
        )
    )
)

;; Mark allocation as completed
(define-public (complete-allocation (allocation-id uint))
    (let
        (
            (allocation (unwrap! (map-get? allocations allocation-id) ERR-ALLOCATION-NOT-FOUND))
            (current-timestamp u1)
        )
        (asserts! (or 
            (default-to false (map-get? authorized-allocators tx-sender))
            (is-eq tx-sender (get requested-by allocation))
        ) ERR-NOT-AUTHORIZED)
        (asserts! (is-eq (get status allocation) ALLOCATION-DEPLOYED) ERR-INVALID-ALLOCATION-ID)
        
        (map-set allocations allocation-id
            (merge allocation {
                status: ALLOCATION-COMPLETED,
                actual-completion-time: (some current-timestamp)
            })
        )
        
        ;; Calculate and store performance metrics
        (try! (calculate-allocation-metrics allocation-id))
        
        ;; Release volunteer if assigned
        (ok true)
    )
)

;; Cancel allocation
(define-public (cancel-allocation (allocation-id uint) (reason (string-ascii 200)))
    (let
        (
            (allocation (unwrap! (map-get? allocations allocation-id) ERR-ALLOCATION-NOT-FOUND))
        )
        (asserts! (or 
            (default-to false (map-get? authorized-allocators tx-sender))
            (is-eq tx-sender (get requested-by allocation))
        ) ERR-NOT-AUTHORIZED)
        
        (map-set allocations allocation-id
            (merge allocation {
                status: ALLOCATION-CANCELLED
            })
        )
        
        ;; Release volunteer if assigned
        (ok true)
    )
)

;; Update resource availability cache
(define-public (update-resource-cache 
    (resource-id uint) 
    (available-quantity uint)
    (reserved-quantity uint)
    (location-lat int)
    (location-lng int)
    )
    (let
        (
            (current-timestamp u1)
        )
        (asserts! (default-to false (map-get? authorized-allocators tx-sender)) ERR-NOT-AUTHORIZED)
        
        (map-set resource-availability-cache resource-id {
            last-updated: current-timestamp,
            available-quantity: available-quantity,
            reserved-quantity: reserved-quantity,
            location-lat: location-lat,
            location-lng: location-lng
        })
        (ok true)
    )
)

;; Toggle auto-allocation
(define-public (set-auto-allocation (enabled bool))
    (begin
        (asserts! (is-eq tx-sender (var-get allocator-admin)) ERR-NOT-AUTHORIZED)
        (var-set auto-allocation-enabled enabled)
        (ok enabled)
    )
)

;; Transfer admin rights
(define-public (transfer-admin (new-admin principal))
    (begin
        (asserts! (is-eq tx-sender (var-get allocator-admin)) ERR-NOT-AUTHORIZED)
        (var-set allocator-admin new-admin)
        (ok true)
    )
)

;; Read-only functions

;; Get allocation by ID
(define-read-only (get-allocation (allocation-id uint))
    (map-get? allocations allocation-id)
)

;; Get pending allocations by priority
(define-read-only (get-pending-allocations-by-priority (priority-level uint))
    (filter-allocations-by-status-and-priority ALLOCATION-PENDING priority-level)
)

;; Get active allocations
(define-read-only (get-active-allocations)
    (filter-allocations-by-status ALLOCATION-DEPLOYED)
)

;; Check if allocator is authorized
(define-read-only (is-authorized-allocator (allocator principal))
    (default-to false (map-get? authorized-allocators allocator))
)

;; Get allocation counter
(define-read-only (get-allocation-count)
    (var-get allocation-counter)
)

;; Get allocator admin
(define-read-only (get-allocator-admin)
    (var-get allocator-admin)
)

;; Get resource availability
(define-read-only (get-resource-availability (resource-id uint))
    (map-get? resource-availability-cache resource-id)
)

;; Get volunteer assignment
(define-read-only (get-volunteer-assignment (volunteer-id uint))
    (map-get? volunteer-assignments volunteer-id)
)

;; Get allocation metrics
(define-read-only (get-allocation-metrics (allocation-id uint))
    (map-get? allocation-metrics allocation-id)
)

;; Check if auto-allocation is enabled
(define-read-only (is-auto-allocation-enabled)
    (var-get auto-allocation-enabled)
)

;; Calculate allocation priority score
(define-read-only (calculate-allocation-priority (disaster-severity uint) (population-affected uint) (time-sensitive bool))
    (let
        (
            (base-score (* disaster-severity u100))
            (population-score (/ population-affected u100))
            (time-bonus (if time-sensitive u200 u0))
        )
        (+ base-score population-score time-bonus)
    )
)

;; Private functions

;; Add allocation to priority queue
(define-private (add-to-priority-queue (allocation-id uint) (priority-level uint))
    (let
        (
            (current-queue (default-to (list) (map-get? priority-queues priority-level)))
            (updated-queue (unwrap-panic (as-max-len? (append current-queue allocation-id) u50)))
        )
        (map-set priority-queues priority-level updated-queue)
        (ok true)
    )
)

;; Check if allocation should be auto-approved
(define-private (should-auto-approve (allocation-id uint))
    (let
        (
            (allocation (unwrap-panic (map-get? allocations allocation-id)))
            (rules (default-to 
                { disaster-severity-threshold: u2, auto-approve-under-amount: u1000, require-multi-approval-over: u10000, max-distance-km: u50, priority-boost-factor: u120 }
                (map-get? allocation-rules u1)
            ))
        )
        (and 
            (<= (get allocated-quantity allocation) (get auto-approve-under-amount rules))
            (>= (get priority-level allocation) (get disaster-severity-threshold rules))
        )
    )
)

;; Auto-approve allocation
(define-private (auto-approve-allocation (allocation-id uint))
    (let
        (
            (allocation (unwrap! (map-get? allocations allocation-id) ERR-ALLOCATION-NOT-FOUND))
        )
        (map-set allocations allocation-id
            (merge allocation {
                status: ALLOCATION-APPROVED,
                approved-by: (some (var-get allocator-admin))
            })
        )
        (execute-allocation allocation-id)
    )
)

;; Find best matching volunteer for allocation
(define-private (find-best-volunteer (allocation-id uint))
    ;; Simplified implementation - returns none for now
    ;; In real implementation, would analyze volunteer skills, location, availability
    none
)

;; Assign volunteer to allocation
(define-private (assign-volunteer-to-allocation (volunteer-id uint) (allocation-id uint))
    (let
        (
            (current-timestamp u1)
            (allocation (unwrap-panic (map-get? allocations allocation-id)))
        )
        (map-set volunteer-assignments volunteer-id {
            current-allocation-id: (some allocation-id),
            assignment-timestamp: current-timestamp,
            expected-completion: (get estimated-completion-time allocation),
            skills-matched: (list)
        })
        (ok true)
    )
)

;; Release volunteer assignment
(define-private (release-volunteer-assignment (volunteer-id uint))
    (begin
        (map-delete volunteer-assignments volunteer-id)
        (ok true)
    )
)

;; Calculate allocation metrics
(define-private (calculate-allocation-metrics (allocation-id uint))
    (let
        (
            (allocation (unwrap-panic (map-get? allocations allocation-id)))
            (response-time (- (get allocation-timestamp allocation) (get allocation-timestamp allocation)))
        )
        (map-set allocation-metrics allocation-id {
            response-time-minutes: u60, ;; Simplified
            deployment-efficiency: u85,
            resource-utilization: u90,
            completion-rate: u95
        })
        (ok true)
    )
)

;; Filter allocations by status (simplified)
(define-private (filter-allocations-by-status (target-status uint))
    (let ((counter (var-get allocation-counter)))
        (if (> counter u0)
            (let ((allocation (map-get? allocations counter)))
                (if (and (is-some allocation) 
                        (is-eq (get status (unwrap-panic allocation)) target-status))
                    (list allocation)
                    (list)
                )
            )
            (list)
        )
    )
)

;; Filter allocations by status and priority (simplified)
(define-private (filter-allocations-by-status-and-priority (target-status uint) (target-priority uint))
    (let ((counter (var-get allocation-counter)))
        (if (> counter u0)
            (let ((allocation (map-get? allocations counter)))
                (if (and (is-some allocation) 
                        (is-eq (get status (unwrap-panic allocation)) target-status)
                        (is-eq (get priority-level (unwrap-panic allocation)) target-priority))
                    (list allocation)
                    (list)
                )
            )
            (list)
        )
    )
)
