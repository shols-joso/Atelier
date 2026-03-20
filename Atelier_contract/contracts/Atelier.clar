;; title: Atelier
;; version: 1.0.0
;; summary: Artwork authentication and provenance protocol
;; description: Exhibition history, restoration records, and ownership chain in one place.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED        (err u100))
(define-constant ERR-ARTWORK-NOT-FOUND     (err u101))
(define-constant ERR-ARTWORK-EXISTS        (err u102))
(define-constant ERR-NOT-OWNER             (err u103))
(define-constant ERR-INVALID-INPUT         (err u104))
(define-constant ERR-ALREADY-AUTHENTICATED (err u105))
(define-constant ERR-NOT-AUTHENTICATED     (err u106))
(define-constant ERR-TRANSFER-PENDING      (err u107))
(define-constant ERR-NO-PENDING-TRANSFER   (err u108))
(define-constant ERR-WRONG-RECIPIENT       (err u109))
(define-constant ERR-AUTHENTICATOR-EXISTS  (err u110))
(define-constant ERR-AUTHENTICATOR-UNKNOWN (err u111))
(define-constant ERR-ARTWORK-LOCKED        (err u112))

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var next-artwork-id     uint u1)
(define-data-var next-exhibition-id  uint u1)
(define-data-var next-restoration-id uint u1)
(define-data-var next-transfer-id    uint u1)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; Approved authenticators (art experts / institutions)
(define-map authenticators
  { authenticator: principal }
  {
    name:     (string-ascii 64),
    active:   bool,
    added-at: uint
  }
)

;; Core artwork record
(define-map artworks
  { artwork-id: uint }
  {
    title:           (string-ascii 64),
    artist:          (string-ascii 64),
    year-created:    uint,
    medium:          (string-ascii 64),
    dimensions:      (string-ascii 64),
    description:     (string-ascii 256),
    metadata-uri:    (string-ascii 256),
    creator:         principal,
    current-owner:   principal,
    authenticated:   bool,
    locked:          bool,
    registered-at:   uint,
    total-transfers: uint
  }
)

;; Authentication certificates
(define-map authentications
  { artwork-id: uint }
  {
    authenticator:    principal,
    method:           (string-ascii 64),
    certificate-uri:  (string-ascii 256),
    notes:            (string-ascii 256),
    authenticated-at: uint
  }
)

;; Ownership history entries
(define-map ownership-history
  { transfer-id: uint }
  {
    artwork-id:     uint,
    from-owner:     principal,
    to-owner:       principal,
    sale-price:     uint,
    notes:          (string-ascii 256),
    transferred-at: uint
  }
)

;; Per-artwork transfer-index -> transfer-id
(define-map artwork-transfer-index
  { artwork-id: uint, index: uint }
  { transfer-id: uint }
)

;; Pending two-step ownership transfers
(define-map pending-transfers
  { artwork-id: uint }
  {
    transfer-id:    uint,
    from-owner:     principal,
    proposed-owner: principal,
    sale-price:     uint,
    notes:          (string-ascii 256),
    proposed-at:    uint
  }
)

;; Exhibition records
(define-map exhibitions
  { exhibition-id: uint }
  {
    artwork-id:  uint,
    venue:       (string-ascii 128),
    location:    (string-ascii 128),
    curator:     (string-ascii 64),
    start-block: uint,
    end-block:   uint,
    notes:       (string-ascii 256),
    recorded-by: principal,
    recorded-at: uint
  }
)

;; Per-artwork exhibition index
(define-map artwork-exhibition-index
  { artwork-id: uint, index: uint }
  { exhibition-id: uint }
)

(define-map artwork-exhibition-count
  { artwork-id: uint }
  { count: uint }
)

;; Restoration records
(define-map restorations
  { restoration-id: uint }
  {
    artwork-id:     uint,
    restorer:       (string-ascii 64),
    institution:    (string-ascii 128),
    work-performed: (string-ascii 256),
    start-block:    uint,
    end-block:      uint,
    report-uri:     (string-ascii 256),
    recorded-by:    principal,
    recorded-at:    uint
  }
)

;; Per-artwork restoration index
(define-map artwork-restoration-index
  { artwork-id: uint, index: uint }
  { restoration-id: uint }
)

(define-map artwork-restoration-count
  { artwork-id: uint }
  { count: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-contract-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-authenticator (who principal))
  (match (map-get? authenticators { authenticator: who })
    entry (get active entry)
    false
  )
)

(define-private (is-artwork-owner (artwork-id uint) (who principal))
  (match (map-get? artworks { artwork-id: artwork-id })
    artwork (is-eq (get current-owner artwork) who)
    false
  )
)

;; ============================================================
;; AUTHENTICATOR MANAGEMENT  (contract owner only)
;; ============================================================

(define-public (add-authenticator (authenticator principal) (name (string-ascii 64)))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> (len name) u0) ERR-INVALID-INPUT)
    (asserts! (is-none (map-get? authenticators { authenticator: authenticator }))
              ERR-AUTHENTICATOR-EXISTS)
    (map-set authenticators
      { authenticator: authenticator }
      { name: name, active: true, added-at: stacks-block-height }
    )
    (ok authenticator)
  )
)

(define-public (deactivate-authenticator (authenticator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? authenticators { authenticator: authenticator })
      entry
      (begin
        (map-set authenticators
          { authenticator: authenticator }
          (merge entry { active: false })
        )
        (ok authenticator)
      )
      ERR-AUTHENTICATOR-UNKNOWN
    )
  )
)

(define-public (reactivate-authenticator (authenticator principal))
  (begin
    (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
    (match (map-get? authenticators { authenticator: authenticator })
      entry
      (begin
        (map-set authenticators
          { authenticator: authenticator }
          (merge entry { active: true })
        )
        (ok authenticator)
      )
      ERR-AUTHENTICATOR-UNKNOWN
    )
  )
)

;; ============================================================
;; ARTWORK REGISTRATION
;; ============================================================

(define-public (register-artwork
    (title        (string-ascii 64))
    (artist       (string-ascii 64))
    (year-created uint)
    (medium       (string-ascii 64))
    (dimensions   (string-ascii 64))
    (description  (string-ascii 256))
    (metadata-uri (string-ascii 256))
  )
  (let ((artwork-id (var-get next-artwork-id)))
    (asserts! (> (len title)  u0) ERR-INVALID-INPUT)
    (asserts! (> (len artist) u0) ERR-INVALID-INPUT)
    (asserts! (> year-created u0) ERR-INVALID-INPUT)
    (map-set artworks
      { artwork-id: artwork-id }
      {
        title:           title,
        artist:          artist,
        year-created:    year-created,
        medium:          medium,
        dimensions:      dimensions,
        description:     description,
        metadata-uri:    metadata-uri,
        creator:         tx-sender,
        current-owner:   tx-sender,
        authenticated:   false,
        locked:          false,
        registered-at:   stacks-block-height,
        total-transfers: u0
      }
    )
    ;; Genesis ownership-history entry
    (let ((transfer-id (var-get next-transfer-id)))
      (map-set ownership-history
        { transfer-id: transfer-id }
        {
          artwork-id:     artwork-id,
          from-owner:     tx-sender,
          to-owner:       tx-sender,
          sale-price:     u0,
          notes:          "initial registration",
          transferred-at: stacks-block-height
        }
      )
      (map-set artwork-transfer-index
        { artwork-id: artwork-id, index: u0 }
        { transfer-id: transfer-id }
      )
      (var-set next-transfer-id (+ transfer-id u1))
    )
    (var-set next-artwork-id (+ artwork-id u1))
    (ok artwork-id)
  )
)

;; Update off-chain metadata URI (owner only, not locked)
(define-public (update-metadata-uri (artwork-id uint) (new-uri (string-ascii 256)))
  (let ((artwork (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND)))
    (asserts! (is-eq (get current-owner artwork) tx-sender) ERR-NOT-OWNER)
    (asserts! (not (get locked artwork)) ERR-ARTWORK-LOCKED)
    (asserts! (> (len new-uri) u0) ERR-INVALID-INPUT)
    (map-set artworks { artwork-id: artwork-id }
      (merge artwork { metadata-uri: new-uri })
    )
    (ok artwork-id)
  )
)

;; ============================================================
;; AUTHENTICATION
;; ============================================================

(define-public (authenticate-artwork
    (artwork-id      uint)
    (method          (string-ascii 64))
    (certificate-uri (string-ascii 256))
    (notes           (string-ascii 256))
  )
  (let ((artwork (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND)))
    (asserts! (is-authenticator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (not (get authenticated artwork)) ERR-ALREADY-AUTHENTICATED)
    (asserts! (> (len method) u0) ERR-INVALID-INPUT)
    (map-set authentications
      { artwork-id: artwork-id }
      {
        authenticator:    tx-sender,
        method:           method,
        certificate-uri:  certificate-uri,
        notes:            notes,
        authenticated-at: stacks-block-height
      }
    )
    (map-set artworks { artwork-id: artwork-id }
      (merge artwork { authenticated: true })
    )
    (ok artwork-id)
  )
)

;; Re-authenticate / update certificate (any active authenticator)
(define-public (update-authentication
    (artwork-id      uint)
    (method          (string-ascii 64))
    (certificate-uri (string-ascii 256))
    (notes           (string-ascii 256))
  )
  (let ((artwork (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND)))
    (asserts! (is-authenticator tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (get authenticated artwork) ERR-NOT-AUTHENTICATED)
    (asserts! (> (len method) u0) ERR-INVALID-INPUT)
    (map-set authentications
      { artwork-id: artwork-id }
      {
        authenticator:    tx-sender,
        method:           method,
        certificate-uri:  certificate-uri,
        notes:            notes,
        authenticated-at: stacks-block-height
      }
    )
    (ok artwork-id)
  )
)

;; ============================================================
;; OWNERSHIP TRANSFER  (two-step: propose -> accept)
;; ============================================================

;; Step 1: current owner proposes a transfer and locks the artwork
(define-public (propose-transfer
    (artwork-id uint)
    (new-owner  principal)
    (sale-price uint)
    (notes      (string-ascii 256))
  )
  (let ((artwork (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND)))
    (asserts! (is-eq (get current-owner artwork) tx-sender) ERR-NOT-OWNER)
    (asserts! (not (get locked artwork)) ERR-ARTWORK-LOCKED)
    (asserts! (not (is-eq new-owner tx-sender)) ERR-INVALID-INPUT)
    (let ((transfer-id (var-get next-transfer-id)))
      (map-set pending-transfers
        { artwork-id: artwork-id }
        {
          transfer-id:    transfer-id,
          from-owner:     tx-sender,
          proposed-owner: new-owner,
          sale-price:     sale-price,
          notes:          notes,
          proposed-at:    stacks-block-height
        }
      )
      (map-set artworks { artwork-id: artwork-id }
        (merge artwork { locked: true })
      )
      (var-set next-transfer-id (+ transfer-id u1))
      (ok transfer-id)
    )
  )
)

;; Step 2: proposed recipient accepts, completing the transfer
(define-public (accept-transfer (artwork-id uint))
  (let
    (
      (artwork (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND))
      (pending (unwrap! (map-get? pending-transfers { artwork-id: artwork-id }) ERR-NO-PENDING-TRANSFER))
    )
    (asserts! (is-eq tx-sender (get proposed-owner pending)) ERR-WRONG-RECIPIENT)
    (let
      (
        (new-total   (+ (get total-transfers artwork) u1))
        (transfer-id (get transfer-id pending))
      )
      (map-set ownership-history
        { transfer-id: transfer-id }
        {
          artwork-id:     artwork-id,
          from-owner:     (get from-owner pending),
          to-owner:       tx-sender,
          sale-price:     (get sale-price pending),
          notes:          (get notes pending),
          transferred-at: stacks-block-height
        }
      )
      (map-set artwork-transfer-index
        { artwork-id: artwork-id, index: new-total }
        { transfer-id: transfer-id }
      )
      (map-set artworks { artwork-id: artwork-id }
        (merge artwork
          {
            current-owner:   tx-sender,
            locked:          false,
            total-transfers: new-total
          }
        )
      )
      (map-delete pending-transfers { artwork-id: artwork-id })
      (ok transfer-id)
    )
  )
)

;; Either party may cancel a pending transfer
(define-public (cancel-transfer (artwork-id uint))
  (let
    (
      (artwork (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND))
      (pending (unwrap! (map-get? pending-transfers { artwork-id: artwork-id }) ERR-NO-PENDING-TRANSFER))
    )
    (asserts!
      (or
        (is-eq tx-sender (get from-owner pending))
        (is-eq tx-sender (get proposed-owner pending))
      )
      ERR-NOT-AUTHORIZED
    )
    (map-set artworks { artwork-id: artwork-id }
      (merge artwork { locked: false })
    )
    (map-delete pending-transfers { artwork-id: artwork-id })
    (ok artwork-id)
  )
)

;; ============================================================
;; EXHIBITION RECORDS
;; ============================================================

;; Owner, active authenticator, or contract owner may log exhibitions
(define-public (record-exhibition
    (artwork-id  uint)
    (venue       (string-ascii 128))
    (location    (string-ascii 128))
    (curator     (string-ascii 64))
    (start-block uint)
    (end-block   uint)
    (notes       (string-ascii 256))
  )
  (let
    (
      (artwork    (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND))
      (ex-id      (var-get next-exhibition-id))
      (ex-count   (get count (default-to { count: u0 }
                    (map-get? artwork-exhibition-count { artwork-id: artwork-id }))))
    )
    (asserts!
      (or
        (is-eq tx-sender (get current-owner artwork))
        (is-authenticator tx-sender)
        (is-contract-owner)
      )
      ERR-NOT-AUTHORIZED
    )
    (asserts! (> (len venue) u0) ERR-INVALID-INPUT)
    (asserts! (> start-block u0) ERR-INVALID-INPUT)
    (map-set exhibitions
      { exhibition-id: ex-id }
      {
        artwork-id:  artwork-id,
        venue:       venue,
        location:    location,
        curator:     curator,
        start-block: start-block,
        end-block:   end-block,
        notes:       notes,
        recorded-by: tx-sender,
        recorded-at: stacks-block-height
      }
    )
    (map-set artwork-exhibition-index
      { artwork-id: artwork-id, index: ex-count }
      { exhibition-id: ex-id }
    )
    (map-set artwork-exhibition-count
      { artwork-id: artwork-id }
      { count: (+ ex-count u1) }
    )
    (var-set next-exhibition-id (+ ex-id u1))
    (ok ex-id)
  )
)

;; ============================================================
;; RESTORATION RECORDS
;; ============================================================

;; Owner, active authenticator, or contract owner may log restorations
(define-public (record-restoration
    (artwork-id     uint)
    (restorer       (string-ascii 64))
    (institution    (string-ascii 128))
    (work-performed (string-ascii 256))
    (start-block    uint)
    (end-block      uint)
    (report-uri     (string-ascii 256))
  )
  (let
    (
      (artwork     (unwrap! (map-get? artworks { artwork-id: artwork-id }) ERR-ARTWORK-NOT-FOUND))
      (rest-id     (var-get next-restoration-id))
      (rest-count  (get count (default-to { count: u0 }
                    (map-get? artwork-restoration-count { artwork-id: artwork-id }))))
    )
    (asserts!
      (or
        (is-eq tx-sender (get current-owner artwork))
        (is-authenticator tx-sender)
        (is-contract-owner)
      )
      ERR-NOT-AUTHORIZED
    )
    (asserts! (> (len restorer)       u0) ERR-INVALID-INPUT)
    (asserts! (> (len work-performed) u0) ERR-INVALID-INPUT)
    (asserts! (> start-block u0) ERR-INVALID-INPUT)
    (map-set restorations
      { restoration-id: rest-id }
      {
        artwork-id:     artwork-id,
        restorer:       restorer,
        institution:    institution,
        work-performed: work-performed,
        start-block:    start-block,
        end-block:      end-block,
        report-uri:     report-uri,
        recorded-by:    tx-sender,
        recorded-at:    stacks-block-height
      }
    )
    (map-set artwork-restoration-index
      { artwork-id: artwork-id, index: rest-count }
      { restoration-id: rest-id }
    )
    (map-set artwork-restoration-count
      { artwork-id: artwork-id }
      { count: (+ rest-count u1) }
    )
    (var-set next-restoration-id (+ rest-id u1))
    (ok rest-id)
  )
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-artwork (artwork-id uint))
  (map-get? artworks { artwork-id: artwork-id })
)

(define-read-only (get-authentication (artwork-id uint))
  (map-get? authentications { artwork-id: artwork-id })
)

(define-read-only (get-pending-transfer (artwork-id uint))
  (map-get? pending-transfers { artwork-id: artwork-id })
)

(define-read-only (get-authenticator-info (authenticator principal))
  (map-get? authenticators { authenticator: authenticator })
)

(define-read-only (get-exhibition (exhibition-id uint))
  (map-get? exhibitions { exhibition-id: exhibition-id })
)

(define-read-only (get-restoration (restoration-id uint))
  (map-get? restorations { restoration-id: restoration-id })
)

(define-read-only (get-transfer-record (transfer-id uint))
  (map-get? ownership-history { transfer-id: transfer-id })
)

(define-read-only (get-exhibition-count (artwork-id uint))
  (get count (default-to { count: u0 }
    (map-get? artwork-exhibition-count { artwork-id: artwork-id })))
)

(define-read-only (get-restoration-count (artwork-id uint))
  (get count (default-to { count: u0 }
    (map-get? artwork-restoration-count { artwork-id: artwork-id })))
)

;; Paginated lookup: exhibition at a given index for an artwork
(define-read-only (get-exhibition-at-index (artwork-id uint) (index uint))
  (match (map-get? artwork-exhibition-index { artwork-id: artwork-id, index: index })
    entry (map-get? exhibitions { exhibition-id: (get exhibition-id entry) })
    none
  )
)

;; Paginated lookup: restoration at a given index for an artwork
(define-read-only (get-restoration-at-index (artwork-id uint) (index uint))
  (match (map-get? artwork-restoration-index { artwork-id: artwork-id, index: index })
    entry (map-get? restorations { restoration-id: (get restoration-id entry) })
    none
  )
)

;; Paginated lookup: ownership-history entry at a given index for an artwork
(define-read-only (get-transfer-at-index (artwork-id uint) (index uint))
  (match (map-get? artwork-transfer-index { artwork-id: artwork-id, index: index })
    entry (map-get? ownership-history { transfer-id: (get transfer-id entry) })
    none
  )
)

(define-read-only (get-total-artworks)
  (- (var-get next-artwork-id) u1)
)

(define-read-only (get-total-exhibitions)
  (- (var-get next-exhibition-id) u1)
)

(define-read-only (get-total-restorations)
  (- (var-get next-restoration-id) u1)
)

(define-read-only (get-total-transfers)
  (- (var-get next-transfer-id) u1)
)

(define-read-only (is-active-authenticator (who principal))
  (is-authenticator who)
)

;; Full provenance summary for a single artwork
(define-read-only (get-provenance-summary (artwork-id uint))
  (match (map-get? artworks { artwork-id: artwork-id })
    artwork
    (some {
      artwork:           artwork,
      authentication:    (map-get? authentications { artwork-id: artwork-id }),
      pending-transfer:  (map-get? pending-transfers { artwork-id: artwork-id }),
      exhibition-count:  (get-exhibition-count artwork-id),
      restoration-count: (get-restoration-count artwork-id),
      transfer-count:    (+ (get total-transfers artwork) u1)
    })
    none
  )
)
