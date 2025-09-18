;; title: marketplace-core
;; version: 1.0.0
;; summary: Core marketplace contract for distributed computing job management
;; description: Handles job posting, matching, payments, escrow, and marketplace operations

;; Import compute-node contract (will use direct contract calls)

;; Error constants
(define-constant ERR-JOB-NOT-FOUND (err u200))
(define-constant ERR-JOB-ALREADY-EXISTS (err u201))
(define-constant ERR-INVALID-JOB-PARAMS (err u202))
(define-constant ERR-INSUFFICIENT-BALANCE (err u203))
(define-constant ERR-UNAUTHORIZED (err u204))
(define-constant ERR-JOB-NOT-AVAILABLE (err u205))
(define-constant ERR-NODE-NOT-AVAILABLE (err u206))
(define-constant ERR-INVALID-STATUS (err u207))
(define-constant ERR-PAYMENT-FAILED (err u208))
(define-constant ERR-ESCROW-FAILED (err u209))
(define-constant ERR-INVALID-RATING (err u210))
(define-constant ERR-DISPUTE-EXISTS (err u211))
(define-constant ERR-CONTRACT-CALL-FAILED (err u212))

;; Job status constants
(define-constant JOB-STATUS-POSTED u0)
(define-constant JOB-STATUS-ASSIGNED u1)
(define-constant JOB-STATUS-IN-PROGRESS u2)
(define-constant JOB-STATUS-COMPLETED u3)
(define-constant JOB-STATUS-CANCELLED u4)
(define-constant JOB-STATUS-DISPUTED u5)

;; Platform constants
(define-constant PLATFORM-FEE-PERCENT u5) ;; 5% platform fee
(define-constant DISPUTE-TIMEOUT-BLOCKS u1440) ;; ~1 day at 1 block/min
(define-constant MIN-JOB-DURATION u1) ;; 1 hour minimum
(define-constant MAX-JOB-DURATION u8760) ;; 1 year maximum
(define-constant MIN-BUDGET u1000000) ;; 1 STX minimum
(define-constant MAX-RATING u5)

;; Contract owner
(define-data-var contract-owner principal tx-sender)

;; Platform stats
(define-data-var total-jobs uint u0)
(define-data-var total-completed-jobs uint u0)
(define-data-var total-platform-fees uint u0)
(define-data-var next-job-id uint u1)

;; Job data structure
(define-map jobs
  { job-id: uint }
  {
    requester: principal,
    title: (string-ascii 100),
    description: (string-ascii 500),
    cpu-cores-required: uint,
    ram-gb-required: uint,
    storage-gb-required: uint,
    duration-hours: uint,
    budget: uint, ;; in microSTX
    status: uint,
    assigned-node: (optional principal),
    created-block: uint,
    assigned-block: (optional uint),
    completion-block: (optional uint),
    rating-requester: (optional uint),
    rating-node: (optional uint)
  }
)

;; Escrow data - tracks payments in escrow
(define-map job-escrow
  { job-id: uint }
  {
    amount: uint,
    released: bool,
    release-block: (optional uint)
  }
)

;; Job applications - nodes can apply for jobs
(define-map job-applications
  { job-id: uint, node-id: principal }
  {
    application-block: uint,
    proposed-rate: uint,
    message: (string-ascii 200)
  }
)

;; Disputes
(define-map disputes
  { job-id: uint }
  {
    initiator: principal,
    reason: (string-ascii 300),
    created-block: uint,
    resolved: bool,
    resolution: (optional (string-ascii 300))
  }
)

;; Contract addresses for cross-contract calls
(define-data-var compute-node-contract principal .compute-node)

;; Public Functions

;; Post a new computing job
(define-public (post-job 
  (title (string-ascii 100)) 
  (description (string-ascii 500))
  (cpu-cores-required uint) 
  (ram-gb-required uint) 
  (storage-gb-required uint)
  (duration-hours uint)
  (budget uint))
  (let
    (
      (job-id (var-get next-job-id))
      (requester tx-sender)
      (current-block stacks-block-height)
    )
    ;; Validate job parameters
    (asserts! (> (len title) u0) ERR-INVALID-JOB-PARAMS)
    (asserts! (> (len description) u0) ERR-INVALID-JOB-PARAMS)
    (asserts! (> cpu-cores-required u0) ERR-INVALID-JOB-PARAMS)
    (asserts! (> ram-gb-required u0) ERR-INVALID-JOB-PARAMS)
    (asserts! (> storage-gb-required u0) ERR-INVALID-JOB-PARAMS)
    (asserts! (>= duration-hours MIN-JOB-DURATION) ERR-INVALID-JOB-PARAMS)
    (asserts! (<= duration-hours MAX-JOB-DURATION) ERR-INVALID-JOB-PARAMS)
    (asserts! (>= budget MIN-BUDGET) ERR-INVALID-JOB-PARAMS)
    
    ;; Check if requester has sufficient balance
    (asserts! (>= (stx-get-balance requester) budget) ERR-INSUFFICIENT-BALANCE)
    
    ;; Transfer budget to escrow
    (try! (stx-transfer? budget requester (as-contract tx-sender)))
    
    ;; Create job record
    (map-set jobs
      { job-id: job-id }
      {
        requester: requester,
        title: title,
        description: description,
        cpu-cores-required: cpu-cores-required,
        ram-gb-required: ram-gb-required,
        storage-gb-required: storage-gb-required,
        duration-hours: duration-hours,
        budget: budget,
        status: JOB-STATUS-POSTED,
        assigned-node: none,
        created-block: current-block,
        assigned-block: none,
        completion-block: none,
        rating-requester: none,
        rating-node: none
      }
    )
    
    ;; Create escrow record
    (map-set job-escrow
      { job-id: job-id }
      {
        amount: budget,
        released: false,
        release-block: none
      }
    )
    
    ;; Update counters
    (var-set next-job-id (+ job-id u1))
    (var-set total-jobs (+ (var-get total-jobs) u1))
    
    (ok job-id)
  )
)

;; Apply for a job (node applies to work on a job)
(define-public (apply-for-job (job-id uint) (proposed-rate uint) (message (string-ascii 200)))
  (let
    (
      (node-id tx-sender)
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get status job-data) JOB-STATUS-POSTED) ERR-JOB-NOT-AVAILABLE)
    (asserts! (> proposed-rate u0) ERR-INVALID-JOB-PARAMS)
    
    ;; Check if node exists and is available (cross-contract call)
    (asserts! (contract-call? .compute-node is-node-available node-id) ERR-NODE-NOT-AVAILABLE)
    
    ;; Create application
    (map-set job-applications
      { job-id: job-id, node-id: node-id }
      {
        application-block: current-block,
        proposed-rate: proposed-rate,
        message: message
      }
    )
    
    (ok true)
  )
)

;; Accept a job application (job requester selects a node)
(define-public (accept-job-application (job-id uint) (selected-node principal))
  (let
    (
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (application (unwrap! (map-get? job-applications { job-id: job-id, node-id: selected-node }) ERR-JOB-NOT-FOUND))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get requester job-data) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status job-data) JOB-STATUS-POSTED) ERR-INVALID-STATUS)
    
    ;; Check if node is still available
    (asserts! (contract-call? .compute-node is-node-available selected-node) ERR-NODE-NOT-AVAILABLE)
    
    ;; Update job status and assign node
    (map-set jobs
      { job-id: job-id }
      (merge job-data {
        status: JOB-STATUS-ASSIGNED,
        assigned-node: (some selected-node),
        assigned-block: (some current-block)
      })
    )
    
    ;; Note: Node will update its own availability when it starts the job
    
    (ok true)
  )
)

;; Start job execution (node confirms job start)
(define-public (start-job (job-id uint))
  (let
    (
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (assigned-node (unwrap! (get assigned-node job-data) ERR-UNAUTHORIZED))
    )
    (asserts! (is-eq assigned-node tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status job-data) JOB-STATUS-ASSIGNED) ERR-INVALID-STATUS)
    
    ;; Update job status
    (map-set jobs
      { job-id: job-id }
      (merge job-data { status: JOB-STATUS-IN-PROGRESS })
    )
    
    (ok true)
  )
)

;; Complete a job (node reports completion)
(define-public (complete-job (job-id uint))
  (let
    (
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (assigned-node (unwrap! (get assigned-node job-data) ERR-UNAUTHORIZED))
      (escrow-data (unwrap! (map-get? job-escrow { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq assigned-node tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status job-data) JOB-STATUS-IN-PROGRESS) ERR-INVALID-STATUS)
    (asserts! (not (get released escrow-data)) ERR-ESCROW-FAILED)
    
    ;; Release escrow payment to node
    (try! (release-escrow job-id assigned-node))
    
    ;; Update job status
    (map-set jobs
      { job-id: job-id }
      (merge job-data {
        status: JOB-STATUS-COMPLETED,
        completion-block: (some current-block)
      })
    )
    
    ;; Note: Node will update its own availability after job completion
    
    ;; Update counters
    (var-set total-completed-jobs (+ (var-get total-completed-jobs) u1))
    
    (ok true)
  )
)

;; Cancel a job (only if not yet assigned)
(define-public (cancel-job (job-id uint))
  (let
    (
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (escrow-data (unwrap! (map-get? job-escrow { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (requester (get requester job-data))
    )
    (asserts! (is-eq requester tx-sender) ERR-UNAUTHORIZED)
    (asserts! (is-eq (get status job-data) JOB-STATUS-POSTED) ERR-INVALID-STATUS)
    (asserts! (not (get released escrow-data)) ERR-ESCROW-FAILED)
    
    ;; Refund escrow to requester
    (try! (stx-transfer? (get amount escrow-data) (as-contract tx-sender) requester))
    
    ;; Update escrow status
    (map-set job-escrow
      { job-id: job-id }
      (merge escrow-data {
        released: true,
        release-block: (some stacks-block-height)
      })
    )
    
    ;; Update job status
    (map-set jobs
      { job-id: job-id }
      (merge job-data { status: JOB-STATUS-CANCELLED })
    )
    
    (ok true)
  )
)

;; Rate a job participant (requester rates node or vice versa)
(define-public (rate-job-participant (job-id uint) (rating uint) (is-rating-node bool))
  (let
    (
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (assigned-node (unwrap! (get assigned-node job-data) ERR-JOB-NOT-FOUND))
    )
    (asserts! (is-eq (get status job-data) JOB-STATUS-COMPLETED) ERR-INVALID-STATUS)
    (asserts! (<= rating MAX-RATING) ERR-INVALID-RATING)
    (asserts! (> rating u0) ERR-INVALID-RATING)
    
    (if is-rating-node
      ;; Requester rating the node
      (begin
        (asserts! (is-eq (get requester job-data) tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-none (get rating-node job-data)) ERR-INVALID-STATUS)
        
        ;; Rate the node via cross-contract call
        (try! (contract-call? .compute-node rate-node assigned-node rating))
        
        ;; Update job record
        (map-set jobs
          { job-id: job-id }
          (merge job-data { rating-node: (some rating) })
        )
      )
      ;; Node rating the requester
      (begin
        (asserts! (is-eq assigned-node tx-sender) ERR-UNAUTHORIZED)
        (asserts! (is-none (get rating-requester job-data)) ERR-INVALID-STATUS)
        
        ;; Update job record (requester ratings stored locally)
        (map-set jobs
          { job-id: job-id }
          (merge job-data { rating-requester: (some rating) })
        )
      )
    )
    
    (ok true)
  )
)

;; Create a dispute
(define-public (create-dispute (job-id uint) (reason (string-ascii 300)))
  (let
    (
      (job-data (unwrap! (map-get? jobs { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (assigned-node (unwrap! (get assigned-node job-data) ERR-JOB-NOT-FOUND))
      (current-block stacks-block-height)
    )
    (asserts! (or (is-eq (get requester job-data) tx-sender) (is-eq assigned-node tx-sender)) ERR-UNAUTHORIZED)
    (asserts! (or (is-eq (get status job-data) JOB-STATUS-IN-PROGRESS) (is-eq (get status job-data) JOB-STATUS-COMPLETED)) ERR-INVALID-STATUS)
    (asserts! (is-none (map-get? disputes { job-id: job-id })) ERR-DISPUTE-EXISTS)
    (asserts! (> (len reason) u0) ERR-INVALID-JOB-PARAMS)
    
    ;; Create dispute
    (map-set disputes
      { job-id: job-id }
      {
        initiator: tx-sender,
        reason: reason,
        created-block: current-block,
        resolved: false,
        resolution: none
      }
    )
    
    ;; Update job status
    (map-set jobs
      { job-id: job-id }
      (merge job-data { status: JOB-STATUS-DISPUTED })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get job details
(define-read-only (get-job-details (job-id uint))
  (map-get? jobs { job-id: job-id })
)

;; Get job escrow info
(define-read-only (get-job-escrow (job-id uint))
  (map-get? job-escrow { job-id: job-id })
)

;; Get job application
(define-read-only (get-job-application (job-id uint) (node-id principal))
  (map-get? job-applications { job-id: job-id, node-id: node-id })
)

;; Get dispute info
(define-read-only (get-dispute (job-id uint))
  (map-get? disputes { job-id: job-id })
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-jobs: (var-get total-jobs),
    total-completed-jobs: (var-get total-completed-jobs),
    total-platform-fees: (var-get total-platform-fees),
    next-job-id: (var-get next-job-id)
  }
)

;; Check if job exists
(define-read-only (job-exists (job-id uint))
  (is-some (map-get? jobs { job-id: job-id }))
)

;; Get jobs by status (helper for UI)
(define-read-only (get-job-status (job-id uint))
  (match (map-get? jobs { job-id: job-id })
    job-data (some (get status job-data))
    none
  )
)

;; Private functions

;; Release escrow payment
(define-private (release-escrow (job-id uint) (recipient principal))
  (let
    (
      (escrow-data (unwrap! (map-get? job-escrow { job-id: job-id }) ERR-JOB-NOT-FOUND))
      (amount (get amount escrow-data))
      (platform-fee (/ (* amount PLATFORM-FEE-PERCENT) u100))
      (node-payment (- amount platform-fee))
    )
    (asserts! (not (get released escrow-data)) ERR-ESCROW-FAILED)
    
    ;; Transfer payment to node via cross-contract call
    (try! (contract-call? .compute-node add-earnings recipient node-payment))
    
    ;; Update platform fees
    (var-set total-platform-fees (+ (var-get total-platform-fees) platform-fee))
    
    ;; Update escrow status
    (map-set job-escrow
      { job-id: job-id }
      (merge escrow-data {
        released: true,
        release-block: (some stacks-block-height)
      })
    )
    
    (ok node-payment)
  )
)
