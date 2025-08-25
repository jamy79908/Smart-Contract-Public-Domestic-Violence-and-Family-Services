;; Child Protective Services Case Management Contract
;; Tracks investigations and family safety assessments

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u400))
(define-constant ERR-CASE-NOT-FOUND (err u401))
(define-constant ERR-INVALID-INPUT (err u402))
(define-constant ERR-ASSESSMENT-NOT-FOUND (err u403))
(define-constant ERR-CASE-CLOSED (err u404))
(define-constant ERR-INVALID-STATUS (err u405))

;; Data Variables
(define-data-var case-counter uint u0)
(define-data-var assessment-counter uint u0)
(define-data-var intervention-counter uint u0)

;; Data Maps
(define-map cps-cases
  { case-id: uint }
  {
    case-number-hash: (buff 32),
    family-hash: (buff 32),
    children-count: uint,
    report-date: uint,
    assigned-worker: principal,
    case-status: (string-ascii 20),
    priority-level: uint,
    court-ordered: bool,
    next-review-date: uint,
    is-active: bool
  }
)

(define-map safety-assessments
  { assessment-id: uint }
  {
    case-id: uint,
    assessment-date: uint,
    assessor: principal,
    safety-score: uint,
    risk-factors: (string-ascii 200),
    protective-factors: (string-ascii 200),
    recommendations: (string-ascii 300),
    immediate-danger: bool,
    follow-up-required: bool
  }
)

(define-map interventions
  { intervention-id: uint }
  {
    case-id: uint,
    intervention-type: (string-ascii 50),
    start-date: uint,
    planned-duration: uint,
    service-provider: (buff 32),
    goals: (string-ascii 200),
    progress-notes: (buff 32),
    is-completed: bool,
    outcome: (string-ascii 100)
  }
)

(define-map authorized-workers
  { worker: principal }
  {
    employee-id: uint,
    department-hash: (buff 32),
    certification-level: uint,
    supervisor: principal,
    is-active: bool
  }
)

;; Authorization Functions
(define-private (is-authorized-worker (caller principal) (required-level uint))
  (match (map-get? authorized-workers { worker: caller })
    worker-info (and
      (get is-active worker-info)
      (>= (get certification-level worker-info) required-level)
    )
    false
  )
)

;; Administrative Functions
(define-public (add-cps-worker
  (worker principal)
  (employee-id uint)
  (department-hash (buff 32))
  (certification-level uint)
  (supervisor principal)
)
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (>= u5 certification-level) ERR-INVALID-INPUT)
    (ok (map-set authorized-workers
      { worker: worker }
      {
        employee-id: employee-id,
        department-hash: department-hash,
        certification-level: certification-level,
        supervisor: supervisor,
        is-active: true
      }
    ))
  )
)

;; Case Management
(define-public (open-case
  (case-number-hash (buff 32))
  (family-hash (buff 32))
  (children-count uint)
  (priority-level uint)
  (court-ordered bool)
  (review-interval uint)
)
  (let ((case-id (+ (var-get case-counter) u1)))
    (asserts! (is-authorized-worker tx-sender u2) ERR-NOT-AUTHORIZED)
    (asserts! (> children-count u0) ERR-INVALID-INPUT)
    (asserts! (>= u5 priority-level) ERR-INVALID-INPUT)
    (asserts! (> review-interval u0) ERR-INVALID-INPUT)

    (map-set cps-cases
      { case-id: case-id }
      {
        case-number-hash: case-number-hash,
        family-hash: family-hash,
        children-count: children-count,
        report-date: block-height,
        assigned-worker: tx-sender,
        case-status: "OPEN",
        priority-level: priority-level,
        court-ordered: court-ordered,
        next-review-date: (+ block-height review-interval),
        is-active: true
      }
    )
    (var-set case-counter case-id)
    (ok case-id)
  )
)

(define-public (update-case-status (case-id uint) (new-status (string-ascii 20)))
  (let ((case-info (unwrap! (map-get? cps-cases { case-id: case-id }) ERR-CASE-NOT-FOUND)))
    (asserts! (is-authorized-worker tx-sender u2) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active case-info) ERR-CASE-CLOSED)

    (map-set cps-cases
      { case-id: case-id }
      (merge case-info {
        case-status: new-status,
        is-active: (not (is-eq new-status "CLOSED"))
      })
    )
    (ok true)
  )
)

;; Safety Assessment Functions
(define-public (conduct-safety-assessment
  (case-id uint)
  (safety-score uint)
  (risk-factors (string-ascii 200))
  (protective-factors (string-ascii 200))
  (recommendations (string-ascii 300))
  (immediate-danger bool)
)
  (let (
    (case-info (unwrap! (map-get? cps-cases { case-id: case-id }) ERR-CASE-NOT-FOUND))
    (assessment-id (+ (var-get assessment-counter) u1))
  )
    (asserts! (is-authorized-worker tx-sender u3) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active case-info) ERR-CASE-CLOSED)
    (asserts! (>= u10 safety-score) ERR-INVALID-INPUT)

    (map-set safety-assessments
      { assessment-id: assessment-id }
      {
        case-id: case-id,
        assessment-date: block-height,
        assessor: tx-sender,
        safety-score: safety-score,
        risk-factors: risk-factors,
        protective-factors: protective-factors,
        recommendations: recommendations,
        immediate-danger: immediate-danger,
        follow-up-required: (or immediate-danger (>= u3 safety-score))
      }
    )

    ;; Update case priority if immediate danger
    (if immediate-danger
      (map-set cps-cases
        { case-id: case-id }
        (merge case-info { priority-level: u5 })
      )
      true
    )

    (var-set assessment-counter assessment-id)
    (ok assessment-id)
  )
)

;; Intervention Management
(define-public (create-intervention
  (case-id uint)
  (intervention-type (string-ascii 50))
  (planned-duration uint)
  (service-provider (buff 32))
  (goals (string-ascii 200))
)
  (let (
    (case-info (unwrap! (map-get? cps-cases { case-id: case-id }) ERR-CASE-NOT-FOUND))
    (intervention-id (+ (var-get intervention-counter) u1))
  )
    (asserts! (is-authorized-worker tx-sender u2) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active case-info) ERR-CASE-CLOSED)
    (asserts! (> planned-duration u0) ERR-INVALID-INPUT)

    (map-set interventions
      { intervention-id: intervention-id }
      {
        case-id: case-id,
        intervention-type: intervention-type,
        start-date: block-height,
        planned-duration: planned-duration,
        service-provider: service-provider,
        goals: goals,
        progress-notes: 0x00,
        is-completed: false,
        outcome: ""
      }
    )
    (var-set intervention-counter intervention-id)
    (ok intervention-id)
  )
)

(define-public (update-intervention-progress
  (intervention-id uint)
  (progress-notes (buff 32))
  (is-completed bool)
  (outcome (string-ascii 100))
)
  (let ((intervention (unwrap! (map-get? interventions { intervention-id: intervention-id }) ERR-ASSESSMENT-NOT-FOUND)))
    (asserts! (is-authorized-worker tx-sender u2) ERR-NOT-AUTHORIZED)

    (map-set interventions
      { intervention-id: intervention-id }
      (merge intervention {
        progress-notes: progress-notes,
        is-completed: is-completed,
        outcome: outcome
      })
    )
    (ok true)
  )
)

;; Emergency Functions
(define-public (emergency-removal-order (case-id uint) (court-order-hash (buff 32)))
  (let ((case-info (unwrap! (map-get? cps-cases { case-id: case-id }) ERR-CASE-NOT-FOUND)))
    (asserts! (is-authorized-worker tx-sender u4) ERR-NOT-AUTHORIZED)
    (asserts! (get is-active case-info) ERR-CASE-CLOSED)

    ;; Create emergency intervention
    (let ((intervention-id (+ (var-get intervention-counter) u1)))
      (map-set interventions
        { intervention-id: intervention-id }
        {
          case-id: case-id,
          intervention-type: "EMERGENCY_REMOVAL",
          start-date: block-height,
          planned-duration: u2016, ;; 2 weeks default
          service-provider: court-order-hash,
          goals: "Ensure child safety through emergency placement",
          progress-notes: 0x00,
          is-completed: false,
          outcome: ""
        }
      )

      ;; Update case to highest priority
      (map-set cps-cases
        { case-id: case-id }
        (merge case-info {
          priority-level: u5,
          court-ordered: true,
          next-review-date: (+ block-height u144) ;; 24 hours
        })
      )

      (var-set intervention-counter intervention-id)
      (ok intervention-id)
    )
  )
)

;; Read-only Functions
(define-read-only (get-case-info (case-id uint))
  (map-get? cps-cases { case-id: case-id })
)

(define-read-only (get-assessment-info (assessment-id uint))
  (map-get? safety-assessments { assessment-id: assessment-id })
)

(define-read-only (get-intervention-info (intervention-id uint))
  (map-get? interventions { intervention-id: intervention-id })
)

(define-read-only (get-case-summary (case-id uint))
  (match (map-get? cps-cases { case-id: case-id })
    case-info (some {
      case-status: (get case-status case-info),
      priority-level: (get priority-level case-info),
      days-open: (- block-height (get report-date case-info)),
      next-review-due: (> (get next-review-date case-info) block-height),
      court-ordered: (get court-ordered case-info)
    })
    none
  )
)

(define-read-only (check-overdue-reviews (case-id uint))
  (match (map-get? cps-cases { case-id: case-id })
    case-info (if (and (get is-active case-info) (> (get next-review-date case-info) block-height))
      (some "REVIEW_OVERDUE")
      (some "CURRENT")
    )
    none
  )
)
