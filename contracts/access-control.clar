;; Access Control Contract
;; Manages data access permissions and privacy

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u500))
(define-constant ERR-INVALID-INPUT (err u501))
(define-constant ERR-ACCESS-DENIED (err u502))
(define-constant ERR-PERMISSION-EXISTS (err u503))

;; Data Variables
(define-data-var default-access-duration uint u4380) ;; ~30 days in blocks

;; Data Maps
(define-map access-permissions
  { user: principal, accessor: principal }
  {
    granted: bool,
    purpose: (string-ascii 100),
    expiry-block: uint,
    granted-block: uint,
    access-level: uint ;; 1=basic, 2=detailed, 3=full
  }
)

(define-map access-requests
  { user: principal, accessor: principal }
  {
    purpose: (string-ascii 100),
    requested-level: uint,
    request-block: uint,
    status: (string-ascii 20) ;; "pending", "approved", "denied"
  }
)

(define-map user-privacy-settings
  { user: principal }
  {
    default-access-level: uint,
    auto-approve-lenders: bool,
    require-purpose: bool,
    max-access-duration: uint
  }
)

;; Public Functions

;; Request access to user data
(define-public (request-access (user principal) (purpose (string-ascii 100)) (requested-level uint))
  (let ((accessor tx-sender))
    (asserts! (not (is-eq user accessor)) ERR-INVALID-INPUT)
    (asserts! (> (len purpose) u0) ERR-INVALID-INPUT)
    (asserts! (<= requested-level u3) ERR-INVALID-INPUT)
    (asserts! (>= requested-level u1) ERR-INVALID-INPUT)

    (map-set access-requests
      { user: user, accessor: accessor }
      {
        purpose: purpose,
        requested-level: requested-level,
        request-block: block-height,
        status: "pending"
      }
    )

    (ok true)
  )
)

;; Grant access permission
(define-public (grant-access (accessor principal) (access-level uint) (duration uint))
  (let ((user tx-sender))
    (asserts! (not (is-eq user accessor)) ERR-INVALID-INPUT)
    (asserts! (<= access-level u3) ERR-INVALID-INPUT)
    (asserts! (>= access-level u1) ERR-INVALID-INPUT)
    (asserts! (> duration u0) ERR-INVALID-INPUT)
    (asserts! (<= duration u8760) ERR-INVALID-INPUT) ;; Max ~60 days

    ;; Check if there's a pending request
    (match (map-get? access-requests { user: user, accessor: accessor })
      request-data
        (map-set access-requests
          { user: user, accessor: accessor }
          (merge request-data { status: "approved" })
        )
      true ;; No pending request, direct grant
    )

    (map-set access-permissions
      { user: user, accessor: accessor }
      {
        granted: true,
        purpose: "Direct grant",
        expiry-block: (+ block-height duration),
        granted-block: block-height,
        access-level: access-level
      }
    )

    (ok true)
  )
)

;; Revoke access permission
(define-public (revoke-access (accessor principal))
  (let ((user tx-sender))
    (asserts! (is-some (map-get? access-permissions { user: user, accessor: accessor })) ERR-INVALID-INPUT)

    (map-delete access-permissions { user: user, accessor: accessor })

    ;; Update request status if exists
    (match (map-get? access-requests { user: user, accessor: accessor })
      request-data
        (map-set access-requests
          { user: user, accessor: accessor }
          (merge request-data { status: "denied" })
        )
      true
    )

    (ok true)
  )
)

;; Set privacy settings
(define-public (set-privacy-settings (default-level uint) (auto-approve bool) (require-purpose bool) (max-duration uint))
  (let ((user tx-sender))
    (asserts! (<= default-level u3) ERR-INVALID-INPUT)
    (asserts! (>= default-level u1) ERR-INVALID-INPUT)
    (asserts! (<= max-duration u8760) ERR-INVALID-INPUT)

    (map-set user-privacy-settings
      { user: user }
      {
        default-access-level: default-level,
        auto-approve-lenders: auto-approve,
        require-purpose: require-purpose,
        max-access-duration: max-duration
      }
    )

    (ok true)
  )
)

;; Read-only Functions

;; Check access permission
(define-read-only (has-access (user principal) (accessor principal))
  (match (map-get? access-permissions { user: user, accessor: accessor })
    permission-data
      (and
        (get granted permission-data)
        (> (get expiry-block permission-data) block-height)
      )
    false
  )
)

;; Get access permission details
(define-read-only (get-access-permission (user principal) (accessor principal))
  (map-get? access-permissions { user: user, accessor: accessor })
)

;; Get access request details
(define-read-only (get-access-request (user principal) (accessor principal))
  (map-get? access-requests { user: user, accessor: accessor })
)

;; Get user privacy settings
(define-read-only (get-privacy-settings (user principal))
  (map-get? user-privacy-settings { user: user })
)

;; Check access level
(define-read-only (get-access-level (user principal) (accessor principal))
  (match (map-get? access-permissions { user: user, accessor: accessor })
    permission-data
      (if (and
            (get granted permission-data)
            (> (get expiry-block permission-data) block-height)
          )
        (some (get access-level permission-data))
        none
      )
    none
  )
)

;; Validate access for specific operation
(define-read-only (validate-access (user principal) (accessor principal) (required-level uint))
  (match (get-access-level user accessor)
    access-level (>= access-level required-level)
    false
  )
)

;; Admin Functions

;; Set default access duration
(define-public (set-default-duration (duration uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-NOT-AUTHORIZED)
    (asserts! (<= duration u8760) ERR-INVALID-INPUT)
    (var-set default-access-duration duration)
    (ok duration)
  )
)

;; Get default access duration
(define-read-only (get-default-duration)
  (var-get default-access-duration)
)
