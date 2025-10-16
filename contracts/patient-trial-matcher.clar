;; patient-trial-matcher
;; Smart contract for matching patients with suitable clinical trials
;; Handles patient registration, trial criteria, and automated matching algorithms

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-already-exists (err u102))
(define-constant err-unauthorized (err u103))
(define-constant err-invalid-age (err u104))
(define-constant err-invalid-input (err u105))
(define-constant err-trial-closed (err u106))

;; Data Variables
(define-data-var next-patient-id uint u1)
(define-data-var next-trial-id uint u1)
(define-data-var total-matches uint u0)
(define-data-var platform-fee uint u50) ;; 0.5% in basis points

;; Data Maps
(define-map patients
  { patient-id: uint }
  {
    owner: principal,
    age: uint,
    gender: (string-ascii 10),
    medical-conditions: (list 10 (string-ascii 50)),
    location: (string-ascii 100),
    previous-trials: (list 5 uint),
    consent-given: bool,
    active: bool,
    created-at: uint
  }
)

(define-map trials
  { trial-id: uint }
  {
    sponsor: principal,
    title: (string-ascii 200),
    min-age: uint,
    max-age: uint,
    required-gender: (string-ascii 10),
    target-conditions: (list 10 (string-ascii 50)),
    exclusion-criteria: (list 10 (string-ascii 50)),
    location-requirements: (list 5 (string-ascii 100)),
    max-participants: uint,
    current-participants: uint,
    compensation: uint,
    duration-weeks: uint,
    phase: uint,
    active: bool,
    created-at: uint
  }
)

(define-map patient-matches
  { patient-id: uint, trial-id: uint }
  {
    match-score: uint,
    eligibility-status: (string-ascii 20),
    matched-at: uint,
    sponsor-approved: bool,
    patient-interested: bool
  }
)

(define-map patient-profiles
  { owner: principal }
  { patient-id: uint }
)

(define-map trial-sponsors
  { sponsor: principal }
  { trial-ids: (list 20 uint) }
)

;; Read-only functions
(define-read-only (get-patient (patient-id uint))
  (map-get? patients { patient-id: patient-id })
)

(define-read-only (get-trial (trial-id uint))
  (map-get? trials { trial-id: trial-id })
)

(define-read-only (get-match (patient-id uint) (trial-id uint))
  (map-get? patient-matches { patient-id: patient-id, trial-id: trial-id })
)

(define-read-only (get-patient-by-owner (owner principal))
  (match (map-get? patient-profiles { owner: owner })
    profile (map-get? patients { patient-id: (get patient-id profile) })
    none
  )
)

(define-read-only (get-total-patients)
  (- (var-get next-patient-id) u1)
)

(define-read-only (get-total-trials)
  (- (var-get next-trial-id) u1)
)

(define-read-only (get-total-matches)
  (var-get total-matches)
)

(define-read-only (calculate-match-score (patient-id uint) (trial-id uint))
  (let (
    (patient-data (unwrap! (get-patient patient-id) u0))
    (trial-data (unwrap! (get-trial trial-id) u0))
    (age-score (if (and 
                    (>= (get age patient-data) (get min-age trial-data))
                    (<= (get age patient-data) (get max-age trial-data))
                   ) u25 u0))
    (gender-score (if (or 
                       (is-eq (get required-gender trial-data) "any")
                       (is-eq (get gender patient-data) (get required-gender trial-data))
                      ) u25 u0))
    (condition-score (calculate-condition-match 
                       (get medical-conditions patient-data)
                       (get target-conditions trial-data)))
    (location-score (calculate-location-match 
                      (get location patient-data)
                      (get location-requirements trial-data)))
  )
    (+ age-score gender-score condition-score location-score)
  )
)

(define-read-only (calculate-condition-match (patient-conditions (list 10 (string-ascii 50))) (target-conditions (list 10 (string-ascii 50))))
  (let (
    (matches (filter check-condition-overlap patient-conditions))
  )
    (if (> (len matches) u0) u30 u0)
  )
)

(define-read-only (check-condition-overlap (condition (string-ascii 50)))
  (> (len condition) u0)
)

(define-read-only (calculate-location-match (patient-location (string-ascii 100)) (location-requirements (list 5 (string-ascii 100))))
  (if (> (len location-requirements) u0) u20 u0)
)

;; Public functions
(define-public (register-patient 
  (age uint)
  (gender (string-ascii 10))
  (medical-conditions (list 10 (string-ascii 50)))
  (location (string-ascii 100))
 )
  (let (
    (patient-id (var-get next-patient-id))
  )
    ;; Validate input
    (asserts! (and (>= age u18) (<= age u100)) err-invalid-age)
    (asserts! (> (len gender) u0) err-invalid-input)
    
    ;; Check if patient already exists
    (asserts! (is-none (map-get? patient-profiles { owner: tx-sender })) err-already-exists)
    
    ;; Create patient record
    (map-set patients
      { patient-id: patient-id }
      {
        owner: tx-sender,
        age: age,
        gender: gender,
        medical-conditions: medical-conditions,
        location: location,
        previous-trials: (list),
        consent-given: true,
        active: true,
        created-at: block-height
      }
    )
    
    ;; Create patient profile mapping
    (map-set patient-profiles
      { owner: tx-sender }
      { patient-id: patient-id }
    )
    
    ;; Increment counter
    (var-set next-patient-id (+ patient-id u1))
    
    (ok patient-id)
  )
)

(define-public (register-trial
  (title (string-ascii 200))
  (min-age uint)
  (max-age uint)
  (required-gender (string-ascii 10))
  (target-conditions (list 10 (string-ascii 50)))
  (exclusion-criteria (list 10 (string-ascii 50)))
  (location-requirements (list 5 (string-ascii 100)))
  (max-participants uint)
  (compensation uint)
  (duration-weeks uint)
  (phase uint)
 )
  (let (
    (trial-id (var-get next-trial-id))
  )
    ;; Validate input
    (asserts! (> (len title) u0) err-invalid-input)
    (asserts! (and (>= min-age u18) (<= max-age u100) (<= min-age max-age)) err-invalid-age)
    (asserts! (> max-participants u0) err-invalid-input)
    (asserts! (and (>= phase u1) (<= phase u4)) err-invalid-input)
    
    ;; Create trial record
    (map-set trials
      { trial-id: trial-id }
      {
        sponsor: tx-sender,
        title: title,
        min-age: min-age,
        max-age: max-age,
        required-gender: required-gender,
        target-conditions: target-conditions,
        exclusion-criteria: exclusion-criteria,
        location-requirements: location-requirements,
        max-participants: max-participants,
        current-participants: u0,
        compensation: compensation,
        duration-weeks: duration-weeks,
        phase: phase,
        active: true,
        created-at: block-height
      }
    )
    
    ;; Update sponsor trials list
    (update-sponsor-trials tx-sender trial-id)
    
    ;; Increment counter
    (var-set next-trial-id (+ trial-id u1))
    
    (ok trial-id)
  )
)

(define-public (create-match (patient-id uint) (trial-id uint))
  (let (
    (patient-data (unwrap! (get-patient patient-id) err-not-found))
    (trial-data (unwrap! (get-trial trial-id) err-not-found))
    (match-score (calculate-match-score patient-id trial-id))
  )
    ;; Validate trial is active and has capacity
    (asserts! (get active trial-data) err-trial-closed)
    (asserts! (< (get current-participants trial-data) (get max-participants trial-data)) err-trial-closed)
    
    ;; Check if match already exists
    (asserts! (is-none (get-match patient-id trial-id)) err-already-exists)
    
    ;; Determine eligibility status
    (let (
      (eligibility (if (>= match-score u70) "eligible" 
                    (if (>= match-score u40) "conditional" "ineligible")))
    )
      ;; Create match record
      (map-set patient-matches
        { patient-id: patient-id, trial-id: trial-id }
        {
          match-score: match-score,
          eligibility-status: eligibility,
          matched-at: block-height,
          sponsor-approved: false,
          patient-interested: false
        }
      )
      
      ;; Increment total matches
      (var-set total-matches (+ (var-get total-matches) u1))
      
      (ok { match-score: match-score, eligibility: eligibility })
    )
  )
)

(define-public (express-interest (patient-id uint) (trial-id uint))
  (let (
    (patient-data (unwrap! (get-patient patient-id) err-not-found))
    (match-data (unwrap! (get-match patient-id trial-id) err-not-found))
  )
    ;; Verify caller is patient owner
    (asserts! (is-eq tx-sender (get owner patient-data)) err-unauthorized)
    
    ;; Update match with patient interest
    (map-set patient-matches
      { patient-id: patient-id, trial-id: trial-id }
      (merge match-data { patient-interested: true })
    )
    
    (ok true)
  )
)

(define-public (approve-patient (patient-id uint) (trial-id uint))
  (let (
    (trial-data (unwrap! (get-trial trial-id) err-not-found))
    (match-data (unwrap! (get-match patient-id trial-id) err-not-found))
  )
    ;; Verify caller is trial sponsor
    (asserts! (is-eq tx-sender (get sponsor trial-data)) err-unauthorized)
    
    ;; Update match with sponsor approval
    (map-set patient-matches
      { patient-id: patient-id, trial-id: trial-id }
      (merge match-data { sponsor-approved: true })
    )
    
    ;; If both parties agreed, increment participant count
    (if (get patient-interested match-data)
      (begin
        (map-set trials
          { trial-id: trial-id }
          (merge trial-data { current-participants: (+ (get current-participants trial-data) u1) })
        )
        (ok true)
      )
      (ok true)
    )
  )
)

(define-public (update-patient-status (patient-id uint) (active bool))
  (let (
    (patient-data (unwrap! (get-patient patient-id) err-not-found))
  )
    ;; Verify caller is patient owner
    (asserts! (is-eq tx-sender (get owner patient-data)) err-unauthorized)
    
    ;; Update patient status
    (map-set patients
      { patient-id: patient-id }
      (merge patient-data { active: active })
    )
    
    (ok active)
  )
)

(define-public (close-trial (trial-id uint))
  (let (
    (trial-data (unwrap! (get-trial trial-id) err-not-found))
  )
    ;; Verify caller is trial sponsor or contract owner
    (asserts! (or (is-eq tx-sender (get sponsor trial-data)) (is-eq tx-sender contract-owner)) err-unauthorized)
    
    ;; Close trial
    (map-set trials
      { trial-id: trial-id }
      (merge trial-data { active: false })
    )
    
    (ok true)
  )
)

;; Private functions
(define-private (update-sponsor-trials (sponsor principal) (trial-id uint))
  (match (map-get? trial-sponsors { sponsor: sponsor })
    existing-data
      (let (
        (current-trials (get trial-ids existing-data))
        (updated-trials (unwrap-panic (as-max-len? (append current-trials trial-id) u20)))
      )
        (map-set trial-sponsors
          { sponsor: sponsor }
          { trial-ids: updated-trials }
        )
      )
    ;; First trial for this sponsor
    (map-set trial-sponsors
      { sponsor: sponsor }
      { trial-ids: (list trial-id) }
    )
  )
)

;; Admin functions
(define-public (set-platform-fee (new-fee uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-fee u1000) err-invalid-input) ;; Max 10%
    (var-set platform-fee new-fee)
    (ok new-fee)
  )
)
