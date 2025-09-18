;; title: compute-node
;; version: 1.0.0
;; summary: Smart contract for managing compute nodes in the distributed computing marketplace
;; description: Handles node registration, resource specifications, availability, and earnings management

;; Error constants
(define-constant ERR-NODE-NOT-FOUND (err u100))
(define-constant ERR-NODE-ALREADY-EXISTS (err u101))
(define-constant ERR-INVALID-SPECS (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-UNAUTHORIZED (err u104))
(define-constant ERR-NODE-OFFLINE (err u105))
(define-constant ERR-INVALID-RATING (err u106))

;; Platform constants
(define-constant PLATFORM-FEE-PERCENT u5) ;; 5% platform fee
(define-constant MIN-CPU-CORES u1)
(define-constant MIN-RAM-GB u1)
(define-constant MIN-STORAGE-GB u10)
(define-constant MAX-RATING u5)

;; Contract owner
(define-data-var contract-owner principal tx-sender)

;; Platform stats
(define-data-var total-nodes uint u0)
(define-data-var total-active-nodes uint u0)

;; Node data structure
(define-map nodes
  { node-id: principal }
  {
    owner: principal,
    cpu-cores: uint,
    ram-gb: uint,
    storage-gb: uint,
    hourly-rate: uint, ;; in microSTX
    is-available: bool,
    reputation-score: uint, ;; out of 500 (100 * 5 ratings)
    total-ratings: uint,
    total-jobs-completed: uint,
    total-earnings: uint,
    pending-earnings: uint,
    registration-block: uint,
    last-activity-block: uint
  }
)

;; Node performance metrics
(define-map node-performance
  { node-id: principal }
  {
    uptime-percentage: uint, ;; out of 10000 (100.00%)
    avg-response-time: uint, ;; in milliseconds
    success-rate: uint, ;; out of 10000 (100.00%)
    last-performance-update: uint
  }
)

;; Available resources (for quick matching)
(define-map resource-index
  { cpu-cores: uint, ram-gb: uint }
  { node-count: uint }
)

;; Public Functions

;; Register a new compute node
(define-public (register-node (cpu-cores uint) (ram-gb uint) (storage-gb uint) (hourly-rate uint))
  (let
    (
      (node-id tx-sender)
      (current-block stacks-block-height)
    )
    (asserts! (is-none (map-get? nodes { node-id: node-id })) ERR-NODE-ALREADY-EXISTS)
    (asserts! (>= cpu-cores MIN-CPU-CORES) ERR-INVALID-SPECS)
    (asserts! (>= ram-gb MIN-RAM-GB) ERR-INVALID-SPECS)
    (asserts! (>= storage-gb MIN-STORAGE-GB) ERR-INVALID-SPECS)
    (asserts! (> hourly-rate u0) ERR-INVALID-SPECS)
    
    ;; Register the node
    (map-set nodes
      { node-id: node-id }
      {
        owner: tx-sender,
        cpu-cores: cpu-cores,
        ram-gb: ram-gb,
        storage-gb: storage-gb,
        hourly-rate: hourly-rate,
        is-available: true,
        reputation-score: u250, ;; Start with neutral rating (2.5/5)
        total-ratings: u0,
        total-jobs-completed: u0,
        total-earnings: u0,
        pending-earnings: u0,
        registration-block: current-block,
        last-activity-block: current-block
      }
    )
    
    ;; Initialize performance metrics
    (map-set node-performance
      { node-id: node-id }
      {
        uptime-percentage: u10000, ;; Start with 100% uptime
        avg-response-time: u0,
        success-rate: u10000, ;; Start with 100% success rate
        last-performance-update: current-block
      }
    )
    
    ;; Update resource index
    (update-resource-index cpu-cores ram-gb true)
    
    ;; Update counters
    (var-set total-nodes (+ (var-get total-nodes) u1))
    (var-set total-active-nodes (+ (var-get total-active-nodes) u1))
    
    (ok true)
  )
)

;; Update node availability
(define-public (update-availability (is-available bool))
  (let
    (
      (node-id tx-sender)
      (node-data (unwrap! (map-get? nodes { node-id: node-id }) ERR-NODE-NOT-FOUND))
      (was-available (get is-available node-data))
    )
    (asserts! (is-eq (get owner node-data) tx-sender) ERR-UNAUTHORIZED)
    
    ;; Update node availability
    (map-set nodes
      { node-id: node-id }
      (merge node-data {
        is-available: is-available,
        last-activity-block: stacks-block-height
      })
    )
    
    ;; Update active node counter
    (if (and was-available (not is-available))
      (var-set total-active-nodes (- (var-get total-active-nodes) u1))
      (if (and (not was-available) is-available)
        (var-set total-active-nodes (+ (var-get total-active-nodes) u1))
        true
      )
    )
    
    (ok true)
  )
)

;; Update node specifications
(define-public (update-specs (cpu-cores uint) (ram-gb uint) (storage-gb uint) (hourly-rate uint))
  (let
    (
      (node-id tx-sender)
      (node-data (unwrap! (map-get? nodes { node-id: node-id }) ERR-NODE-NOT-FOUND))
      (old-cpu (get cpu-cores node-data))
      (old-ram (get ram-gb node-data))
    )
    (asserts! (is-eq (get owner node-data) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (>= cpu-cores MIN-CPU-CORES) ERR-INVALID-SPECS)
    (asserts! (>= ram-gb MIN-RAM-GB) ERR-INVALID-SPECS)
    (asserts! (>= storage-gb MIN-STORAGE-GB) ERR-INVALID-SPECS)
    (asserts! (> hourly-rate u0) ERR-INVALID-SPECS)
    
    ;; Update resource index (remove old, add new)
    (update-resource-index old-cpu old-ram false)
    (update-resource-index cpu-cores ram-gb true)
    
    ;; Update node specs
    (map-set nodes
      { node-id: node-id }
      (merge node-data {
        cpu-cores: cpu-cores,
        ram-gb: ram-gb,
        storage-gb: storage-gb,
        hourly-rate: hourly-rate,
        last-activity-block: stacks-block-height
      })
    )
    
    (ok true)
  )
)

;; Add earnings to a node (called by marketplace contract)
(define-public (add-earnings (node-id principal) (amount uint))
  (let
    (
      (node-data (unwrap! (map-get? nodes { node-id: node-id }) ERR-NODE-NOT-FOUND))
      (platform-fee (/ (* amount PLATFORM-FEE-PERCENT) u100))
      (node-earnings (- amount platform-fee))
    )
    ;; Only marketplace contract can call this
    ;; TODO: Add contract caller validation when marketplace is deployed
    
    (map-set nodes
      { node-id: node-id }
      (merge node-data {
        pending-earnings: (+ (get pending-earnings node-data) node-earnings),
        total-earnings: (+ (get total-earnings node-data) node-earnings),
        total-jobs-completed: (+ (get total-jobs-completed node-data) u1),
        last-activity-block: stacks-block-height
      })
    )
    
    (ok node-earnings)
  )
)

;; Withdraw accumulated earnings
(define-public (withdraw-earnings)
  (let
    (
      (node-id tx-sender)
      (node-data (unwrap! (map-get? nodes { node-id: node-id }) ERR-NODE-NOT-FOUND))
      (earnings (get pending-earnings node-data))
    )
    (asserts! (is-eq (get owner node-data) tx-sender) ERR-UNAUTHORIZED)
    (asserts! (> earnings u0) ERR-INSUFFICIENT-BALANCE)
    
    ;; Transfer earnings to node owner
    (try! (stx-transfer? earnings (as-contract tx-sender) tx-sender))
    
    ;; Reset pending earnings
    (map-set nodes
      { node-id: node-id }
      (merge node-data { pending-earnings: u0 })
    )
    
    (ok earnings)
  )
)

;; Rate a node (called by job requester after completion)
(define-public (rate-node (node-id principal) (rating uint))
  (let
    (
      (node-data (unwrap! (map-get? nodes { node-id: node-id }) ERR-NODE-NOT-FOUND))
      (current-score (get reputation-score node-data))
      (current-ratings (get total-ratings node-data))
      (new-total-ratings (+ current-ratings u1))
      (new-score (/ (+ current-score (* rating u100)) new-total-ratings))
    )
    (asserts! (<= rating MAX-RATING) ERR-INVALID-RATING)
    (asserts! (> rating u0) ERR-INVALID-RATING)
    ;; TODO: Add validation that tx-sender has actually used this node
    
    (map-set nodes
      { node-id: node-id }
      (merge node-data {
        reputation-score: new-score,
        total-ratings: new-total-ratings
      })
    )
    
    (ok true)
  )
)

;; Update performance metrics (called by monitoring system)
(define-public (update-performance (node-id principal) (uptime uint) (response-time uint) (success-rate uint))
  (let
    (
      (node-data (unwrap! (map-get? nodes { node-id: node-id }) ERR-NODE-NOT-FOUND))
    )
    ;; TODO: Add proper authorization for performance updates
    (asserts! (<= uptime u10000) ERR-INVALID-SPECS)
    (asserts! (<= success-rate u10000) ERR-INVALID-SPECS)
    
    (map-set node-performance
      { node-id: node-id }
      {
        uptime-percentage: uptime,
        avg-response-time: response-time,
        success-rate: success-rate,
        last-performance-update: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get node information
(define-read-only (get-node-info (node-id principal))
  (map-get? nodes { node-id: node-id })
)

;; Get node performance metrics
(define-read-only (get-node-performance (node-id principal))
  (map-get? node-performance { node-id: node-id })
)

;; Check if node exists
(define-read-only (node-exists (node-id principal))
  (is-some (map-get? nodes { node-id: node-id }))
)

;; Check if node is available
(define-read-only (is-node-available (node-id principal))
  (match (map-get? nodes { node-id: node-id })
    node-data (get is-available node-data)
    false
  )
)

;; Get node reputation (returns score out of 500)
(define-read-only (get-node-reputation (node-id principal))
  (match (map-get? nodes { node-id: node-id })
    node-data (some (get reputation-score node-data))
    none
  )
)

;; Get platform statistics
(define-read-only (get-platform-stats)
  {
    total-nodes: (var-get total-nodes),
    total-active-nodes: (var-get total-active-nodes)
  }
)

;; Private functions

;; Update resource index for matching
(define-private (update-resource-index (cpu-cores uint) (ram-gb uint) (increment bool))
  (let
    (
      (current-count (default-to u0 (get node-count (map-get? resource-index { cpu-cores: cpu-cores, ram-gb: ram-gb }))))
      (new-count (if increment (+ current-count u1) (- current-count u1)))
    )
    (if (> new-count u0)
      (map-set resource-index
        { cpu-cores: cpu-cores, ram-gb: ram-gb }
        { node-count: new-count }
      )
      (map-delete resource-index { cpu-cores: cpu-cores, ram-gb: ram-gb })
    )
    true
  )
)
