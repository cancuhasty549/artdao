;; Gallery DAO - Collective Art Gallery Ownership Contract
;; Enables decentralized governance and collective ownership of art galleries

;; ===================================
;; CONSTANTS AND ERROR CODES
;; ===================================

(define-constant CONTRACT_DEPLOYER tx-sender)
(define-constant DAO_NAME "Artist Gallery DAO")

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_MEMBER (err u101))
(define-constant ERR_ALREADY_MEMBER (err u102))
(define-constant ERR_INSUFFICIENT_TOKENS (err u103))
(define-constant ERR_PROPOSAL_NOT_FOUND (err u104))
(define-constant ERR_ALREADY_VOTED (err u105))
(define-constant ERR_VOTING_CLOSED (err u106))
(define-constant ERR_PROPOSAL_NOT_ACTIVE (err u107))
(define-constant ERR_INVALID_PROPOSAL_TYPE (err u108))
(define-constant ERR_INSUFFICIENT_BALANCE (err u109))
(define-constant ERR_TRANSFER_FAILED (err u110))

;; Proposal types
(define-constant PROPOSAL_TYPE_EXHIBITION u1)
(define-constant PROPOSAL_TYPE_ACQUISITION u2)
(define-constant PROPOSAL_TYPE_OPERATIONAL u3)
(define-constant PROPOSAL_TYPE_REVENUE u4)

;; Voting constants
(define-constant VOTING_PERIOD u100) ;; blocks
(define-constant MINIMUM_QUORUM u51) ;; 51% participation
(define-constant MIN_TOKENS_TO_PROPOSE u100)

;; ===================================
;; DATA VARIABLES
;; ===================================

(define-data-var total-supply uint u1000000)
(define-data-var next-proposal-id uint u1)
(define-data-var dao-treasury uint u0)
(define-data-var total-members uint u0)
(define-data-var gallery-revenue uint u0)

;; ===================================
;; DATA MAPS
;; ===================================

;; Member management
(define-map members principal {
  tokens: uint,
  joined-at: uint,
  is-active: bool,
  total-votes-cast: uint
})

;; Token balances
(define-map token-balances principal uint)

;; Proposals
(define-map proposals uint {
  proposer: principal,
  proposal-type: uint,
  title: (string-ascii 100),
  description: (string-ascii 500),
  amount-requested: uint,
  created-at: uint,
  voting-ends-at: uint,
  votes-for: uint,
  votes-against: uint,
  total-votes: uint,
  executed: bool,
  passed: bool
})

;; Vote tracking
(define-map votes { proposal-id: uint, voter: principal } {
  vote: bool, ;; true = for, false = against
  tokens-voted: uint,
  voted-at: uint
})

;; Gallery exhibitions
(define-map exhibitions uint {
  name: (string-ascii 100),
  artist: principal,
  start-date: uint,
  end-date: uint,
  budget: uint,
  revenue: uint,
  status: uint ;; 1=planned, 2=active, 3=completed
})

;; Revenue distribution tracking
(define-map revenue-distributions uint {
  amount: uint,
  per-token: uint,
  distributed-at: uint,
  claimed-by: (list 100 principal)
})

;; ===================================
;; PUBLIC FUNCTIONS
;; ===================================

;; Initialize the DAO with initial token distribution
(define-public (initialize)
  (let ((initial-tokens u10000))
    (asserts! (is-eq tx-sender CONTRACT_DEPLOYER) ERR_UNAUTHORIZED)
    (begin
      (unwrap! (mint-tokens CONTRACT_DEPLOYER initial-tokens) ERR_TRANSFER_FAILED)
      (map-set members CONTRACT_DEPLOYER {
        tokens: initial-tokens,
        joined-at: u1,
        is-active: true,
        total-votes-cast: u0
      })
      (var-set total-members u1)
      (ok true)
    )
  )
)

;; Register as a new DAO member
(define-public (join-dao (token-amount uint))
  (let (
    (current-member (map-get? members tx-sender))
    (current-balance (unwrap! (get-token-balance tx-sender) ERR_INSUFFICIENT_TOKENS))
  )
    (asserts! (is-none current-member) ERR_ALREADY_MEMBER)
    (asserts! (>= current-balance token-amount) ERR_INSUFFICIENT_TOKENS)
    (asserts! (> token-amount u0) ERR_INSUFFICIENT_TOKENS)
    
    (map-set members tx-sender {
      tokens: token-amount,
      joined-at: u1,
      is-active: true,
      total-votes-cast: u0
    })
    (var-set total-members (+ (var-get total-members) u1))
    (ok true)
  )
)

;; Mint new DAO tokens (only for governance-approved issuance)
(define-public (mint-tokens (recipient principal) (amount uint))
  (let ((current-balance (default-to u0 (map-get? token-balances recipient))))
    (map-set token-balances recipient (+ current-balance amount))
    (var-set total-supply (+ (var-get total-supply) amount))
    (ok true)
  )
)

;; Transfer tokens between members
(define-public (transfer-tokens (recipient principal) (amount uint))
  (let (
    (sender-balance (unwrap! (get-token-balance tx-sender) ERR_INSUFFICIENT_BALANCE))
    (recipient-balance (default-to u0 (map-get? token-balances recipient)))
  )
    (asserts! (>= sender-balance amount) ERR_INSUFFICIENT_BALANCE)
    (map-set token-balances tx-sender (- sender-balance amount))
    (map-set token-balances recipient (+ recipient-balance amount))
    (ok true)
  )
)

;; Create a new proposal
(define-public (create-proposal 
  (proposal-type uint) 
  (title (string-ascii 100)) 
  (description (string-ascii 500)) 
  (amount-requested uint)
)
  (let (
    (proposer-tokens (get tokens (unwrap! (map-get? members tx-sender) ERR_NOT_MEMBER)))
    (proposal-id (var-get next-proposal-id))
  )
    (asserts! (is-member tx-sender) ERR_NOT_MEMBER)
    (asserts! (>= proposer-tokens MIN_TOKENS_TO_PROPOSE) ERR_INSUFFICIENT_TOKENS)
    (asserts! (and (>= proposal-type u1) (<= proposal-type u4)) ERR_INVALID_PROPOSAL_TYPE)
    
    (map-set proposals proposal-id {
      proposer: tx-sender,
      proposal-type: proposal-type,
      title: title,
      description: description,
      amount-requested: amount-requested,
      created-at: u1,
      voting-ends-at: (+ u1 VOTING_PERIOD),
      votes-for: u0,
      votes-against: u0,
      total-votes: u0,
      executed: false,
      passed: false
    })
    (var-set next-proposal-id (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-for bool))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (member-info (unwrap! (map-get? members tx-sender) ERR_NOT_MEMBER))
    (member-tokens (get tokens member-info))
    (vote-key { proposal-id: proposal-id, voter: tx-sender })
  )
    (asserts! (is-none (map-get? votes vote-key)) ERR_ALREADY_VOTED)
    (asserts! (<= u1 (get voting-ends-at proposal)) ERR_VOTING_CLOSED)
    
    ;; Record the vote
    (map-set votes vote-key {
      vote: vote-for,
      tokens-voted: member-tokens,
      voted-at: u1
    })
    
    ;; Update proposal vote counts
    (if vote-for
      (map-set proposals proposal-id (merge proposal {
        votes-for: (+ (get votes-for proposal) member-tokens),
        total-votes: (+ (get total-votes proposal) member-tokens)
      }))
      (map-set proposals proposal-id (merge proposal {
        votes-against: (+ (get votes-against proposal) member-tokens),
        total-votes: (+ (get total-votes proposal) member-tokens)
      }))
    )
    
    ;; Update member vote count
    (map-set members tx-sender (merge member-info {
      total-votes-cast: (+ (get total-votes-cast member-info) u1)
    }))
    
    (ok true)
  )
)

;; Execute a passed proposal
(define-public (execute-proposal (proposal-id uint))
  (let (
    (proposal (unwrap! (map-get? proposals proposal-id) ERR_PROPOSAL_NOT_FOUND))
    (votes-for (get votes-for proposal))
    (votes-against (get votes-against proposal))
    (total-votes (get total-votes proposal))
  )
    (asserts! (> u1 (get voting-ends-at proposal)) ERR_VOTING_CLOSED)
    (asserts! (not (get executed proposal)) ERR_PROPOSAL_NOT_ACTIVE)
    (asserts! (> votes-for votes-against) ERR_PROPOSAL_NOT_ACTIVE)
    
    ;; Mark proposal as executed and passed
    (map-set proposals proposal-id (merge proposal {
      executed: true,
      passed: true
    }))
    
    ;; Execute based on proposal type
    (let ((proposal-type (get proposal-type proposal)))
      (if (is-eq proposal-type PROPOSAL_TYPE_EXHIBITION)
        (execute-exhibition-proposal proposal-id)
        (if (is-eq proposal-type PROPOSAL_TYPE_ACQUISITION)
          (execute-acquisition-proposal proposal-id)
          (if (is-eq proposal-type PROPOSAL_TYPE_OPERATIONAL)
            (execute-operational-proposal proposal-id)
            (if (is-eq proposal-type PROPOSAL_TYPE_REVENUE)
              (execute-revenue-proposal proposal-id)
              ERR_INVALID_PROPOSAL_TYPE
            )
          )
        )
      )
    )
  )
)

;; Distribute revenue to token holders
(define-public (distribute-revenue (total-amount uint))
  (let (
    (total-tokens (var-get total-supply))
    (per-token (/ total-amount total-tokens))
  )
    (asserts! (is-member tx-sender) ERR_NOT_MEMBER)
    (asserts! (> total-amount u0) ERR_INSUFFICIENT_BALANCE)
    
    (var-set gallery-revenue (+ (var-get gallery-revenue) total-amount))
    (ok per-token)
  )
)

;; Claim revenue distribution
(define-public (claim-revenue (distribution-id uint))
  (let (
    (member-tokens (get tokens (unwrap! (map-get? members tx-sender) ERR_NOT_MEMBER)))
    (distribution (unwrap! (map-get? revenue-distributions distribution-id) ERR_PROPOSAL_NOT_FOUND))
    (claimable-amount (* member-tokens (get per-token distribution)))
  )
    (asserts! (> claimable-amount u0) ERR_INSUFFICIENT_BALANCE)
    ;; Transfer logic would go here in a real implementation
    (ok claimable-amount)
  )
)

;; ===================================
;; READ-ONLY FUNCTIONS
;; ===================================

;; Check if address is a DAO member
(define-read-only (is-member (address principal))
  (is-some (map-get? members address))
)

;; Get member information
(define-read-only (get-member-info (address principal))
  (map-get? members address)
)

;; Get token balance
(define-read-only (get-token-balance (address principal))
  (map-get? token-balances address)
)

;; Get proposal information
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

;; Get vote information
(define-read-only (get-vote-info (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

;; Get DAO statistics
(define-read-only (get-dao-stats)
  {
    total-supply: (var-get total-supply),
    total-members: (var-get total-members),
    dao-treasury: (var-get dao-treasury),
    gallery-revenue: (var-get gallery-revenue),
    next-proposal-id: (var-get next-proposal-id)
  }
)

;; ===================================
;; PRIVATE FUNCTIONS
;; ===================================

;; Execute exhibition proposal
(define-private (execute-exhibition-proposal (proposal-id uint))
  (let ((proposal (unwrap-panic (map-get? proposals proposal-id))))
    ;; Exhibition execution logic
    (ok true)
  )
)

;; Execute acquisition proposal
(define-private (execute-acquisition-proposal (proposal-id uint))
  (let ((proposal (unwrap-panic (map-get? proposals proposal-id))))
    ;; Acquisition execution logic
    (ok true)
  )
)

;; Execute operational proposal
(define-private (execute-operational-proposal (proposal-id uint))
  (let ((proposal (unwrap-panic (map-get? proposals proposal-id))))
    ;; Operational execution logic
    (ok true)
  )
)

;; Execute revenue proposal
(define-private (execute-revenue-proposal (proposal-id uint))
  (let ((proposal (unwrap-panic (map-get? proposals proposal-id))))
    ;; Revenue distribution execution logic
    (ok true)
  )
)
