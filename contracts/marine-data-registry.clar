;; Marine Data Registry Smart Contract
;; A decentralized system for recording and tracking marine ecosystem observations
;; Enables transparent, immutable storage of marine conservation data

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u1001))
(define-constant ERR_INVALID_COORDINATES (err u1002))
(define-constant ERR_INVALID_OBSERVATION_ID (err u1003))
(define-constant ERR_INVALID_DATA (err u1004))
(define-constant ERR_OBSERVATION_NOT_FOUND (err u1005))
(define-constant ERR_INVALID_BUFFER_SIZE (err u1006))

;; Maximum values for validation
(define-constant MAX_LATITUDE 900000)      ;; 90.0000 degrees * 10000
(define-constant MIN_LATITUDE (- 0 900000)) ;; -90.0000 degrees * 10000
(define-constant MAX_LONGITUDE 1800000)     ;; 180.0000 degrees * 10000
(define-constant MIN_LONGITUDE (- 0 1800000)) ;; -180.0000 degrees * 10000
(define-constant MAX_SPECIES_COUNT u10000)
(define-constant MAX_DESCRIPTION_LENGTH u500)
(define-constant MAX_RESEARCHER_NAME_LENGTH u100)

;; Data Variables
(define-data-var observation-counter uint u0)
(define-data-var contract-enabled bool true)

;; Data Maps
;; Main observation storage with detailed marine ecosystem data
(define-map observations
  uint
  {
    observer: principal,
    timestamp: uint,
    block-height: uint,
    latitude: int,
    longitude: int,
    water-temperature: uint,  ;; in celsius * 100 (e.g., 2537 = 25.37 degrees C)
    ph-level: uint,          ;; pH * 100 (e.g., 815 = 8.15 pH)
    salinity: uint,          ;; in PSU * 100 (e.g., 3500 = 35.00 PSU)
    dissolved-oxygen: uint,   ;; in mg/L * 100
    species-count: uint,
    description: (string-ascii 500),
    researcher-name: (string-ascii 100),
    data-quality-score: uint  ;; 1-100 quality rating
  }
)

;; Observer statistics for reputation and tracking
(define-map observer-stats
  principal
  {
    total-observations: uint,
    first-observation-block: uint,
    last-observation-block: uint,
    reputation-score: uint
  }
)

;; Location-based indexing for geographic queries
(define-map location-observations
  { lat-zone: int, lon-zone: int }  ;; zones based on degree squares
  (list 50 uint)  ;; list of observation IDs in this zone
)

;; Monthly observation counts for temporal analysis
(define-map monthly-counts
  { year: uint, month: uint }
  uint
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

;; Validate data quality parameters
(define-private (is-valid-temperature (temp uint))
  (and (>= temp u0) (<= temp u5000))  ;; 0 degrees C to 50 degrees C range
)

(define-private (is-valid-ph (ph uint))
  (and (>= ph u100) (<= ph u1400))  ;; pH 1.00 to 14.00 range
)

(define-private (is-valid-salinity (salinity uint))
  (and (>= salinity u0) (<= salinity u4000))  ;; 0 to 40 PSU range
)

(define-private (is-valid-oxygen (oxygen uint))
  (and (>= oxygen u0) (<= oxygen u2000))  ;; 0 to 20 mg/L range
)

;; Get current year and month from block height (approximation)
(define-private (get-current-month)
  {
    year: (/ block-height u52560),  ;; Approximate blocks per year
    month: (+ u1 (mod (/ block-height u4380) u12))  ;; Approximate blocks per month
  }
)

;; Update observer statistics
(define-private (update-observer-stats (observer principal))
  (let (
    (current-stats (default-to
      { total-observations: u0, first-observation-block: block-height, last-observation-block: block-height, reputation-score: u50 }
      (map-get? observer-stats observer)
    ))
    (new-total (+ (get total-observations current-stats) u1))
    (new-reputation (if (> (+ (get reputation-score current-stats) u1) u100)
      u100
      (+ (get reputation-score current-stats) u1)
    ))
  )
    (map-set observer-stats observer
      {
        total-observations: new-total,
        first-observation-block: (get first-observation-block current-stats),
        last-observation-block: block-height,
        reputation-score: new-reputation
      }
    )
  )
)

;; Update location-based observation index
(define-private (update-location-index (observation-id uint) (lat int) (lon int))
  (let (
    (lat-zone (get-lat-zone lat))
    (lon-zone (get-lon-zone lon))
    (zone-key { lat-zone: lat-zone, lon-zone: lon-zone })
    (current-list (default-to (list) (map-get? location-observations zone-key)))
  )
    (if (< (len current-list) u50)
      (map-set location-observations zone-key (unwrap-panic (as-max-len? (append current-list observation-id) u50)))
      true
    )
  )
)

;; Update monthly observation counts
(define-private (update-monthly-count)
  (let (
    (month-data (get-current-month))
    (current-count (default-to u0 (map-get? monthly-counts month-data)))
  )
    (map-set monthly-counts month-data (+ current-count u1))
  )
)

;; Public Functions

;; Submit a new marine ecosystem observation
(define-public (submit-observation
  (latitude int)
  (longitude int)
  (water-temperature uint)
  (ph-level uint)
  (salinity uint)
  (dissolved-oxygen uint)
  (species-count uint)
  (description (string-ascii 500))
  (researcher-name (string-ascii 100))
  (data-quality-score uint)
)
  (let (
    (observation-id (+ (var-get observation-counter) u1))
    (current-time block-height)  ;; Use block height as timestamp
  )
    (asserts! (var-get contract-enabled) ERR_UNAUTHORIZED)
    (asserts! (is-valid-latitude latitude) ERR_INVALID_COORDINATES)
    (asserts! (is-valid-longitude longitude) ERR_INVALID_COORDINATES)
    (asserts! (is-valid-temperature water-temperature) ERR_INVALID_DATA)
    (asserts! (is-valid-ph ph-level) ERR_INVALID_DATA)
    (asserts! (is-valid-salinity salinity) ERR_INVALID_DATA)
    (asserts! (is-valid-oxygen dissolved-oxygen) ERR_INVALID_DATA)
    (asserts! (<= species-count MAX_SPECIES_COUNT) ERR_INVALID_DATA)
    (asserts! (<= (len description) MAX_DESCRIPTION_LENGTH) ERR_INVALID_BUFFER_SIZE)
    (asserts! (<= (len researcher-name) MAX_RESEARCHER_NAME_LENGTH) ERR_INVALID_BUFFER_SIZE)
    (asserts! (and (>= data-quality-score u1) (<= data-quality-score u100)) ERR_INVALID_DATA)

    ;; Store the observation
    (map-set observations observation-id
      {
        observer: tx-sender,
        timestamp: current-time,
        block-height: block-height,
        latitude: latitude,
        longitude: longitude,
        water-temperature: water-temperature,
        ph-level: ph-level,
        salinity: salinity,
        dissolved-oxygen: dissolved-oxygen,
        species-count: species-count,
        description: description,
        researcher-name: researcher-name,
        data-quality-score: data-quality-score
      }
    )

    ;; Update counters and indices
    (var-set observation-counter observation-id)
    (update-observer-stats tx-sender)
    (update-location-index observation-id latitude longitude)
    (update-monthly-count)

    (ok observation-id)
  )
)

;; Get observation details by ID
(define-read-only (get-observation (observation-id uint))
  (match (map-get? observations observation-id)
    observation (ok observation)
    ERR_OBSERVATION_NOT_FOUND
  )
)

;; Get total number of observations
(define-read-only (get-observation-count)
  (var-get observation-counter)
)

;; Get observations within a geographic zone
(define-read-only (get-observations-by-zone (lat-zone int) (lon-zone int))
  (default-to (list) (map-get? location-observations { lat-zone: lat-zone, lon-zone: lon-zone }))
)

;; Get observer statistics
(define-read-only (get-observer-stats (observer principal))
  (map-get? observer-stats observer)
)

;; Get monthly observation count
(define-read-only (get-monthly-count (year uint) (month uint))
  (default-to u0 (map-get? monthly-counts { year: year, month: month }))
)

;; Get recent observations (last N observation IDs)
(define-read-only (get-recent-observations (count uint))
  (let (
    (total (var-get observation-counter))
    (start-id (if (> total count) (- total count) u0))
  )
    { total-count: total, start-id: start-id }
  )
)

;; Get observation summary statistics
(define-read-only (get-system-stats)
  {
    total-observations: (var-get observation-counter),
    contract-enabled: (var-get contract-enabled),
    current-block: block-height
  }
)

;; Admin function to toggle contract (emergency use)
(define-public (toggle-contract)
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set contract-enabled (not (var-get contract-enabled)))
    (ok (var-get contract-enabled))
  )
)
