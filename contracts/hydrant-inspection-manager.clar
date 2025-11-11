;; Municipal Fire Hydrant Inspection Manager
;; Smart contract for scheduling flow testing, documenting inspections,
;; coordinating repairs, tracking maintenance, and ensuring water supply adequacy

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-hydrant-not-found (err u102))
(define-constant err-invalid-hydrant (err u103))
(define-constant err-inspection-not-found (err u104))
(define-constant err-invalid-flow-rate (err u105))
(define-constant err-invalid-pressure (err u106))
(define-constant err-repair-not-found (err u107))
(define-constant err-already-exists (err u108))

;; Data Variables
(define-data-var hydrant-counter uint u0)
(define-data-var inspection-counter uint u0)
(define-data-var repair-counter uint u0)

;; Hydrant status types
(define-constant status-operational u1)
(define-constant status-needs-repair u2)
(define-constant status-out-of-service u3)
(define-constant status-under-maintenance u4)

;; Data Maps

;; Authorized inspectors
(define-map authorized-inspectors principal bool)

;; Hydrant registry
(define-map hydrants
  { hydrant-id: uint }
  {
    location: (string-ascii 256),
    latitude: int,
    longitude: int,
    installation-date: uint,
    manufacturer: (string-ascii 100),
    model: (string-ascii 100),
    size: uint,
    status: uint,
    last-inspection: uint,
    next-inspection-due: uint,
    total-inspections: uint,
    is-active: bool
  }
)

;; Inspection records
(define-map inspections
  { inspection-id: uint }
  {
    hydrant-id: uint,
    inspector: principal,
    inspection-date: uint,
    flow-rate-gpm: uint,
    static-pressure-psi: uint,
    residual-pressure-psi: uint,
    test-duration-minutes: uint,
    passed: bool,
    notes: (string-ascii 500),
    issues-found: (list 10 (string-ascii 100)),
    water-clarity: (string-ascii 50),
    operational-status: uint
  }
)

;; Repair records
(define-map repairs
  { repair-id: uint }
  {
    hydrant-id: uint,
    inspection-id: uint,
    reported-by: principal,
    reported-date: uint,
    description: (string-ascii 500),
    priority: uint,
    assigned-to: (optional principal),
    scheduled-date: (optional uint),
    completed-date: (optional uint),
    cost: uint,
    parts-replaced: (list 10 (string-ascii 100)),
    is-completed: bool,
    verification-inspector: (optional principal)
  }
)

;; Flow test schedules
(define-map test-schedules
  { hydrant-id: uint }
  {
    scheduled-date: uint,
    assigned-inspector: (optional principal),
    is-completed: bool,
    priority: uint
  }
)

;; Inspector records
(define-map inspector-stats
  { inspector: principal }
  {
    total-inspections: uint,
    total-repairs-found: uint,
    certification-date: uint,
    certification-expiry: uint
  }
)

;; Public Functions

;; Administrative Functions

(define-public (add-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-inspectors inspector true))
  )
)

(define-public (remove-inspector (inspector principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (ok (map-set authorized-inspectors inspector false))
  )
)

;; Hydrant Management

(define-public (register-hydrant
  (location (string-ascii 256))
  (latitude int)
  (longitude int)
  (installation-date uint)
  (manufacturer (string-ascii 100))
  (model (string-ascii 100))
  (size uint)
)
  (let
    (
      (new-hydrant-id (+ (var-get hydrant-counter) u1))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set hydrants
      { hydrant-id: new-hydrant-id }
      {
        location: location,
        latitude: latitude,
        longitude: longitude,
        installation-date: installation-date,
        manufacturer: manufacturer,
        model: model,
        size: size,
        status: status-operational,
        last-inspection: u0,
        next-inspection-due: (+ block-height u52560),
        total-inspections: u0,
        is-active: true
      }
    )
    (var-set hydrant-counter new-hydrant-id)
    (ok new-hydrant-id)
  )
)

(define-public (update-hydrant-status (hydrant-id uint) (new-status uint))
  (let
    (
      (hydrant (unwrap! (map-get? hydrants { hydrant-id: hydrant-id }) err-hydrant-not-found))
    )
    (asserts! (is-authorized-inspector tx-sender) err-not-authorized)
    (ok (map-set hydrants
      { hydrant-id: hydrant-id }
      (merge hydrant { status: new-status })
    ))
  )
)

;; Inspection Management

(define-public (record-inspection
  (hydrant-id uint)
  (flow-rate-gpm uint)
  (static-pressure-psi uint)
  (residual-pressure-psi uint)
  (test-duration-minutes uint)
  (passed bool)
  (notes (string-ascii 500))
  (issues (list 10 (string-ascii 100)))
  (water-clarity (string-ascii 50))
  (operational-status uint)
)
  (let
    (
      (new-inspection-id (+ (var-get inspection-counter) u1))
      (hydrant (unwrap! (map-get? hydrants { hydrant-id: hydrant-id }) err-hydrant-not-found))
      (inspector-info (default-to 
        { total-inspections: u0, total-repairs-found: u0, certification-date: u0, certification-expiry: u0 }
        (map-get? inspector-stats { inspector: tx-sender })
      ))
    )
    (asserts! (is-authorized-inspector tx-sender) err-not-authorized)
    (asserts! (> flow-rate-gpm u0) err-invalid-flow-rate)
    (asserts! (> static-pressure-psi u0) err-invalid-pressure)
    
    ;; Record inspection
    (map-set inspections
      { inspection-id: new-inspection-id }
      {
        hydrant-id: hydrant-id,
        inspector: tx-sender,
        inspection-date: block-height,
        flow-rate-gpm: flow-rate-gpm,
        static-pressure-psi: static-pressure-psi,
        residual-pressure-psi: residual-pressure-psi,
        test-duration-minutes: test-duration-minutes,
        passed: passed,
        notes: notes,
        issues-found: issues,
        water-clarity: water-clarity,
        operational-status: operational-status
      }
    )
    
    ;; Update hydrant record
    (map-set hydrants
      { hydrant-id: hydrant-id }
      (merge hydrant {
        last-inspection: block-height,
        next-inspection-due: (+ block-height u52560),
        total-inspections: (+ (get total-inspections hydrant) u1),
        status: operational-status
      })
    )
    
    ;; Update inspector stats
    (map-set inspector-stats
      { inspector: tx-sender }
      (merge inspector-info {
        total-inspections: (+ (get total-inspections inspector-info) u1)
      })
    )
    
    (var-set inspection-counter new-inspection-id)
    (ok new-inspection-id)
  )
)

;; Repair Management

(define-public (create-repair-request
  (hydrant-id uint)
  (inspection-id uint)
  (description (string-ascii 500))
  (priority uint)
)
  (let
    (
      (new-repair-id (+ (var-get repair-counter) u1))
      (hydrant (unwrap! (map-get? hydrants { hydrant-id: hydrant-id }) err-hydrant-not-found))
    )
    (asserts! (is-authorized-inspector tx-sender) err-not-authorized)
    
    (map-set repairs
      { repair-id: new-repair-id }
      {
        hydrant-id: hydrant-id,
        inspection-id: inspection-id,
        reported-by: tx-sender,
        reported-date: block-height,
        description: description,
        priority: priority,
        assigned-to: none,
        scheduled-date: none,
        completed-date: none,
        cost: u0,
        parts-replaced: (list),
        is-completed: false,
        verification-inspector: none
      }
    )
    
    (var-set repair-counter new-repair-id)
    (ok new-repair-id)
  )
)

(define-public (complete-repair
  (repair-id uint)
  (cost uint)
  (parts-replaced (list 10 (string-ascii 100)))
)
  (let
    (
      (repair (unwrap! (map-get? repairs { repair-id: repair-id }) err-repair-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (ok (map-set repairs
      { repair-id: repair-id }
      (merge repair {
        completed-date: (some block-height),
        cost: cost,
        parts-replaced: parts-replaced,
        is-completed: true,
        verification-inspector: (some tx-sender)
      })
    ))
  )
)

;; Schedule Management

(define-public (schedule-flow-test
  (hydrant-id uint)
  (scheduled-date uint)
  (assigned-inspector (optional principal))
  (priority uint)
)
  (let
    (
      (hydrant (unwrap! (map-get? hydrants { hydrant-id: hydrant-id }) err-hydrant-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (ok (map-set test-schedules
      { hydrant-id: hydrant-id }
      {
        scheduled-date: scheduled-date,
        assigned-inspector: assigned-inspector,
        is-completed: false,
        priority: priority
      }
    ))
  )
)

;; Read-only Functions

(define-read-only (get-hydrant (hydrant-id uint))
  (map-get? hydrants { hydrant-id: hydrant-id })
)

(define-read-only (get-inspection (inspection-id uint))
  (map-get? inspections { inspection-id: inspection-id })
)

(define-read-only (get-repair (repair-id uint))
  (map-get? repairs { repair-id: repair-id })
)

(define-read-only (get-test-schedule (hydrant-id uint))
  (map-get? test-schedules { hydrant-id: hydrant-id })
)

(define-read-only (get-inspector-stats (inspector principal))
  (map-get? inspector-stats { inspector: inspector })
)

(define-read-only (is-authorized-inspector (inspector principal))
  (default-to false (map-get? authorized-inspectors inspector))
)

(define-read-only (get-hydrant-counter)
  (ok (var-get hydrant-counter))
)

(define-read-only (get-inspection-counter)
  (ok (var-get inspection-counter))
)

(define-read-only (get-repair-counter)
  (ok (var-get repair-counter))
)

;; Initialize contract owner as authorized inspector
(map-set authorized-inspectors contract-owner true)


;; title: hydrant-inspection-manager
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

