;; participant-engagement-tracker
;; Smart contract for tracking participant engagement and retention in clinical trials
;; Manages enrollment confirmation, engagement metrics, and compliance monitoring

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-already-exists (err u202))
(define-constant err-unauthorized (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-invalid-score (err u205))
(define-constant err-trial-inactive (err u206))
(define-constant min-engagement-score u20)
(define-constant max-engagement-score u100)

;; Data Variables
(define-data-var next-enrollment-id uint u1)
(define-data-var total-enrollments uint u0)
(define-data-var total-completions uint u0)
(define-data-var platform-active bool true)

;; Data Maps
(define-map trial-enrollments
  { enrollment-id: uint }
  {
    trial-id: uint,
    patient-id: uint,
    patient-principal: principal,
    sponsor-principal: principal,
    enrollment-date: uint,
    status: (string-ascii 20),
    current-phase: uint,
    completion-percentage: uint,
    last-activity: uint,
    withdrawal-reason: (optional (string-ascii 100)),
    compensation-paid: uint
  }
)

(define-map engagement-metrics
  { enrollment-id: uint }
  {
    engagement-score: uint,
    visit-compliance-rate: uint,
    medication-adherence-rate: uint,
    questionnaire-completion-rate: uint,
    total-visits-scheduled: uint,
    total-visits-completed: uint,
    missed-visits: uint,
    late-visits: uint,
    communication-responsiveness: uint,
    last-updated: uint
  }
)

(define-map trial-phases
  { trial-id: uint, phase-number: uint }
  {
    phase-name: (string-ascii 50),
    duration-weeks: uint,
    required-visits: uint,
    critical-milestones: (list 10 (string-ascii 100)),
    completion-criteria: (string-ascii 200),
    active: bool
  }
)

(define-map participant-activities
  { enrollment-id: uint, activity-id: uint }
  {
    activity-type: (string-ascii 30),
    scheduled-date: uint,
    completed-date: (optional uint),
    status: (string-ascii 15),
    notes: (optional (string-ascii 200)),
    compliance-score: uint
  }
)

(define-map retention-analytics
  { trial-id: uint }
  {
    total-enrolled: uint,
    currently-active: uint,
    completed: uint,
    withdrawn: uint,
    retention-rate: uint,
    average-engagement-score: uint,
    last-calculated: uint
  }
)

(define-map patient-enrollments
  { patient-principal: principal }
  { enrollment-ids: (list 20 uint) }
)

;; Read-only functions
(define-read-only (get-enrollment (enrollment-id uint))
  (map-get? trial-enrollments { enrollment-id: enrollment-id })
)

(define-read-only (get-engagement-metrics (enrollment-id uint))
  (map-get? engagement-metrics { enrollment-id: enrollment-id })
)

(define-read-only (get-trial-phase (trial-id uint) (phase-number uint))
  (map-get? trial-phases { trial-id: trial-id, phase-number: phase-number })
)

(define-read-only (get-activity (enrollment-id uint) (activity-id uint))
  (map-get? participant-activities { enrollment-id: enrollment-id, activity-id: activity-id })
)

(define-read-only (get-retention-analytics (trial-id uint))
  (map-get? retention-analytics { trial-id: trial-id })
)

(define-read-only (get-patient-enrollments (patient-principal principal))
  (map-get? patient-enrollments { patient-principal: patient-principal })
)

(define-read-only (get-total-enrollments)
  (var-get total-enrollments)
)

(define-read-only (get-total-completions)
  (var-get total-completions)
)

(define-read-only (calculate-retention-risk (enrollment-id uint))
  (match (get-engagement-metrics enrollment-id)
    metrics
      (let (
        (engagement-score (get engagement-score metrics))
        (compliance-rate (get visit-compliance-rate metrics))
        (responsiveness (get communication-responsiveness metrics))
        (risk-factors (+ 
                        (if (< engagement-score u40) u30 u0)
                        (if (< compliance-rate u60) u25 u0)
                        (if (< responsiveness u50) u20 u0)))
      )
        (if (> risk-factors u50) "high" 
          (if (> risk-factors u25) "medium" "low"))
      )
    "unknown"
  )
)

(define-read-only (get-completion-rate (trial-id uint))
  (match (get-retention-analytics trial-id)
    analytics
      (let (
        (total (get total-enrolled analytics))
        (completed (get completed analytics))
      )
        (if (> total u0) 
          (/ (* completed u100) total)
          u0)
      )
    u0
  )
)

(define-read-only (calculate-engagement-score (enrollment-id uint))
  (match (get-engagement-metrics enrollment-id)
    metrics
      (let (
        (visit-score (get visit-compliance-rate metrics))
        (adherence-score (get medication-adherence-rate metrics))
        (questionnaire-score (get questionnaire-completion-rate metrics))
        (communication-score (get communication-responsiveness metrics))
        (weighted-score (/ (+ (* visit-score u30) (* adherence-score u30) 
                              (* questionnaire-score u25) (* communication-score u15)) u100))
      )
        (if (> weighted-score max-engagement-score) max-engagement-score weighted-score)
      )
    u0
  )
)

;; Public functions
(define-public (enroll-participant
  (trial-id uint)
  (patient-id uint)
  (patient-principal principal)
  (sponsor-principal principal)
 )
  (let (
    (enrollment-id (var-get next-enrollment-id))
  )
    ;; Validate platform is active
    (asserts! (var-get platform-active) err-trial-inactive)
    
    ;; Create enrollment record
    (map-set trial-enrollments
      { enrollment-id: enrollment-id }
      {
        trial-id: trial-id,
        patient-id: patient-id,
        patient-principal: patient-principal,
        sponsor-principal: sponsor-principal,
        enrollment-date: block-height,
        status: "active",
        current-phase: u1,
        completion-percentage: u0,
        last-activity: block-height,
        withdrawal-reason: none,
        compensation-paid: u0
      }
    )
    
    ;; Initialize engagement metrics
    (map-set engagement-metrics
      { enrollment-id: enrollment-id }
      {
        engagement-score: u50,
        visit-compliance-rate: u100,
        medication-adherence-rate: u100,
        questionnaire-completion-rate: u100,
        total-visits-scheduled: u0,
        total-visits-completed: u0,
        missed-visits: u0,
        late-visits: u0,
        communication-responsiveness: u100,
        last-updated: block-height
      }
    )
    
    ;; Update patient enrollments
    (update-patient-enrollments patient-principal enrollment-id)
    
    ;; Update trial analytics
    (update-retention-analytics trial-id "enrolled")
    
    ;; Increment counters
    (var-set next-enrollment-id (+ enrollment-id u1))
    (var-set total-enrollments (+ (var-get total-enrollments) u1))
    
    (ok enrollment-id)
  )
)

(define-public (update-engagement-metrics
  (enrollment-id uint)
  (visit-compliance-rate uint)
  (medication-adherence-rate uint)
  (questionnaire-completion-rate uint)
  (communication-responsiveness uint)
 )
  (let (
    (enrollment-data (unwrap! (get-enrollment enrollment-id) err-not-found))
    (current-metrics (unwrap! (get-engagement-metrics enrollment-id) err-not-found))
  )
    ;; Verify caller is sponsor or contract owner
    (asserts! (or (is-eq tx-sender (get sponsor-principal enrollment-data)) 
                  (is-eq tx-sender contract-owner)) err-unauthorized)
    
    ;; Validate scores
    (asserts! (and (<= visit-compliance-rate u100) (<= medication-adherence-rate u100)
                   (<= questionnaire-completion-rate u100) (<= communication-responsiveness u100)) err-invalid-score)
    
    ;; Calculate new engagement score
    (let (
      (new-engagement-score (calculate-weighted-engagement-score
                              visit-compliance-rate
                              medication-adherence-rate
                              questionnaire-completion-rate
                              communication-responsiveness))
    )
      ;; Update metrics
      (map-set engagement-metrics
        { enrollment-id: enrollment-id }
        (merge current-metrics {
          engagement-score: new-engagement-score,
          visit-compliance-rate: visit-compliance-rate,
          medication-adherence-rate: medication-adherence-rate,
          questionnaire-completion-rate: questionnaire-completion-rate,
          communication-responsiveness: communication-responsiveness,
          last-updated: block-height
        })
      )
      
      ;; Update enrollment last activity
      (map-set trial-enrollments
        { enrollment-id: enrollment-id }
        (merge enrollment-data { last-activity: block-height })
      )
      
      (ok new-engagement-score)
    )
  )
)

(define-public (record-visit
  (enrollment-id uint)
  (activity-id uint)
  (activity-type (string-ascii 30))
  (scheduled-date uint)
  (completed-date (optional uint))
  (compliance-score uint)
 )
  (let (
    (enrollment-data (unwrap! (get-enrollment enrollment-id) err-not-found))
  )
    ;; Verify caller is sponsor or contract owner
    (asserts! (or (is-eq tx-sender (get sponsor-principal enrollment-data)) 
                  (is-eq tx-sender contract-owner)) err-unauthorized)
    
    ;; Validate compliance score
    (asserts! (<= compliance-score u100) err-invalid-score)
    
    ;; Determine status
    (let (
      (status (match completed-date
                some-date "completed"
                "scheduled"))
    )
      ;; Record activity
      (map-set participant-activities
        { enrollment-id: enrollment-id, activity-id: activity-id }
        {
          activity-type: activity-type,
          scheduled-date: scheduled-date,
          completed-date: completed-date,
          status: status,
          notes: none,
          compliance-score: compliance-score
        }
      )
      
      ;; Update visit counts in metrics
      (update-visit-metrics enrollment-id completed-date compliance-score)
      
      (ok true)
    )
  )
)

(define-public (update-trial-phase
  (enrollment-id uint)
  (new-phase uint)
  (completion-percentage uint)
 )
  (let (
    (enrollment-data (unwrap! (get-enrollment enrollment-id) err-not-found))
  )
    ;; Verify caller is sponsor or contract owner
    (asserts! (or (is-eq tx-sender (get sponsor-principal enrollment-data)) 
                  (is-eq tx-sender contract-owner)) err-unauthorized)
    
    ;; Validate inputs
    (asserts! (and (> new-phase u0) (<= completion-percentage u100)) err-invalid-status)
    
    ;; Update enrollment
    (map-set trial-enrollments
      { enrollment-id: enrollment-id }
      (merge enrollment-data {
        current-phase: new-phase,
        completion-percentage: completion-percentage,
        last-activity: block-height
      })
    )
    
    ;; Check if trial completed
    (if (is-eq completion-percentage u100)
      (begin
        (map-set trial-enrollments
          { enrollment-id: enrollment-id }
          (merge enrollment-data { status: "completed" })
        )
        (update-retention-analytics (get trial-id enrollment-data) "completed")
        (var-set total-completions (+ (var-get total-completions) u1))
      )
      true
    )
    
    (ok { phase: new-phase, completion: completion-percentage })
  )
)

(define-public (withdraw-participant
  (enrollment-id uint)
  (withdrawal-reason (string-ascii 100))
 )
  (let (
    (enrollment-data (unwrap! (get-enrollment enrollment-id) err-not-found))
  )
    ;; Verify caller is patient or sponsor or contract owner
    (asserts! (or (is-eq tx-sender (get patient-principal enrollment-data))
                  (is-eq tx-sender (get sponsor-principal enrollment-data))
                  (is-eq tx-sender contract-owner)) err-unauthorized)
    
    ;; Update enrollment status
    (map-set trial-enrollments
      { enrollment-id: enrollment-id }
      (merge enrollment-data {
        status: "withdrawn",
        withdrawal-reason: (some withdrawal-reason),
        last-activity: block-height
      })
    )
    
    ;; Update analytics
    (update-retention-analytics (get trial-id enrollment-data) "withdrawn")
    
    (ok true)
  )
)

(define-public (pay-compensation
  (enrollment-id uint)
  (amount uint)
 )
  (let (
    (enrollment-data (unwrap! (get-enrollment enrollment-id) err-not-found))
  )
    ;; Verify caller is sponsor or contract owner
    (asserts! (or (is-eq tx-sender (get sponsor-principal enrollment-data)) 
                  (is-eq tx-sender contract-owner)) err-unauthorized)
    
    ;; Update compensation paid
    (map-set trial-enrollments
      { enrollment-id: enrollment-id }
      (merge enrollment-data {
        compensation-paid: (+ (get compensation-paid enrollment-data) amount),
        last-activity: block-height
      })
    )
    
    (ok amount)
  )
)

;; Private functions
(define-private (calculate-weighted-engagement-score
  (visit-compliance uint)
  (medication-adherence uint)
  (questionnaire-completion uint)
  (communication-responsiveness uint)
 )
  (let (
    (weighted-score (/ (+ (* visit-compliance u30) (* medication-adherence u30) 
                          (* questionnaire-completion u25) (* communication-responsiveness u15)) u100))
  )
    (if (> weighted-score max-engagement-score) max-engagement-score 
      (if (< weighted-score min-engagement-score) min-engagement-score weighted-score))
  )
)

(define-private (update-visit-metrics (enrollment-id uint) (completed-date (optional uint)) (compliance-score uint))
  (match (get-engagement-metrics enrollment-id)
    current-metrics
      (let (
        (scheduled-count (+ (get total-visits-scheduled current-metrics) u1))
        (completed-count (if (is-some completed-date) 
                           (+ (get total-visits-completed current-metrics) u1)
                           (get total-visits-completed current-metrics)))
        (missed-count (if (and (is-none completed-date) (< compliance-score u30))
                        (+ (get missed-visits current-metrics) u1)
                        (get missed-visits current-metrics)))
        (late-count (if (and (is-some completed-date) (< compliance-score u70))
                      (+ (get late-visits current-metrics) u1)
                      (get late-visits current-metrics)))
      )
        (map-set engagement-metrics
          { enrollment-id: enrollment-id }
          (merge current-metrics {
            total-visits-scheduled: scheduled-count,
            total-visits-completed: completed-count,
            missed-visits: missed-count,
            late-visits: late-count,
            last-updated: block-height
          })
        )
      )
    false
  )
)

(define-private (update-patient-enrollments (patient-principal principal) (enrollment-id uint))
  (match (map-get? patient-enrollments { patient-principal: patient-principal })
    existing-data
      (let (
        (current-enrollments (get enrollment-ids existing-data))
        (updated-enrollments (unwrap-panic (as-max-len? (append current-enrollments enrollment-id) u20)))
      )
        (map-set patient-enrollments
          { patient-principal: patient-principal }
          { enrollment-ids: updated-enrollments }
        )
      )
    ;; First enrollment for this patient
    (map-set patient-enrollments
      { patient-principal: patient-principal }
      { enrollment-ids: (list enrollment-id) }
    )
  )
)

(define-private (update-retention-analytics (trial-id uint) (action (string-ascii 20)))
  (match (get-retention-analytics trial-id)
    current-analytics
      (let (
        (new-analytics (if (is-eq action "enrolled")
                         (merge current-analytics { 
                           total-enrolled: (+ (get total-enrolled current-analytics) u1),
                           currently-active: (+ (get currently-active current-analytics) u1)
                         })
                         (if (is-eq action "completed")
                           (merge current-analytics {
                             completed: (+ (get completed current-analytics) u1),
                             currently-active: (- (get currently-active current-analytics) u1)
                           })
                           (if (is-eq action "withdrawn")
                             (merge current-analytics {
                               withdrawn: (+ (get withdrawn current-analytics) u1),
                               currently-active: (- (get currently-active current-analytics) u1)
                             })
                             current-analytics))))
      )
        (map-set retention-analytics
          { trial-id: trial-id }
          (merge new-analytics { last-calculated: block-height })
        )
      )
    ;; First entry for this trial
    (map-set retention-analytics
      { trial-id: trial-id }
      {
        total-enrolled: (if (is-eq action "enrolled") u1 u0),
        currently-active: (if (is-eq action "enrolled") u1 u0),
        completed: (if (is-eq action "completed") u1 u0),
        withdrawn: (if (is-eq action "withdrawn") u1 u0),
        retention-rate: u100,
        average-engagement-score: u50,
        last-calculated: block-height
      }
    )
  )
)

;; Admin functions
(define-public (toggle-platform-status)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set platform-active (not (var-get platform-active)))
    (ok (var-get platform-active))
  )
)
