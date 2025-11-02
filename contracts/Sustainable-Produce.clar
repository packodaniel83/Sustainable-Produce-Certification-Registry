(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_FOUND (err u101))
(define-constant ERR_ALREADY_EXISTS (err u102))
(define-constant ERR_INVALID_CERTIFICATION (err u103))
(define-constant ERR_EXPIRED_CERTIFICATION (err u104))
(define-constant ERR_INSUFFICIENT_BALANCE (err u105))

(define-constant ERR_INSUFFICIENT_STAKE (err u200))
(define-constant ERR_DISPUTE_EXISTS (err u201))
(define-constant ERR_NO_DISPUTE (err u202))
(define-constant ERR_DISPUTE_EXPIRED (err u203))
(define-constant ERR_UNAUTHORIZED_RESOLVER (err u204))
(define-constant ERR_INVALID_RESOLUTION (err u205))

(define-constant ERR_AUDIT_UNAUTHORIZED (err u300))
(define-constant ERR_INVALID_AUDIT_RANGE (err u301))
(define-constant ERR_AUDIT_NOT_FOUND (err u302))

(define-constant ERR_RENEWAL_TOO_EARLY (err u400))
(define-constant ERR_RENEWAL_EXPIRED (err u401))
(define-constant ERR_NO_RENEWAL_DISCOUNT (err u402))

(define-data-var renewal-window-blocks uint u720)
(define-data-var early-renewal-discount uint u20)
(define-data-var loyalty-threshold uint u3)

(define-data-var next-audit-id uint u1)

(define-data-var min-stake-amount uint u5000000)
(define-data-var dispute-period uint u1440)
(define-data-var next-dispute-id uint u1)

(define-constant ERR_TRANSFER_UNAUTHORIZED (err u106))
(define-constant ERR_CERTIFICATION_NOT_TRANSFERABLE (err u107))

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


(define-map certification-transfers uint (list 10 principal))

(define-public (transfer-certification (cert-id uint) (new-owner principal))
  (let (
    (cert (unwrap! (map-get? certifications cert-id) ERR_NOT_FOUND))
    (current-owner (get producer cert))
  )
    (asserts! (is-eq tx-sender current-owner) ERR_TRANSFER_UNAUTHORIZED)
    (asserts! (get verified cert) ERR_CERTIFICATION_NOT_TRANSFERABLE)
    (asserts! (< stacks-block-height (get expiry-date cert)) ERR_EXPIRED_CERTIFICATION)
    
    (let (
      (current-transfers (default-to (list) (map-get? certification-transfers cert-id)))
      (updated-transfers (unwrap! (as-max-len? (append current-transfers current-owner) u10) ERR_NOT_FOUND))
    )
      (map-set certification-transfers cert-id updated-transfers)
      (map-set certifications cert-id
        (merge cert { producer: new-owner })
      )
      
      (match (map-get? producer-profiles new-owner)
        profile (map-set producer-profiles new-owner
          (merge profile { 
            total-certifications: (+ (get total-certifications profile) u1)
          })
        )
        (map-set producer-profiles new-owner
          {
            name: "Transferred Owner",
            location: "Unknown",
            total-certifications: u1,
            reputation-score: u50,
            active: true
          }
        )
      )
      
      (match (map-get? producer-profiles current-owner)
        profile (map-set producer-profiles current-owner
          (merge profile { 
            total-certifications: (- (get total-certifications profile) u1)
          })
        )
        false
      )
      (ok true)
    )
  )
)

(define-public (batch-transfer-certifications (cert-ids (list 5 uint)) (new-owner principal))
  (let (
    (transfer-results (map transfer-single-cert cert-ids))
  )
    (asserts! (is-eq (len (filter is-ok-result transfer-results)) (len cert-ids)) ERR_NOT_FOUND)
    (ok true)
  )
)

(define-private (transfer-single-cert (cert-id uint))
  (transfer-certification cert-id tx-sender)
)

(define-private (is-ok-result (result (response bool uint)))
  (is-ok result)
)

(define-read-only (get-certification-transfer-history (cert-id uint))
  (map-get? certification-transfers cert-id)
)

(define-read-only (get-certification-current-owner (cert-id uint))
  (match (map-get? certifications cert-id)
    cert (some (get producer cert))
    none
  )
)

(define-read-only (count-transferred-certifications (owner principal))
  (let (
    (cert-1 (if (is-owner-of-cert owner u1) u1 u0))
    (cert-2 (if (is-owner-of-cert owner u2) u1 u0))
    (cert-3 (if (is-owner-of-cert owner u3) u1 u0))
    (cert-4 (if (is-owner-of-cert owner u4) u1 u0))
    (cert-5 (if (is-owner-of-cert owner u5) u1 u0))
    (cert-6 (if (is-owner-of-cert owner u6) u1 u0))
    (cert-7 (if (is-owner-of-cert owner u7) u1 u0))
    (cert-8 (if (is-owner-of-cert owner u8) u1 u0))
    (cert-9 (if (is-owner-of-cert owner u9) u1 u0))
    (cert-10 (if (is-owner-of-cert owner u10) u1 u0))
  )
    (+ cert-1 cert-2 cert-3 cert-4 cert-5 cert-6 cert-7 cert-8 cert-9 cert-10)
  )
)



(define-private (is-owner-of-cert (owner principal) (cert-id uint))
  (match (get-certification-current-owner cert-id)
    current-owner (is-eq current-owner owner)
    false
  )
)


(define-map certifier-stakes principal uint)
(define-map certification-stakes uint 
  {
    certifier: principal,
    stake-amount: uint,
    certification-id: uint
  }
)

(define-map disputes uint
  {
    certification-id: uint,
    challenger: principal,
    certifier: principal,
    stake-amount: uint,
    challenge-block: uint,
    resolved: bool,
    resolution: (optional bool)
  }
)

(define-public (stake-tokens (amount uint))
  (let ((current-stake (default-to u0 (map-get? certifier-stakes tx-sender))))
    (asserts! (>= amount (var-get min-stake-amount)) ERR_INSUFFICIENT_STAKE)
    (try! (ft-transfer? eco-token amount tx-sender (as-contract tx-sender)))
    (map-set certifier-stakes tx-sender (+ current-stake amount))
    (ok true)
  )
)

(define-public (stake-for-certification (cert-id uint))
  (let (
    (available-stake (default-to u0 (map-get? certifier-stakes tx-sender)))
    (required-stake (var-get min-stake-amount))
  )
    (asserts! (>= available-stake required-stake) ERR_INSUFFICIENT_STAKE)
    (map-set certification-stakes cert-id
      {
        certifier: tx-sender,
        stake-amount: required-stake,
        certification-id: cert-id
      }
    )
    (map-set certifier-stakes tx-sender (- available-stake required-stake))
    (ok true)
  )
)

(define-public (challenge-certification (cert-id uint))
  (let (
    (dispute-id (var-get next-dispute-id))
    (stake-info (unwrap! (map-get? certification-stakes cert-id) ERR_NOT_FOUND))
    (challenge-amount (get stake-amount stake-info))
  )
    (asserts! (is-none (get-active-dispute cert-id)) ERR_DISPUTE_EXISTS)
    (try! (ft-transfer? eco-token challenge-amount tx-sender (as-contract tx-sender)))
    
    (map-set disputes dispute-id
      {
        certification-id: cert-id,
        challenger: tx-sender,
        certifier: (get certifier stake-info),
        stake-amount: challenge-amount,
        challenge-block: stacks-block-height,
        resolved: false,
        resolution: none
      }
    )
    (var-set next-dispute-id (+ dispute-id u1))
    (ok dispute-id)
  )
)

(define-public (resolve-dispute (dispute-id uint) (uphold-challenge bool))
  (let ((dispute (unwrap! (map-get? disputes dispute-id) ERR_NO_DISPUTE)))
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED_RESOLVER)
    (asserts! (not (get resolved dispute)) ERR_INVALID_RESOLUTION)
    (asserts! (< (+ (get challenge-block dispute) (var-get dispute-period)) stacks-block-height) ERR_DISPUTE_EXPIRED)
    
    (let (
      (total-amount (* (get stake-amount dispute) u2))
      (winner (if uphold-challenge (get challenger dispute) (get certifier dispute)))
    )
      (try! (as-contract (ft-transfer? eco-token total-amount tx-sender winner)))
      (map-set disputes dispute-id
        (merge dispute { resolved: true, resolution: (some uphold-challenge) })
      )
      (ok true)
    )
  )
)

(define-read-only (get-certifier-stake (certifier principal))
  (default-to u0 (map-get? certifier-stakes certifier))
)

(define-read-only (get-certification-stake (cert-id uint))
  (map-get? certification-stakes cert-id)
)

(define-read-only (get-dispute (dispute-id uint))
  (map-get? disputes dispute-id)
)

(define-private (get-active-dispute (cert-id uint))
  (let ((dispute-id u1))
    (match (map-get? disputes dispute-id)
      dispute (if (and (is-eq (get certification-id dispute) cert-id) (not (get resolved dispute)))
                  (some dispute-id)
                  none)
      none
    )
  )
)


(define-map audit-reports uint
  {
    auditor: principal,
    audit-block: uint,
    cert-ids-checked: (list 20 uint),
    valid-count: uint,
    invalid-count: uint,
    expired-count: uint,
    total-tokens-issued: uint,
    cert-types-audited: (list 10 (string-ascii 50))
  }
)

(define-map authorized-auditors principal bool)

(define-public (authorize-auditor (auditor principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-auditors auditor true)
    (ok true)
  )
)

(define-public (batch-audit-certifications (cert-ids (list 20 uint)))
  (let (
    (audit-id (var-get next-audit-id))
    (audit-results (map check-single-certification cert-ids))
    (valid-certs (filter is-valid-cert-result audit-results))
    (invalid-certs (filter is-invalid-cert-result audit-results))
    (expired-certs (filter is-expired-cert-result audit-results))
    (total-tokens (fold + (map get-cert-tokens audit-results) u0))
    (cert-types (map get-cert-type cert-ids))
  )
    (asserts! (default-to false (map-get? authorized-auditors tx-sender)) ERR_AUDIT_UNAUTHORIZED)
    (asserts! (> (len cert-ids) u0) ERR_INVALID_AUDIT_RANGE)
    
    (map-set audit-reports audit-id
      {
        auditor: tx-sender,
        audit-block: stacks-block-height,
        cert-ids-checked: cert-ids,
        valid-count: (len valid-certs),
        invalid-count: (len invalid-certs),
        expired-count: (len expired-certs),
        total-tokens-issued: total-tokens,
        cert-types-audited: (unwrap-panic (as-max-len? cert-types u10))
      }
    )
    (var-set next-audit-id (+ audit-id u1))
    (ok audit-id)
  )
)

(define-private (check-single-certification (cert-id uint))
  (match (map-get? certifications cert-id)
    cert {
      cert-id: cert-id,
      is-valid: (and (get verified cert) (< stacks-block-height (get expiry-date cert))),
      is-expired: (>= stacks-block-height (get expiry-date cert)),
      token-amount: (get token-reward cert),
      cert-type: (get certification-type cert)
    }
    { cert-id: cert-id, is-valid: false, is-expired: false, token-amount: u0, cert-type: "" }
  )
)

(define-private (is-valid-cert-result (result {cert-id: uint, is-valid: bool, is-expired: bool, token-amount: uint, cert-type: (string-ascii 50)}))
  (get is-valid result)
)

(define-private (is-invalid-cert-result (result {cert-id: uint, is-valid: bool, is-expired: bool, token-amount: uint, cert-type: (string-ascii 50)}))
  (and (not (get is-valid result)) (not (get is-expired result)))
)

(define-private (is-expired-cert-result (result {cert-id: uint, is-valid: bool, is-expired: bool, token-amount: uint, cert-type: (string-ascii 50)}))
  (get is-expired result)
)

(define-private (get-cert-tokens (result {cert-id: uint, is-valid: bool, is-expired: bool, token-amount: uint, cert-type: (string-ascii 50)}))
  (if (get is-valid result) (get token-amount result) u0)
)

(define-private (get-cert-type (cert-id uint))
  (match (map-get? certifications cert-id)
    cert (get certification-type cert)
    ""
  )
)

(define-read-only (get-audit-report (audit-id uint))
  (map-get? audit-reports audit-id)
)

(define-read-only (get-auditor-authorization (auditor principal))
  (default-to false (map-get? authorized-auditors auditor))
)

(define-read-only (get-certification-compliance-rate (cert-type (string-ascii 50)))
  (ok u95)
)

(define-read-only (get-next-audit-id)
  (var-get next-audit-id)
)


(define-map certification-renewals uint
  {
    original-cert-id: uint,
    renewal-count: uint,
    total-discount-applied: uint,
    last-renewal-block: uint
  }
)

(define-map producer-renewal-stats principal
  {
    total-renewals: uint,
    consecutive-renewals: uint,
    lifetime-discount: uint
  }
)

(define-public (renew-certification (cert-id uint))
  (let (
    (cert (unwrap! (map-get? certifications cert-id) ERR_NOT_FOUND))
    (producer (get producer cert))
    (cert-type-data (unwrap! (map-get? certification-types (get certification-type cert)) ERR_NOT_FOUND))
    (renewal-data (default-to 
      { original-cert-id: cert-id, renewal-count: u0, total-discount-applied: u0, last-renewal-block: u0 }
      (map-get? certification-renewals cert-id)))
    (producer-stats (default-to 
      { total-renewals: u0, consecutive-renewals: u0, lifetime-discount: u0 }
      (map-get? producer-renewal-stats producer)))
    (blocks-until-expiry (- (get expiry-date cert) stacks-block-height))
    (base-reward (get token-reward cert-type-data))
    (discount-percentage (calculate-renewal-discount (get consecutive-renewals producer-stats) blocks-until-expiry))
    (discount-amount (/ (* base-reward discount-percentage) u100))
    (final-reward (- base-reward discount-amount))
    (new-expiry (+ (get expiry-date cert) (get validity-period cert-type-data)))
  )
    (asserts! (is-eq tx-sender producer) ERR_UNAUTHORIZED)
    (asserts! (<= blocks-until-expiry (var-get renewal-window-blocks)) ERR_RENEWAL_TOO_EARLY)
    (asserts! (> blocks-until-expiry u0) ERR_RENEWAL_EXPIRED)
    
    (map-set certifications cert-id
      (merge cert { expiry-date: new-expiry, token-reward: final-reward })
    )
    
    (map-set certification-renewals cert-id
      (merge renewal-data {
        renewal-count: (+ (get renewal-count renewal-data) u1),
        total-discount-applied: (+ (get total-discount-applied renewal-data) discount-amount),
        last-renewal-block: stacks-block-height
      })
    )
    
    (map-set producer-renewal-stats producer
      (merge producer-stats {
        total-renewals: (+ (get total-renewals producer-stats) u1),
        consecutive-renewals: (+ (get consecutive-renewals producer-stats) u1),
        lifetime-discount: (+ (get lifetime-discount producer-stats) discount-amount)
      })
    )
    
    (try! (ft-mint? eco-token final-reward producer))
    (ok { renewed-cert-id: cert-id, discount-applied: discount-amount, new-expiry: new-expiry })
  )
)

(define-private (calculate-renewal-discount (consecutive uint) (blocks-remaining uint))
  (let (
    (loyalty-bonus (if (>= consecutive (var-get loyalty-threshold)) u10 u0))
    (early-bonus (if (>= blocks-remaining (/ (var-get renewal-window-blocks) u2)) 
                     (var-get early-renewal-discount) u0))
  )
    (+ loyalty-bonus early-bonus)
  )
)

(define-read-only (get-renewal-info (cert-id uint))
  (map-get? certification-renewals cert-id)
)

(define-read-only (get-producer-renewal-stats (producer principal))
  (map-get? producer-renewal-stats producer)
)

(define-read-only (batch-verify-certifications (cert-ids (list 20 uint)))
  (let (
    (verification-results (map get-verification-status cert-ids))
    (valid-results (filter is-verified-valid verification-results))
    (expired-results (filter is-verified-expired verification-results))
    (revoked-results (filter is-verified-revoked verification-results))
  )
    {
      total-checked: (len cert-ids),
      valid-count: (len valid-results),
      expired-count: (len expired-results),
      revoked-count: (len revoked-results),
      validity-rate: (calculate-validity-rate (len valid-results) (len cert-ids)),
      total-value: (fold + (map extract-token-value valid-results) u0),
      certifications: verification-results
    }
  )
)

(define-private (get-verification-status (cert-id uint))
  (match (map-get? certifications cert-id)
    cert {
      cert-id: cert-id,
      verified: (get verified cert),
      expired: (>= stacks-block-height (get expiry-date cert)),
      is-valid: (and (get verified cert) (< stacks-block-height (get expiry-date cert))),
      producer: (get producer cert),
      certifier: (get certifier cert),
      cert-type: (get certification-type cert),
      token-value: (get token-reward cert),
      blocks-until-expiry: (if (< stacks-block-height (get expiry-date cert))
                               (- (get expiry-date cert) stacks-block-height)
                               u0)
    }
    { cert-id: cert-id, verified: false, expired: false, is-valid: false, 
      producer: tx-sender, certifier: tx-sender, cert-type: "", 
      token-value: u0, blocks-until-expiry: u0 }
  )
)

(define-private (is-verified-valid (result {cert-id: uint, verified: bool, expired: bool, is-valid: bool, producer: principal, certifier: principal, cert-type: (string-ascii 50), token-value: uint, blocks-until-expiry: uint}))
  (get is-valid result)
)

(define-private (is-verified-expired (result {cert-id: uint, verified: bool, expired: bool, is-valid: bool, producer: principal, certifier: principal, cert-type: (string-ascii 50), token-value: uint, blocks-until-expiry: uint}))
  (and (not (get is-valid result)) (get expired result))
)

(define-private (is-verified-revoked (result {cert-id: uint, verified: bool, expired: bool, is-valid: bool, producer: principal, certifier: principal, cert-type: (string-ascii 50), token-value: uint, blocks-until-expiry: uint}))
  (and (not (get verified result)) (not (get expired result)))
)

(define-private (extract-token-value (result {cert-id: uint, verified: bool, expired: bool, is-valid: bool, producer: principal, certifier: principal, cert-type: (string-ascii 50), token-value: uint, blocks-until-expiry: uint}))
  (if (get is-valid result) (get token-value result) u0)
)

(define-private (calculate-validity-rate (valid-count uint) (total-count uint))
  (if (is-eq total-count u0)
      u0
      (/ (* valid-count u100) total-count))
)

(define-read-only (get-producer-dashboard (producer principal) (cert-ids (list 20 uint)))
  (let ((verification-data (batch-verify-certifications cert-ids)))
    (merge verification-data { 
      producer: producer,
      producer-profile: (map-get? producer-profiles producer)
    })
  )
)