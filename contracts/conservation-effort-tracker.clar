;; Conservation Effort Tracker Smart Contract
;; A decentralized system for recording and tracking marine conservation activities
;; Enables transparent accountability of conservation investments and outcomes

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u2001))
(define-constant ERR_INVALID_COORDINATES (err u2002))
(define-constant ERR_INVALID_EFFORT_ID (err u2003))
(define-constant ERR_INVALID_DATA (err u2004))
(define-constant ERR_EFFORT_NOT_FOUND (err u2005))
(define-constant ERR_INVALID_BUFFER_SIZE (err u2006))
(define-constant ERR_INSUFFICIENT_COST (err u2007))
(define-constant ERR_INVALID_ORGANIZATION (err u2008))
(define-constant ERR_EFFORT_ALREADY_COMPLETED (err u2009))

;; Activity Type Constants
(define-constant ACTIVITY_REEF_RESTORATION u1)
(define-constant ACTIVITY_POLLUTION_CLEANUP u2)
(define-constant ACTIVITY_SPECIES_PROTECTION u3)
(define-constant ACTIVITY_HABITAT_MONITORING u4)
(define-constant ACTIVITY_EDUCATION_OUTREACH u5)
(define-constant ACTIVITY_RESEARCH_PROJECT u6)
(define-constant ACTIVITY_POLICY_ADVOCACY u7)
(define-constant ACTIVITY_WASTE_MANAGEMENT u8)

;; Maximum values for validation
(define-constant MAX_LATITUDE 900000)      ;; 90.0000 degrees * 10000
(define-constant MIN_LATITUDE (- 0 900000)) ;; -90.0000 degrees * 10000
(define-constant MAX_LONGITUDE 1800000)     ;; 180.0000 degrees * 10000
(define-constant MIN_LONGITUDE (- 0 1800000)) ;; -180.0000 degrees * 10000
(define-constant MAX_COST u1000000000)     ;; 1 billion microSTX
(define-constant MAX_DURATION u525600)     ;; 1 year in minutes
(define-constant MAX_DESCRIPTION_LENGTH u1000)
(define-constant MAX_ORGANIZATION_NAME_LENGTH u150)
(define-constant MAX_PERSONNEL_COUNT u10000)

;; Data Variables
(define-data-var effort-counter uint u0)
(define-data-var contract-enabled bool true)
(define-data-var total-conservation-cost uint u0)

;; Data Maps
;; Main conservation effort storage
(define-map conservation-efforts
  uint
  {
    organization: principal,
    activity-type: uint,
    title: (string-ascii 200),
    description: (string-ascii 1000),
    latitude: int,
    longitude: int,
    start-timestamp: uint,
    planned-duration: uint,    ;; in minutes
    actual-duration: uint,     ;; in minutes, 0 if ongoing
    planned-cost: uint,        ;; in microSTX
    actual-cost: uint,         ;; in microSTX
    personnel-count: uint,
    materials-used: (string-ascii 500),
    status: uint,             ;; 1=planned, 2=active, 3=completed, 4=cancelled
    impact-score: uint,       ;; 1-100 estimated/measured impact
    verification-status: uint, ;; 1=pending, 2=verified, 3=disputed
    block-height: uint,
    completion-timestamp: uint ;; 0 if not completed
  }
)

;; Organization statistics and reputation
(define-map organization-stats
  principal
  {
    total-efforts: uint,
    completed-efforts: uint,
    total-investment: uint,
    average-impact-score: uint,
    first-effort-block: uint,
    last-effort-block: uint,
    reputation-score: uint,    ;; 1-100 based on completion rate and impact
    verification-failures: uint
  }
)

;; Activity type statistics
(define-map activity-stats
  uint
  {
    total-efforts: uint,
    completed-efforts: uint,
    total-cost: uint,
    average-impact: uint,
    total-personnel: uint
  }
)

;; Location-based effort tracking
(define-map location-efforts
  { lat-zone: int, lon-zone: int }
  {
    total-efforts: uint,
    total-investment: uint,
    active-efforts: uint,
    completed-efforts: uint
  }
)

;; Monthly effort tracking
(define-map monthly-effort-stats
  { year: uint, month: uint }
  {
    new-efforts: uint,
    completed-efforts: uint,
    total-cost: uint,
    total-personnel: uint
  }
)

;; Authorized verifiers (for verification status)
(define-map authorized-verifiers
  principal
  bool
)

;; Private Functions

;; Calculate geographic zone for location indexing
(define-private (get-lat-zone (latitude int))
  (/ latitude 10000)  ;; 1-degree zones
)

(define-private (get-lon-zone (longitude int))
  (/ longitude 10000)  ;; 1-degree zones
)

;; Validate coordinate ranges
(define-private (is-valid-latitude (lat int))
  (and (>= lat MIN_LATITUDE) (<= lat MAX_LATITUDE))
)

(define-private (is-valid-longitude (lon int))
  (and (>= lon MIN_LONGITUDE) (<= lon MAX_LONGITUDE))
)

;; Validate activity type
(define-private (is-valid-activity-type (activity-type uint))
  (and (>= activity-type u1) (<= activity-type u8))
)

;; Validate status values
(define-private (is-valid-status (status uint))
  (and (>= status u1) (<= status u4))
)

;; Get current month data
(define-private (get-current-month)
  {
    year: (/ block-height u52560),
    month: (+ u1 (mod (/ block-height u4380) u12))
  }
)

;; Update organization statistics
(define-private (update-organization-stats (org principal) (cost uint) (is-completion bool))
  (let (
    (current-stats (default-to
      {
        total-efforts: u0, completed-efforts: u0, total-investment: u0,
        average-impact-score: u50, first-effort-block: block-height,
        last-effort-block: block-height, reputation-score: u50,
        verification-failures: u0
      }
      (map-get? organization-stats org)
    ))
    (new-total-efforts (if is-completion
      (get total-efforts current-stats)
      (+ (get total-efforts current-stats) u1)
    ))
    (new-completed (if is-completion
      (+ (get completed-efforts current-stats) u1)
      (get completed-efforts current-stats)
    ))
    (new-investment (+ (get total-investment current-stats) cost))
    (completion-rate (if (> new-total-efforts u0)
      (/ (* new-completed u100) new-total-efforts)
      u0
    ))
    (new-reputation (if (> (+ (/ completion-rate u2) u25) u100)
      u100
      (+ (/ completion-rate u2) u25)
    ))
  )
    (map-set organization-stats org
      {
        total-efforts: new-total-efforts,
        completed-efforts: new-completed,
        total-investment: new-investment,
        average-impact-score: (get average-impact-score current-stats),
        first-effort-block: (get first-effort-block current-stats),
        last-effort-block: block-height,
        reputation-score: new-reputation,
        verification-failures: (get verification-failures current-stats)
      }
    )
  )
)

;; Update activity type statistics
(define-private (update-activity-stats (activity-type uint) (cost uint) (personnel uint) (is-completion bool) (impact uint))
  (let (
    (current-stats (default-to
      { total-efforts: u0, completed-efforts: u0, total-cost: u0, average-impact: u0, total-personnel: u0 }
      (map-get? activity-stats activity-type)
    ))
    (new-total-efforts (if is-completion
      (get total-efforts current-stats)
      (+ (get total-efforts current-stats) u1)
    ))
    (new-completed (if is-completion
      (+ (get completed-efforts current-stats) u1)
      (get completed-efforts current-stats)
    ))
    (new-total-cost (+ (get total-cost current-stats) cost))
    (new-total-personnel (+ (get total-personnel current-stats) personnel))
    (new-avg-impact (if (and is-completion (> new-completed u0))
      (/ (+ (* (get average-impact current-stats) (- new-completed u1)) impact) new-completed)
      (get average-impact current-stats)
    ))
  )
    (map-set activity-stats activity-type
      {
        total-efforts: new-total-efforts,
        completed-efforts: new-completed,
        total-cost: new-total-cost,
        average-impact: new-avg-impact,
        total-personnel: new-total-personnel
      }
    )
  )
)

;; Update location statistics
(define-private (update-location-stats (lat int) (lon int) (cost uint) (is-start bool) (is-completion bool))
  (let (
    (lat-zone (get-lat-zone lat))
    (lon-zone (get-lon-zone lon))
    (zone-key { lat-zone: lat-zone, lon-zone: lon-zone })
    (current-stats (default-to
      { total-efforts: u0, total-investment: u0, active-efforts: u0, completed-efforts: u0 }
      (map-get? location-efforts zone-key)
    ))
    (new-total (if is-start
      (+ (get total-efforts current-stats) u1)
      (get total-efforts current-stats)
    ))
    (new-active (if is-start
      (+ (get active-efforts current-stats) u1)
      (if is-completion
        (- (get active-efforts current-stats) u1)
        (get active-efforts current-stats)
      )
    ))
    (new-completed (if is-completion
      (+ (get completed-efforts current-stats) u1)
      (get completed-efforts current-stats)
    ))
    (new-investment (+ (get total-investment current-stats) cost))
  )
    (map-set location-efforts zone-key
      {
        total-efforts: new-total,
        total-investment: new-investment,
        active-efforts: new-active,
        completed-efforts: new-completed
      }
    )
  )
)

;; Update monthly statistics
(define-private (update-monthly-stats (cost uint) (personnel uint) (is-start bool) (is-completion bool))
  (let (
    (month-data (get-current-month))
    (current-stats (default-to
      { new-efforts: u0, completed-efforts: u0, total-cost: u0, total-personnel: u0 }
      (map-get? monthly-effort-stats month-data)
    ))
    (new-new-efforts (if is-start
      (+ (get new-efforts current-stats) u1)
      (get new-efforts current-stats)
    ))
    (new-completed-efforts (if is-completion
      (+ (get completed-efforts current-stats) u1)
      (get completed-efforts current-stats)
    ))
    (new-total-cost (+ (get total-cost current-stats) cost))
    (new-total-personnel (+ (get total-personnel current-stats) personnel))
  )
    (map-set monthly-effort-stats month-data
      {
        new-efforts: new-new-efforts,
        completed-efforts: new-completed-efforts,
        total-cost: new-total-cost,
        total-personnel: new-total-personnel
      }
    )
  )
)

;; Public Functions

;; Log a new conservation effort
(define-public (log-conservation-effort
  (activity-type uint)
  (title (string-ascii 200))
  (description (string-ascii 1000))
  (latitude int)
  (longitude int)
  (planned-duration uint)
  (planned-cost uint)
  (personnel-count uint)
  (materials-used (string-ascii 500))
  (impact-score uint)
)
  (let (
    (effort-id (+ (var-get effort-counter) u1))
    (current-time block-height)  ;; Use block height as timestamp
  )
    (asserts! (var-get contract-enabled) ERR_UNAUTHORIZED)
    (asserts! (is-valid-activity-type activity-type) ERR_INVALID_DATA)
    (asserts! (is-valid-latitude latitude) ERR_INVALID_COORDINATES)
    (asserts! (is-valid-longitude longitude) ERR_INVALID_COORDINATES)
    (asserts! (<= planned-duration MAX_DURATION) ERR_INVALID_DATA)
    (asserts! (and (> planned-cost u0) (<= planned-cost MAX_COST)) ERR_INSUFFICIENT_COST)
    (asserts! (<= personnel-count MAX_PERSONNEL_COUNT) ERR_INVALID_DATA)
    (asserts! (<= (len title) u200) ERR_INVALID_BUFFER_SIZE)
    (asserts! (<= (len description) MAX_DESCRIPTION_LENGTH) ERR_INVALID_BUFFER_SIZE)
    (asserts! (<= (len materials-used) u500) ERR_INVALID_BUFFER_SIZE)
    (asserts! (and (>= impact-score u1) (<= impact-score u100)) ERR_INVALID_DATA)

    ;; Store the conservation effort
    (map-set conservation-efforts effort-id
      {
        organization: tx-sender,
        activity-type: activity-type,
        title: title,
        description: description,
        latitude: latitude,
        longitude: longitude,
        start-timestamp: current-time,
        planned-duration: planned-duration,
        actual-duration: u0,
        planned-cost: planned-cost,
        actual-cost: u0,
        personnel-count: personnel-count,
        materials-used: materials-used,
        status: u1,  ;; planned
        impact-score: impact-score,
        verification-status: u1,  ;; pending
        block-height: block-height,
        completion-timestamp: u0
      }
    )

    ;; Update counters and statistics
    (var-set effort-counter effort-id)
    (update-organization-stats tx-sender u0 false)
    (update-activity-stats activity-type u0 personnel-count false u0)
    (update-location-stats latitude longitude u0 true false)
    (update-monthly-stats u0 personnel-count true false)

    (ok effort-id)
  )
)

;; Complete a conservation effort with actual results
(define-public (complete-conservation-effort
  (effort-id uint)
  (actual-duration uint)
  (actual-cost uint)
  (final-impact-score uint)
)
  (let (
    (effort-data (unwrap! (map-get? conservation-efforts effort-id) ERR_EFFORT_NOT_FOUND))
    (current-time block-height)  ;; Use block height as timestamp
  )
    (asserts! (var-get contract-enabled) ERR_UNAUTHORIZED)
    (asserts! (is-eq tx-sender (get organization effort-data)) ERR_UNAUTHORIZED)
    (asserts! (not (is-eq (get status effort-data) u3)) ERR_EFFORT_ALREADY_COMPLETED)
    (asserts! (<= actual-duration MAX_DURATION) ERR_INVALID_DATA)
    (asserts! (<= actual-cost MAX_COST) ERR_INVALID_DATA)
    (asserts! (and (>= final-impact-score u1) (<= final-impact-score u100)) ERR_INVALID_DATA)

    ;; Update effort with completion data
    (map-set conservation-efforts effort-id
      (merge effort-data
        {
          actual-duration: actual-duration,
          actual-cost: actual-cost,
          status: u3,  ;; completed
          impact-score: final-impact-score,
          completion-timestamp: current-time
        }
      )
    )

    ;; Update global cost tracking
    (var-set total-conservation-cost (+ (var-get total-conservation-cost) actual-cost))

    ;; Update statistics
    (update-organization-stats tx-sender actual-cost true)
    (update-activity-stats (get activity-type effort-data) actual-cost u0 true final-impact-score)
    (update-location-stats (get latitude effort-data) (get longitude effort-data) actual-cost false true)
    (update-monthly-stats actual-cost u0 false true)

    (ok true)
  )
)

;; Update effort status (for active/cancelled states)
(define-public (update-effort-status (effort-id uint) (new-status uint))
  (let (
    (effort-data (unwrap! (map-get? conservation-efforts effort-id) ERR_EFFORT_NOT_FOUND))
  )
    (asserts! (var-get contract-enabled) ERR_UNAUTHORIZED)
    (asserts! (is-eq tx-sender (get organization effort-data)) ERR_UNAUTHORIZED)
    (asserts! (is-valid-status new-status) ERR_INVALID_DATA)
    (asserts! (not (is-eq (get status effort-data) u3)) ERR_EFFORT_ALREADY_COMPLETED)

    (map-set conservation-efforts effort-id
      (merge effort-data { status: new-status })
    )
    (ok true)
  )
)

;; Verify a conservation effort (for authorized verifiers)
(define-public (verify-effort (effort-id uint) (verification-status uint))
  (let (
    (effort-data (unwrap! (map-get? conservation-efforts effort-id) ERR_EFFORT_NOT_FOUND))
  )
    (asserts! (var-get contract-enabled) ERR_UNAUTHORIZED)
    (asserts! (default-to false (map-get? authorized-verifiers tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (and (>= verification-status u1) (<= verification-status u3)) ERR_INVALID_DATA)

    (map-set conservation-efforts effort-id
      (merge effort-data { verification-status: verification-status })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get conservation effort details
(define-read-only (get-conservation-effort (effort-id uint))
  (match (map-get? conservation-efforts effort-id)
    effort (ok effort)
    ERR_EFFORT_NOT_FOUND
  )
)

;; Get total number of efforts
(define-read-only (get-effort-count)
  (var-get effort-counter)
)

;; Get organization statistics
(define-read-only (get-organization-stats (organization principal))
  (map-get? organization-stats organization)
)

;; Get activity type statistics
(define-read-only (get-activity-stats (activity-type uint))
  (map-get? activity-stats activity-type)
)

;; Get location statistics
(define-read-only (get-location-stats (lat-zone int) (lon-zone int))
  (map-get? location-efforts { lat-zone: lat-zone, lon-zone: lon-zone })
)

;; Get monthly statistics
(define-read-only (get-monthly-stats (year uint) (month uint))
  (map-get? monthly-effort-stats { year: year, month: month })
)

;; Get system-wide statistics
(define-read-only (get-system-stats)
  {
    total-efforts: (var-get effort-counter),
    total-conservation-cost: (var-get total-conservation-cost),
    contract-enabled: (var-get contract-enabled),
    current-block: block-height
  }
)

;; Get recent efforts (last N effort IDs)
(define-read-only (get-recent-efforts (count uint))
  (let (
    (total (var-get effort-counter))
    (start-id (if (> total count) (- total count) u0))
  )
    { total-count: total, start-id: start-id }
  )
)

;; Admin Functions

;; Add authorized verifier
(define-public (add-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-verifiers verifier true)
    (ok true)
  )
)

;; Remove authorized verifier
(define-public (remove-verifier (verifier principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-delete authorized-verifiers verifier)
    (ok true)
  )
)

;; Toggle contract (emergency use)
(define-public (toggle-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set contract-enabled (not (var-get contract-enabled)))
    (ok (var-get contract-enabled))
  )
)
