;; Artwork Registry - Digital Provenance and Authentication System
;; Manages artwork registration, ownership tracking, and exhibition history

;; ===================================
;; CONSTANTS AND ERROR CODES
;; ===================================

(define-constant CONTRACT_DEPLOYER tx-sender)
(define-constant REGISTRY_NAME "Artist DAO Registry")

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_ARTWORK_NOT_FOUND (err u201))
(define-constant ERR_ARTWORK_EXISTS (err u202))
(define-constant ERR_NOT_OWNER (err u203))
(define-constant ERR_INVALID_ARTWORK_STATUS (err u204))
(define-constant ERR_EXHIBITION_NOT_FOUND (err u205))
(define-constant ERR_INVALID_EXHIBITION_DATES (err u206))
(define-constant ERR_ARTWORK_IN_EXHIBITION (err u207))
(define-constant ERR_INVALID_PRICE (err u208))
(define-constant ERR_TRANSFER_FAILED (err u209))
(define-constant ERR_INSUFFICIENT_PAYMENT (err u210))

;; Artwork status constants
(define-constant STATUS_REGISTERED u1)
(define-constant STATUS_VERIFIED u2)
(define-constant STATUS_IN_EXHIBITION u3)
(define-constant STATUS_FOR_SALE u4)
(define-constant STATUS_SOLD u5)

;; Exhibition status constants
(define-constant EXHIBITION_PLANNED u1)
(define-constant EXHIBITION_ACTIVE u2)
(define-constant EXHIBITION_COMPLETED u3)
(define-constant EXHIBITION_CANCELLED u4)

;; Authentication levels
(define-constant AUTH_SELF_DECLARED u1)
(define-constant AUTH_COMMUNITY_VERIFIED u2)
(define-constant AUTH_EXPERT_VERIFIED u3)
(define-constant AUTH_INSTITUTIONAL_VERIFIED u4)

;; ===================================
;; DATA VARIABLES
;; ===================================

(define-data-var next-artwork-id uint u1)
(define-data-var next-exhibition-id uint u1)
(define-data-var total-artworks uint u0)
(define-data-var total-exhibitions uint u0)
(define-data-var registry-fee uint u1000) ;; Fee for artwork registration

;; ===================================
;; DATA MAPS
;; ===================================

;; Core artwork information
(define-map artworks uint {
  title: (string-ascii 100),
  artist: principal,
  current-owner: principal,
  creation-date: uint,
  medium: (string-ascii 50),
  dimensions: (string-ascii 50),
  description: (string-ascii 500),
  image-hash: (string-ascii 64), ;; IPFS or similar hash
  status: uint,
  authentication-level: uint,
  estimated-value: uint,
  for-sale-price: (optional uint),
  registered-at: uint,
  last-updated: uint
})

;; Artwork provenance chain
(define-map provenance { artwork-id: uint, sequence: uint } {
  previous-owner: principal,
  new-owner: principal,
  transfer-date: uint,
  transfer-price: (optional uint),
  transfer-type: (string-ascii 20), ;; "sale", "gift", "inheritance", etc.
  verified: bool,
  notes: (string-ascii 200)
})

;; Artwork authentication records
(define-map authentications { artwork-id: uint, authenticator: principal } {
  authentication-level: uint,
  authenticated-at: uint,
  signature: (string-ascii 100),
  notes: (string-ascii 300),
  valid: bool
})

;; Exhibition information
(define-map exhibitions uint {
  name: (string-ascii 100),
  curator: principal,
  gallery-location: (string-ascii 100),
  start-date: uint,
  end-date: uint,
  description: (string-ascii 500),
  status: uint,
  total-artworks: uint,
  estimated-attendance: uint,
  actual-attendance: (optional uint),
  revenue: uint
})

;; Exhibition-artwork relationships
(define-map exhibition-artworks { exhibition-id: uint, artwork-id: uint } {
  display-order: uint,
  special-notes: (string-ascii 200),
  insurance-value: uint,
  added-at: uint
})

;; Artwork sales history
(define-map sales-history { artwork-id: uint, sale-id: uint } {
  seller: principal,
  buyer: principal,
  sale-price: uint,
  sale-date: uint,
  gallery-commission: uint,
  artist-royalty: uint,
  payment-method: (string-ascii 20)
})

;; Artist portfolios
(define-map artist-portfolios principal {
  total-artworks: uint,
  total-sales: uint,
  total-revenue: uint,
  average-price: uint,
  registered-since: uint,
  verified-artist: bool
})

;; Gallery exhibition history
(define-map gallery-history { gallery: principal, exhibition-id: uint } {
  hosting-fee: uint,
  profit-share: uint,
  artworks-sold: uint,
  total-revenue: uint,
  visitor-count: uint
})

;; ===================================
;; PUBLIC FUNCTIONS
;; ===================================

;; Register a new artwork in the registry
(define-public (register-artwork
  (title (string-ascii 100))
  (creation-date uint)
  (medium (string-ascii 50))
  (dimensions (string-ascii 50))
  (description (string-ascii 500))
  (image-hash (string-ascii 64))
  (estimated-value uint)
)
  (let (
    (artwork-id (var-get next-artwork-id))
    (registration-fee (var-get registry-fee))
  )
    (asserts! (> (len title) u0) ERR_INVALID_ARTWORK_STATUS)
    (asserts! (> (len description) u0) ERR_INVALID_ARTWORK_STATUS)
    (asserts! (> estimated-value u0) ERR_INVALID_PRICE)
    
    (begin
      ;; Register the artwork
      (map-set artworks artwork-id {
        title: title,
        artist: tx-sender,
        current-owner: tx-sender,
        creation-date: creation-date,
        medium: medium,
        dimensions: dimensions,
        description: description,
        image-hash: image-hash,
        status: STATUS_REGISTERED,
        authentication-level: AUTH_SELF_DECLARED,
        estimated-value: estimated-value,
        for-sale-price: none,
        registered-at: u1,
        last-updated: u1
      })
      
      ;; Create initial provenance record
      (map-set provenance { artwork-id: artwork-id, sequence: u0 } {
        previous-owner: tx-sender,
        new-owner: tx-sender,
        transfer-date: u1,
        transfer-price: none,
        transfer-type: "creation",
        verified: true,
        notes: "Initial artwork creation and registration"
      })
      
      ;; Update artist portfolio
      (unwrap! (update-artist-portfolio tx-sender artwork-id u0) ERR_TRANSFER_FAILED)
      
      ;; Update counters
      (var-set next-artwork-id (+ artwork-id u1))
      (var-set total-artworks (+ (var-get total-artworks) u1))
      
      (ok artwork-id)
    )
  )
)

;; Transfer artwork ownership
(define-public (transfer-artwork 
  (artwork-id uint)
  (new-owner principal)
  (transfer-price (optional uint))
  (transfer-type (string-ascii 20))
  (notes (string-ascii 200))
)
  (let (
    (artwork (unwrap! (map-get? artworks artwork-id) ERR_ARTWORK_NOT_FOUND))
    (current-owner (get current-owner artwork))
    (provenance-sequence (get-next-provenance-sequence artwork-id))
  )
    (asserts! (is-eq tx-sender current-owner) ERR_NOT_OWNER)
    (asserts! (not (is-eq (get status artwork) STATUS_IN_EXHIBITION)) ERR_ARTWORK_IN_EXHIBITION)
    
    ;; Update artwork ownership
    (map-set artworks artwork-id (merge artwork {
      current-owner: new-owner,
      last-updated: u1,
      status: (if (is-some transfer-price) STATUS_SOLD STATUS_REGISTERED)
    }))
    
    ;; Create provenance record
    (map-set provenance { artwork-id: artwork-id, sequence: provenance-sequence } {
      previous-owner: current-owner,
      new-owner: new-owner,
      transfer-date: u1,
      transfer-price: transfer-price,
      transfer-type: transfer-type,
      verified: true,
      notes: notes
    })
    
    ;; Update portfolios
    (unwrap! (update-artist-portfolio current-owner artwork-id (default-to u0 transfer-price)) ERR_TRANSFER_FAILED)
    (unwrap! (update-artist-portfolio new-owner artwork-id u0) ERR_TRANSFER_FAILED)
    
    (ok true)
  )
)

;; Authenticate an artwork
(define-public (authenticate-artwork
  (artwork-id uint)
  (authentication-level uint)
  (signature (string-ascii 100))
  (notes (string-ascii 300))
)
  (let (
    (artwork (unwrap! (map-get? artworks artwork-id) ERR_ARTWORK_NOT_FOUND))
  )
    (asserts! (and (>= authentication-level u1) (<= authentication-level u4)) ERR_INVALID_ARTWORK_STATUS)
    
    ;; Record authentication
    (map-set authentications { artwork-id: artwork-id, authenticator: tx-sender } {
      authentication-level: authentication-level,
      authenticated-at: u1,
      signature: signature,
      notes: notes,
      valid: true
    })
    
    ;; Update artwork authentication level if higher
    (if (> authentication-level (get authentication-level artwork))
      (map-set artworks artwork-id (merge artwork {
        authentication-level: authentication-level,
        last-updated: u1
      }))
      true
    )
    
    (ok true)
  )
)

;; Create an exhibition
(define-public (create-exhibition
  (name (string-ascii 100))
  (gallery-location (string-ascii 100))
  (start-date uint)
  (end-date uint)
  (description (string-ascii 500))
  (estimated-attendance uint)
)
  (let (
    (exhibition-id (var-get next-exhibition-id))
  )
    (asserts! (> end-date start-date) ERR_INVALID_EXHIBITION_DATES)
    (asserts! (> (len name) u0) ERR_INVALID_ARTWORK_STATUS)
    
    (map-set exhibitions exhibition-id {
      name: name,
      curator: tx-sender,
      gallery-location: gallery-location,
      start-date: start-date,
      end-date: end-date,
      description: description,
      status: EXHIBITION_PLANNED,
      total-artworks: u0,
      estimated-attendance: estimated-attendance,
      actual-attendance: none,
      revenue: u0
    })
    
    (var-set next-exhibition-id (+ exhibition-id u1))
    (var-set total-exhibitions (+ (var-get total-exhibitions) u1))
    
    (ok exhibition-id)
  )
)

;; Add artwork to exhibition
(define-public (add-artwork-to-exhibition
  (exhibition-id uint)
  (artwork-id uint)
  (display-order uint)
  (special-notes (string-ascii 200))
  (insurance-value uint)
)
  (let (
    (exhibition (unwrap! (map-get? exhibitions exhibition-id) ERR_EXHIBITION_NOT_FOUND))
    (artwork (unwrap! (map-get? artworks artwork-id) ERR_ARTWORK_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get curator exhibition)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status exhibition) EXHIBITION_PLANNED) ERR_INVALID_EXHIBITION_DATES)
    (asserts! (not (is-eq (get status artwork) STATUS_IN_EXHIBITION)) ERR_ARTWORK_IN_EXHIBITION)
    
    ;; Add artwork to exhibition
    (map-set exhibition-artworks { exhibition-id: exhibition-id, artwork-id: artwork-id } {
      display-order: display-order,
      special-notes: special-notes,
      insurance-value: insurance-value,
      added-at: u1
    })
    
    ;; Update artwork status
    (map-set artworks artwork-id (merge artwork {
      status: STATUS_IN_EXHIBITION,
      last-updated: u1
    }))
    
    ;; Update exhibition artwork count
    (map-set exhibitions exhibition-id (merge exhibition {
      total-artworks: (+ (get total-artworks exhibition) u1)
    }))
    
    (ok true)
  )
)

;; Set artwork for sale
(define-public (set-artwork-for-sale (artwork-id uint) (sale-price uint))
  (let (
    (artwork (unwrap! (map-get? artworks artwork-id) ERR_ARTWORK_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get current-owner artwork)) ERR_NOT_OWNER)
    (asserts! (> sale-price u0) ERR_INVALID_PRICE)
    (asserts! (not (is-eq (get status artwork) STATUS_IN_EXHIBITION)) ERR_ARTWORK_IN_EXHIBITION)
    
    (map-set artworks artwork-id (merge artwork {
      status: STATUS_FOR_SALE,
      for-sale-price: (some sale-price),
      last-updated: u1
    }))
    
    (ok true)
  )
)

;; Purchase artwork
(define-public (purchase-artwork (artwork-id uint))
  (let (
    (artwork (unwrap! (map-get? artworks artwork-id) ERR_ARTWORK_NOT_FOUND))
    (sale-price (unwrap! (get for-sale-price artwork) ERR_INVALID_PRICE))
    (current-owner (get current-owner artwork))
  )
    (asserts! (is-eq (get status artwork) STATUS_FOR_SALE) ERR_INVALID_ARTWORK_STATUS)
    (asserts! (not (is-eq tx-sender current-owner)) ERR_NOT_OWNER)
    
    ;; Transfer ownership
    (unwrap! (transfer-artwork artwork-id tx-sender (some sale-price) "sale" "Direct purchase from registry") ERR_TRANSFER_FAILED)
    
    ;; Reset sale status
    (map-set artworks artwork-id (merge artwork {
      status: STATUS_SOLD,
      for-sale-price: none,
      current-owner: tx-sender,
      last-updated: u1
    }))
    
    (ok true)
  )
)

;; ===================================
;; READ-ONLY FUNCTIONS
;; ===================================

;; Get artwork information
(define-read-only (get-artwork (artwork-id uint))
  (map-get? artworks artwork-id)
)

;; Get artwork provenance
(define-read-only (get-artwork-provenance (artwork-id uint) (sequence uint))
  (map-get? provenance { artwork-id: artwork-id, sequence: sequence })
)

;; Get exhibition information
(define-read-only (get-exhibition (exhibition-id uint))
  (map-get? exhibitions exhibition-id)
)

;; Get artist portfolio
(define-read-only (get-artist-portfolio (artist principal))
  (map-get? artist-portfolios artist)
)

;; Check if artwork is in exhibition
(define-read-only (is-artwork-in-exhibition (exhibition-id uint) (artwork-id uint))
  (is-some (map-get? exhibition-artworks { exhibition-id: exhibition-id, artwork-id: artwork-id }))
)

;; Get authentication record
(define-read-only (get-authentication (artwork-id uint) (authenticator principal))
  (map-get? authentications { artwork-id: artwork-id, authenticator: authenticator })
)

;; Get registry statistics
(define-read-only (get-registry-stats)
  {
    total-artworks: (var-get total-artworks),
    total-exhibitions: (var-get total-exhibitions),
    next-artwork-id: (var-get next-artwork-id),
    next-exhibition-id: (var-get next-exhibition-id),
    registry-fee: (var-get registry-fee)
  }
)

;; ===================================
;; PRIVATE FUNCTIONS
;; ===================================

;; Update artist portfolio statistics
(define-private (update-artist-portfolio (artist principal) (artwork-id uint) (sale-amount uint))
  (let (
    (current-portfolio (default-to {
      total-artworks: u0,
      total-sales: u0,
      total-revenue: u0,
      average-price: u0,
      registered-since: u1,
      verified-artist: false
    } (map-get? artist-portfolios artist)))
  )
    (map-set artist-portfolios artist {
      total-artworks: (+ (get total-artworks current-portfolio) u1),
      total-sales: (if (> sale-amount u0) (+ (get total-sales current-portfolio) u1) (get total-sales current-portfolio)),
      total-revenue: (+ (get total-revenue current-portfolio) sale-amount),
      average-price: (if (> (get total-sales current-portfolio) u0)
                      (/ (+ (get total-revenue current-portfolio) sale-amount)
                         (+ (get total-sales current-portfolio) (if (> sale-amount u0) u1 u0)))
                      u0),
      registered-since: (get registered-since current-portfolio),
      verified-artist: (get verified-artist current-portfolio)
    })
    (ok true)
  )
)

;; Get next provenance sequence number
(define-private (get-next-provenance-sequence (artwork-id uint))
  ;; This would typically iterate through existing provenance records
  ;; For simplicity, we'll return a calculated sequence number
  u1
)
