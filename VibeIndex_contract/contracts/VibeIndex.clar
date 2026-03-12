;; VibeIndex - Synthetic Asset Contract for Social Sentiment Index Tracking
;; Tracks a synthetic index based on aggregated social sentiment scores
;; Users can mint/burn synthetic VIBE tokens pegged to the sentiment index value

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-INVALID-AMOUNT         (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE   (err u102))
(define-constant ERR-INSUFFICIENT-COLLATERAL (err u103))
(define-constant ERR-INVALID-PRICE          (err u104))
(define-constant ERR-PRICE-STALE            (err u105))
(define-constant ERR-POSITION-NOT-FOUND     (err u106))
(define-constant ERR-BELOW-MIN-COLLATERAL   (err u107))
(define-constant ERR-ORACLE-NOT-AUTHORIZED  (err u108))
(define-constant ERR-ALREADY-ORACLE         (err u109))
(define-constant ERR-NOT-ORACLE             (err u110))
(define-constant ERR-INDEX-PAUSED           (err u111))
(define-constant ERR-LIQUIDATION-NOT-VALID  (err u112))
(define-constant ERR-ZERO-PRICE             (err u113))
(define-constant ERR-OVERFLOW               (err u114))

;; Collateral ratio: 150% (represented as 150 out of 100)
(define-constant MIN-COLLATERAL-RATIO u150)

;; Liquidation threshold: 120%
(define-constant LIQUIDATION-RATIO u120)

;; Liquidation bonus: 10%
(define-constant LIQUIDATION-BONUS u10)

;; Price precision: 6 decimal places (1000000 = 1.0)
(define-constant PRICE-PRECISION u1000000)

;; Max price staleness: ~1 hour worth of blocks (~144 blocks at 25s each)
(define-constant MAX-PRICE-AGE u144)

;; Fee rate: 0.3% (3 out of 1000)
(define-constant FEE-NUMERATOR u3)
(define-constant FEE-DENOMINATOR u1000)

;; Sentiment score bounds (0-100 scale, stored as 0-100000000 for precision)
(define-constant MIN-SENTIMENT-SCORE u0)
(define-constant MAX-SENTIMENT-SCORE u100000000)

;; ============================================================
;; DATA VARS
;; ============================================================

;; Total supply of synthetic VIBE tokens (6 decimal precision)
(define-data-var total-supply uint u0)

;; Current sentiment index price in microstx per VIBE (6 decimal precision)
(define-data-var index-price uint u1000000)

;; Block height of the last price update
(define-data-var last-price-update uint u0)

;; Aggregate sentiment score (0 to 100000000)
(define-data-var sentiment-score uint u50000000)

;; Accumulated protocol fees in microstx
(define-data-var protocol-fees uint u0)

;; Paused flag - when true, minting and burning are halted
(define-data-var is-paused bool false)

;; Total collateral locked in the protocol (microstx)
(define-data-var total-collateral uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

;; VIBE token balances per user
(define-map balances
  { owner: principal }
  { amount: uint }
)

;; Minting positions: each user can hold one collateralized position
(define-map positions
  { owner: principal }
  {
    collateral: uint,   ;; microstx locked
    minted: uint,       ;; VIBE tokens minted
    open-block: uint    ;; block height when position was opened
  }
)

;; Authorized oracle accounts
(define-map oracles
  { oracle: principal }
  { active: bool }
)

;; Sentiment data feed from oracles
(define-map oracle-feeds
  { oracle: principal }
  {
    score: uint,        ;; sentiment score 0 - 100000000
    price: uint,        ;; index price in microstx
    submitted-at: uint  ;; block height of submission
  }
)

;; Allowances for transferFrom
(define-map allowances
  { owner: principal, spender: principal }
  { amount: uint }
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-oracle (who principal))
  (default-to false (get active (map-get? oracles { oracle: who })))
)

(define-private (get-balance (who principal))
  (default-to u0 (get amount (map-get? balances { owner: who })))
)

(define-private (set-balance (who principal) (amount uint))
  (map-set balances { owner: who } { amount: amount })
)

;; Compute the collateral ratio of a position (returns ratio * 100)
;; collateral-ratio = (collateral / (minted * price / PRICE-PRECISION)) * 100
(define-private (compute-collateral-ratio (collateral uint) (minted uint) (price uint))
  (if (or (is-eq minted u0) (is-eq price u0))
    u0
    (/ (* collateral PRICE-PRECISION u100) (* minted price))
  )
)

;; Calculate the minting fee on a given microstx amount
(define-private (calc-fee (amount uint))
  (/ (* amount FEE-NUMERATOR) FEE-DENOMINATOR)
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-total-supply)
  (var-get total-supply)
)

(define-read-only (get-index-price)
  (var-get index-price)
)

(define-read-only (get-sentiment-score)
  (var-get sentiment-score)
)

(define-read-only (get-last-price-update)
  (var-get last-price-update)
)

(define-read-only (is-price-fresh)
  (< (- stacks-block-height (var-get last-price-update)) MAX-PRICE-AGE)
)

(define-read-only (get-token-balance (who principal))
  (get-balance who)
)

(define-read-only (get-position (who principal))
  (map-get? positions { owner: who })
)

(define-read-only (get-allowance (owner principal) (spender principal))
  (default-to u0 (get amount (map-get? allowances { owner: owner, spender: spender })))
)

(define-read-only (get-protocol-fees)
  (var-get protocol-fees)
)

(define-read-only (get-total-collateral)
  (var-get total-collateral)
)

(define-read-only (get-paused)
  (var-get is-paused)
)

(define-read-only (get-position-health (who principal))
  (match (map-get? positions { owner: who })
    pos (let (
          (ratio (compute-collateral-ratio
                   (get collateral pos)
                   (get minted pos)
                   (var-get index-price)))
        )
        (ok {
          collateral: (get collateral pos),
          minted: (get minted pos),
          collateral-ratio: ratio,
          is-healthy: (>= ratio MIN-COLLATERAL-RATIO),
          is-liquidatable: (and (> (get minted pos) u0) (< ratio LIQUIDATION-RATIO))
        }))
    ERR-POSITION-NOT-FOUND
  )
)

(define-read-only (get-oracle-feed (oracle principal))
  (map-get? oracle-feeds { oracle: oracle })
)

(define-read-only (is-authorized-oracle (who principal))
  (is-oracle who)
)

;; How many VIBE tokens can be minted with a given collateral amount
(define-read-only (max-mintable (collateral-amount uint))
  (let (
    (price (var-get index-price))
    (net-collateral (- collateral-amount (calc-fee collateral-amount)))
  )
  (if (is-eq price u0)
    u0
    ;; max-mintable = (net-collateral * PRICE-PRECISION * 100) / (price * MIN-COLLATERAL-RATIO)
    (/ (* net-collateral PRICE-PRECISION u100) (* price MIN-COLLATERAL-RATIO))
  ))
)

;; ============================================================
;; ORACLE MANAGEMENT
;; ============================================================

(define-public (add-oracle (oracle principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (not (is-oracle oracle)) ERR-ALREADY-ORACLE)
    (map-set oracles { oracle: oracle } { active: true })
    (ok true)
  )
)

(define-public (remove-oracle (oracle principal))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (is-oracle oracle) ERR-NOT-ORACLE)
    (map-set oracles { oracle: oracle } { active: false })
    (ok true)
  )
)

;; ============================================================
;; PRICE / SENTIMENT FEED
;; ============================================================

;; Submit a sentiment score and index price update from an authorized oracle.
;; score: 0 to 100000000 (representing 0.00 to 100.00)
;; price: microstx per 1 VIBE token (6 decimal precision, e.g., 2500000 = 2.5 STX)
(define-public (submit-feed (score uint) (price uint))
  (begin
    (asserts! (is-oracle tx-sender) ERR-ORACLE-NOT-AUTHORIZED)
    (asserts! (>= score MIN-SENTIMENT-SCORE) ERR-INVALID-PRICE)
    (asserts! (<= score MAX-SENTIMENT-SCORE) ERR-INVALID-PRICE)
    (asserts! (> price u0) ERR-ZERO-PRICE)

    ;; Store this oracle's feed
    (map-set oracle-feeds
      { oracle: tx-sender }
      {
        score: score,
        price: price,
        submitted-at: stacks-block-height
      }
    )

    ;; Update the global index price and sentiment score.
    ;; In production this would aggregate multiple oracle feeds;
    ;; here we use the latest submission directly.
    (var-set index-price price)
    (var-set sentiment-score score)
    (var-set last-price-update stacks-block-height)

    (print {
      event: "feed-submitted",
      oracle: tx-sender,
      score: score,
      price: price,
      block: stacks-block-height
    })
    (ok true)
  )
)

;; ============================================================
;; MINTING (open / increase a collateralized position)
;; ============================================================

;; Mint VIBE tokens by locking STX as collateral.
;; collateral-ustx: amount of microstx to lock (sent via STX transfer)
;; vibe-amount: number of VIBE micro-tokens to mint
(define-public (mint (collateral-ustx uint) (vibe-amount uint))
  (let (
    (price (var-get index-price))
    (fee (calc-fee collateral-ustx))
    (net-collateral (- collateral-ustx fee))
    (required-collateral (/ (* vibe-amount price MIN-COLLATERAL-RATIO)
                            (* PRICE-PRECISION u100)))
    (existing-pos (map-get? positions { owner: tx-sender }))
  )
  (asserts! (not (var-get is-paused)) ERR-INDEX-PAUSED)
  (asserts! (> collateral-ustx u0) ERR-INVALID-AMOUNT)
  (asserts! (> vibe-amount u0) ERR-INVALID-AMOUNT)
  (asserts! (> price u0) ERR-ZERO-PRICE)
  (asserts! (is-price-fresh) ERR-PRICE-STALE)

  ;; Net collateral must cover required amount at MIN-COLLATERAL-RATIO
  (asserts! (>= net-collateral required-collateral) ERR-BELOW-MIN-COLLATERAL)

  ;; Transfer STX from user to contract
  (try! (stx-transfer? collateral-ustx tx-sender (as-contract tx-sender)))

  ;; Accumulate protocol fee
  (var-set protocol-fees (+ (var-get protocol-fees) fee))

  ;; Update or create position
  (match existing-pos
    pos (map-set positions
          { owner: tx-sender }
          {
            collateral: (+ (get collateral pos) net-collateral),
            minted: (+ (get minted pos) vibe-amount),
            open-block: (get open-block pos)
          })
    (map-set positions
      { owner: tx-sender }
      {
        collateral: net-collateral,
        minted: vibe-amount,
        open-block: stacks-block-height
      })
  )

  ;; Mint tokens to user
  (set-balance tx-sender (+ (get-balance tx-sender) vibe-amount))
  (var-set total-supply (+ (var-get total-supply) vibe-amount))
  (var-set total-collateral (+ (var-get total-collateral) net-collateral))

  (print {
    event: "mint",
    user: tx-sender,
    collateral: net-collateral,
    fee: fee,
    vibe-minted: vibe-amount,
    price: price,
    block: stacks-block-height
  })
  (ok { minted: vibe-amount, collateral-locked: net-collateral, fee: fee })
  )
)

;; ============================================================
;; BURNING (reduce / close a collateralized position)
;; ============================================================

;; Burn VIBE tokens to reclaim STX collateral proportionally.
;; vibe-amount: number of VIBE micro-tokens to burn
(define-public (burn (vibe-amount uint))
  (let (
    (pos (unwrap! (map-get? positions { owner: tx-sender }) ERR-POSITION-NOT-FOUND))
    (minted (get minted pos))
    (collateral (get collateral pos))
    ;; Proportional collateral to release
    (collateral-to-release (/ (* collateral vibe-amount) minted))
    (fee (calc-fee collateral-to-release))
    (net-release (- collateral-to-release fee))
    (new-minted (- minted vibe-amount))
    (new-collateral (- collateral collateral-to-release))
  )
  (asserts! (not (var-get is-paused)) ERR-INDEX-PAUSED)
  (asserts! (> vibe-amount u0) ERR-INVALID-AMOUNT)
  (asserts! (<= vibe-amount minted) ERR-INSUFFICIENT-BALANCE)
  (asserts! (>= (get-balance tx-sender) vibe-amount) ERR-INSUFFICIENT-BALANCE)

  ;; If partial burn, check remaining position stays healthy
  (if (> new-minted u0)
    (asserts!
      (>= (compute-collateral-ratio new-collateral new-minted (var-get index-price))
          MIN-COLLATERAL-RATIO)
      ERR-BELOW-MIN-COLLATERAL)
    true
  )

  ;; Burn tokens
  (set-balance tx-sender (- (get-balance tx-sender) vibe-amount))
  (var-set total-supply (- (var-get total-supply) vibe-amount))
  (var-set total-collateral (- (var-get total-collateral) collateral-to-release))
  (var-set protocol-fees (+ (var-get protocol-fees) fee))

  ;; Update or delete position
  (if (is-eq new-minted u0)
    (map-delete positions { owner: tx-sender })
    (map-set positions
      { owner: tx-sender }
      {
        collateral: new-collateral,
        minted: new-minted,
        open-block: (get open-block pos)
      })
  )

  ;; Return STX to user (minus fee)
  (try! (as-contract (stx-transfer? net-release tx-sender tx-sender)))

  (print {
    event: "burn",
    user: tx-sender,
    vibe-burned: vibe-amount,
    collateral-released: net-release,
    fee: fee,
    block: stacks-block-height
  })
  (ok { burned: vibe-amount, collateral-released: net-release, fee: fee })
  )
)

;; ============================================================
;; COLLATERAL MANAGEMENT
;; ============================================================

;; Add extra collateral to an existing position to improve health ratio
(define-public (add-collateral (extra-ustx uint))
  (let (
    (pos (unwrap! (map-get? positions { owner: tx-sender }) ERR-POSITION-NOT-FOUND))
  )
  (asserts! (> extra-ustx u0) ERR-INVALID-AMOUNT)
  (try! (stx-transfer? extra-ustx tx-sender (as-contract tx-sender)))
  (map-set positions
    { owner: tx-sender }
    {
      collateral: (+ (get collateral pos) extra-ustx),
      minted: (get minted pos),
      open-block: (get open-block pos)
    }
  )
  (var-set total-collateral (+ (var-get total-collateral) extra-ustx))
  (print {
    event: "collateral-added",
    user: tx-sender,
    amount: extra-ustx,
    block: stacks-block-height
  })
  (ok true)
  )
)

;; Withdraw excess collateral from a position (keeping above MIN-COLLATERAL-RATIO)
(define-public (withdraw-collateral (amount-ustx uint))
  (let (
    (pos (unwrap! (map-get? positions { owner: tx-sender }) ERR-POSITION-NOT-FOUND))
    (new-collateral (- (get collateral pos) amount-ustx))
  )
  (asserts! (> amount-ustx u0) ERR-INVALID-AMOUNT)
  (asserts! (>= (get collateral pos) amount-ustx) ERR-INSUFFICIENT-COLLATERAL)
  ;; Ensure remaining collateral is still healthy
  (asserts!
    (>= (compute-collateral-ratio new-collateral (get minted pos) (var-get index-price))
        MIN-COLLATERAL-RATIO)
    ERR-BELOW-MIN-COLLATERAL)

  (map-set positions
    { owner: tx-sender }
    {
      collateral: new-collateral,
      minted: (get minted pos),
      open-block: (get open-block pos)
    }
  )
  (var-set total-collateral (- (var-get total-collateral) amount-ustx))
  (try! (as-contract (stx-transfer? amount-ustx tx-sender tx-sender)))

  (print {
    event: "collateral-withdrawn",
    user: tx-sender,
    amount: amount-ustx,
    block: stacks-block-height
  })
  (ok true)
  )
)

;; ============================================================
;; LIQUIDATION
;; ============================================================

;; Liquidate an undercollateralized position.
;; The liquidator provides VIBE tokens equal to the full minted amount
;; and receives the collateral plus a liquidation bonus.
(define-public (liquidate (target principal))
  (let (
    (pos (unwrap! (map-get? positions { owner: target }) ERR-POSITION-NOT-FOUND))
    (minted (get minted pos))
    (collateral (get collateral pos))
    (ratio (compute-collateral-ratio collateral minted (var-get index-price)))
    ;; Bonus paid to liquidator out of the seized collateral
    (bonus (/ (* collateral LIQUIDATION-BONUS) u100))
    (liquidator-reward (+ collateral bonus))
    (actual-reward (if (> liquidator-reward collateral) collateral liquidator-reward))
  )
  (asserts! (not (var-get is-paused)) ERR-INDEX-PAUSED)
  (asserts! (> minted u0) ERR-LIQUIDATION-NOT-VALID)
  (asserts! (< ratio LIQUIDATION-RATIO) ERR-LIQUIDATION-NOT-VALID)
  (asserts! (is-price-fresh) ERR-PRICE-STALE)
  (asserts! (>= (get-balance tx-sender) minted) ERR-INSUFFICIENT-BALANCE)
  (asserts! (not (is-eq tx-sender target)) ERR-LIQUIDATION-NOT-VALID)

  ;; Burn liquidator's VIBE tokens
  (set-balance tx-sender (- (get-balance tx-sender) minted))
  (var-set total-supply (- (var-get total-supply) minted))

  ;; Remove the liquidated position
  (map-delete positions { owner: target })
  (var-set total-collateral (- (var-get total-collateral) collateral))

  ;; Pay liquidator the collateral (capped to what is available)
  (try! (as-contract (stx-transfer? actual-reward tx-sender tx-sender)))

  (print {
    event: "liquidation",
    liquidator: tx-sender,
    target: target,
    minted-burned: minted,
    collateral-seized: collateral,
    reward: actual-reward,
    price: (var-get index-price),
    block: stacks-block-height
  })
  (ok {
    burned: minted,
    collateral-seized: collateral,
    reward: actual-reward,
    old-ratio: ratio
  })
  )
)

;; ============================================================
;; TOKEN TRANSFERS (SIP-010 inspired)
;; ============================================================

;; Transfer VIBE tokens from sender to recipient
(define-public (transfer (amount uint) (sender principal) (recipient principal))
  (begin
    (asserts! (is-eq tx-sender sender) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (>= (get-balance sender) amount) ERR-INSUFFICIENT-BALANCE)
    (asserts! (not (is-eq sender recipient)) ERR-INVALID-AMOUNT)

    (set-balance sender (- (get-balance sender) amount))
    (set-balance recipient (+ (get-balance recipient) amount))

    (print {
      event: "transfer",
      sender: sender,
      recipient: recipient,
      amount: amount,
      block: stacks-block-height
    })
    (ok true)
  )
)

;; Approve a spender to transfer on behalf of the caller
(define-public (approve (spender principal) (amount uint))
  (begin
    (asserts! (not (is-eq tx-sender spender)) ERR-INVALID-AMOUNT)
    (map-set allowances
      { owner: tx-sender, spender: spender }
      { amount: amount }
    )
    (print {
      event: "approve",
      owner: tx-sender,
      spender: spender,
      amount: amount
    })
    (ok true)
  )
)

;; Transfer tokens on behalf of owner using an allowance
(define-public (transfer-from (amount uint) (owner principal) (recipient principal))
  (let (
    (allowed (get-allowance owner tx-sender))
  )
  (asserts! (>= allowed amount) ERR-NOT-AUTHORIZED)
  (asserts! (> amount u0) ERR-INVALID-AMOUNT)
  (asserts! (>= (get-balance owner) amount) ERR-INSUFFICIENT-BALANCE)
  (asserts! (not (is-eq owner recipient)) ERR-INVALID-AMOUNT)

  (map-set allowances
    { owner: owner, spender: tx-sender }
    { amount: (- allowed amount) }
  )
  (set-balance owner (- (get-balance owner) amount))
  (set-balance recipient (+ (get-balance recipient) amount))

  (print {
    event: "transfer-from",
    owner: owner,
    spender: tx-sender,
    recipient: recipient,
    amount: amount
  })
  (ok true)
  )
)

;; ============================================================
;; ADMIN FUNCTIONS
;; ============================================================

;; Pause or unpause minting and burning
(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (var-set is-paused paused)
    (print { event: "pause-state-changed", paused: paused, block: stacks-block-height })
    (ok true)
  )
)

;; Withdraw accumulated protocol fees to the contract owner
(define-public (withdraw-fees)
  (let (
    (fees (var-get protocol-fees))
  )
  (asserts! (is-owner) ERR-NOT-AUTHORIZED)
  (asserts! (> fees u0) ERR-INVALID-AMOUNT)
  (var-set protocol-fees u0)
  (try! (as-contract (stx-transfer? fees tx-sender CONTRACT-OWNER)))
  (print { event: "fees-withdrawn", amount: fees, recipient: CONTRACT-OWNER })
  (ok fees)
  )
)

;; Emergency: force-update the index price (owner only, for circuit-breaker scenarios)
(define-public (emergency-set-price (price uint))
  (begin
    (asserts! (is-owner) ERR-NOT-AUTHORIZED)
    (asserts! (> price u0) ERR-ZERO-PRICE)
    (var-set index-price price)
    (var-set last-price-update stacks-block-height)
    (print {
      event: "emergency-price-set",
      price: price,
      block: stacks-block-height
    })
    (ok true)
  )
)

;; ============================================================
;; CONTRACT INITIALIZATION
;; ============================================================

;; Register the deployer as the first oracle and set an initial price
(begin
  (map-set oracles { oracle: CONTRACT-OWNER } { active: true })
  (var-set index-price u1000000)
  (var-set sentiment-score u50000000)
  (var-set last-price-update stacks-block-height)
)
