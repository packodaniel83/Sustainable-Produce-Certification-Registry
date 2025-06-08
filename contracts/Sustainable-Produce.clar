(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_CERTIFICATION (err u103))
(define-constant ERR_EXPIRED_CERTIFICATION (err u104))
(define-constant ERR_INSUFFICIENT_BALANCE (err u105))

(define-fungible-token eco-token)

(define-data-var token-name (string-ascii 32) "EcoCert Token")
(define-data-var token-symbol (string-ascii 10) "ECT")
(define-data-var token-decimals uint u6)

(define-map certifiers principal 
  {
    name: (string-ascii 50),
    active: bool,
    reputation-score: uint
  }
)

(define-map certifications uint
  {
    producer: principal,
    certifier: principal,
    product-name: (string-ascii 100),
    certification-type: (string-ascii 50),
    issue-date: uint,
    expiry-date: uint,
    verified: bool,
    token-reward: uint
  }
)

(define-map producer-profiles principal
  {
    name: (string-ascii 100),
    location: (string-ascii 100),
    total-certifications: uint,
    reputation-score: uint,
    active: bool
  }
)

(define-map certification-types (string-ascii 50)
  {
    name: (string-ascii 50),
    token-reward: uint,
    validity-period: uint,
    active: bool
  }
)

(define-data-var next-certification-id uint u1)
(define-data-var total-supply uint u0)

(define-read-only (get-name)
  (ok (var-get token-name))
)

(define-read-only (get-symbol)
  (ok (var-get token-symbol))
)

(define-read-only (get-decimals)
  (ok (var-get token-decimals))
)

(define-read-only (get-balance (who principal))
  (ok (ft-get-balance eco-token who))
)

(define-read-only (get-total-supply)
  (ok (ft-get-supply eco-token))
)

(define-public (transfer (amount uint) (from principal) (to principal) (memo (optional (buff 34))))
  (begin
    (asserts! (or (is-eq from tx-sender) (is-eq from CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    (ft-transfer? eco-token amount from to)
  )
)

(define-public (mint (recipient principal) (amount uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (ft-mint? eco-token amount recipient)
  )
)

(define-public (register-certifier (name (string-ascii 50)))
  (let ((certifier tx-sender))
    (asserts! (is-none (map-get? certifiers certifier)) ERR_ALREADY_EXISTS)
    (map-set certifiers certifier
      {
        name: name,
        active: true,
        reputation-score: u100
      }
    )
    (ok true)
  )
)

(define-public (register-producer (name (string-ascii 100)) (location (string-ascii 100)))
  (let ((producer tx-sender))
    (asserts! (is-none (map-get? producer-profiles producer)) ERR_ALREADY_EXISTS)
    (map-set producer-profiles producer
      {
        name: name,
        location: location,
        total-certifications: u0,
        reputation-score: u50,
        active: true
      }
    )
    (ok true)
  )
)

(define-public (add-certification-type (cert-type (string-ascii 50)) (reward uint) (validity-days uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (asserts! (is-none (map-get? certification-types cert-type)) ERR_ALREADY_EXISTS)
    (map-set certification-types cert-type
      {
        name: cert-type,
        token-reward: reward,
        validity-period: (* validity-days u144),
        active: true
      }
    )
    (ok true)
  )
)

(define-public (issue-certification 
  (producer principal) 
  (product-name (string-ascii 100)) 
  (cert-type (string-ascii 50)))
  (let (
    (certifier tx-sender)
    (cert-id (var-get next-certification-id))
    (cert-type-data (unwrap! (map-get? certification-types cert-type) ERR_NOT_FOUND))
    (current-block stacks-block-height)
    (expiry-block (+ current-block (get validity-period cert-type-data)))
  )
    (asserts! (is-some (map-get? certifiers certifier)) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? producer-profiles producer)) ERR_NOT_FOUND)
    (asserts! (get active cert-type-data) ERR_INVALID_CERTIFICATION)
    
    (map-set certifications cert-id
      {
        producer: producer,
        certifier: certifier,
        product-name: product-name,
        certification-type: cert-type,
        issue-date: current-block,
        expiry-date: expiry-block,
        verified: true,
        token-reward: (get token-reward cert-type-data)
      }
    )
    
    (var-set next-certification-id (+ cert-id u1))
    
    (match (map-get? producer-profiles producer)
      profile (map-set producer-profiles producer
        (merge profile { 
          total-certifications: (+ (get total-certifications profile) u1),
          reputation-score: (+ (get reputation-score profile) u10)
        })
      )
      false
    )
    
    (try! (ft-mint? eco-token (get token-reward cert-type-data) producer))
    (ok cert-id)
  )
)

(define-public (verify-certification (cert-id uint))
  (let ((cert (unwrap! (map-get? certifications cert-id) ERR_NOT_FOUND)))
    (asserts! (< stacks-block-height (get expiry-date cert)) ERR_EXPIRED_CERTIFICATION)
    (ok (get verified cert))
  )
)

(define-public (revoke-certification (cert-id uint))
  (let (
    (cert (unwrap! (map-get? certifications cert-id) ERR_NOT_FOUND))
    (certifier tx-sender)
  )
    (asserts! (is-eq certifier (get certifier cert)) ERR_UNAUTHORIZED)
    (map-set certifications cert-id
      (merge cert { verified: false })
    )
    (ok true)
  )
)

(define-public (update-certifier-reputation (certifier principal) (new-score uint))
  (let ((cert-data (unwrap! (map-get? certifiers certifier) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set certifiers certifier
      (merge cert-data { reputation-score: new-score })
    )
    (ok true)
  )
)

(define-public (deactivate-certifier (certifier principal))
  (let ((cert-data (unwrap! (map-get? certifiers certifier) ERR_NOT_FOUND)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set certifiers certifier
      (merge cert-data { active: false })
    )
    (ok true)
  )
)

(define-read-only (get-certification (cert-id uint))
  (map-get? certifications cert-id)
)

(define-read-only (get-certifier (certifier principal))
  (map-get? certifiers certifier)
)

(define-read-only (get-producer (producer principal))
  (map-get? producer-profiles producer)
)

(define-read-only (get-certification-type (cert-type (string-ascii 50)))
  (map-get? certification-types cert-type)
)

(define-read-only (is-certification-valid (cert-id uint))
  (match (map-get? certifications cert-id)
    cert (and 
      (get verified cert)
      (< stacks-block-height (get expiry-date cert))
    )
    false
  )
)

(define-read-only (get-producer-certifications-count (producer principal))
  (match (map-get? producer-profiles producer)
    profile (get total-certifications profile)
    u0
  )
)

(define-read-only (get-next-certification-id)
  (var-get next-certification-id)
)

(begin
  (try! (add-certification-type "ORGANIC" u1000000 u365))
  (try! (add-certification-type "FAIR_TRADE" u800000 u365))
  (try! (add-certification-type "SUSTAINABLE" u600000 u180))
  (try! (add-certification-type "LOCAL" u400000 u90))
)
