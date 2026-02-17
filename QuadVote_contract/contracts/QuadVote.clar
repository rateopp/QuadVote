;; title: QuadVote
;; version: 1.0.0
;; summary: Stake-based voting with vote escrow mechanics and quadratic voting
;; description:
;;   QuadVote implements a decentralized governance system where participants
;;   stake tokens into a vote escrow to earn voting power. Voting power scales
;;   with lock duration (vote escrow) and votes are counted quadratically,
;;   meaning the cost of n votes is n^2 voting-power units. This design
;;   discourages whale dominance and rewards long-term commitment.

;; ============================================================
;; traits
;; ============================================================

;; ============================================================
;; token definitions
;; ============================================================

;; Fungible token representing staked governance tokens (veQV)
(define-fungible-token veQV)

;; ============================================================
;; constants
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)

;; Error codes
(define-constant ERR-NOT-AUTHORIZED         (err u100))
(define-constant ERR-ALREADY-STAKED         (err u101))
(define-constant ERR-NO-STAKE               (err u102))
(define-constant ERR-LOCK-NOT-EXPIRED       (err u103))
(define-constant ERR-PROPOSAL-NOT-FOUND     (err u104))
(define-constant ERR-PROPOSAL-NOT-ACTIVE    (err u105))
(define-constant ERR-ALREADY-VOTED          (err u106))
(define-constant ERR-INSUFFICIENT-POWER     (err u107))
(define-constant ERR-INVALID-AMOUNT         (err u108))
(define-constant ERR-INVALID-DURATION       (err u109))
(define-constant ERR-PROPOSAL-STILL-ACTIVE  (err u110))
(define-constant ERR-INVALID-OPTION         (err u111))
(define-constant ERR-QUORUM-NOT-MET         (err u112))

;; Minimum stake amount (in micro-units)
(define-constant MIN-STAKE-AMOUNT u1000000)

;; Lock duration bounds (in blocks)
;; ~1 week at ~10 min/block = 1008 blocks
(define-constant MIN-LOCK-DURATION u1008)
;; ~4 years = 210240 blocks
(define-constant MAX-LOCK-DURATION u210240)

;; Max voting-power multiplier (4x for maximum lock)
(define-constant MAX-MULTIPLIER u4)

;; Proposal voting window (in blocks) - ~1 week
(define-constant VOTING-WINDOW u1008)

;; Quorum: minimum total quadratic votes (in voting-power units) for a
;; proposal to be considered valid
(define-constant QUORUM-THRESHOLD u100)

;; ============================================================
;; data vars
;; ============================================================

;; Incrementing proposal ID counter
(define-data-var proposal-count uint u0)

;; ============================================================
;; data maps
;; ============================================================

;; Stores each staker's escrow position
(define-map escrow
  { staker: principal }
  {
    amount:        uint,   ;; raw tokens locked
    lock-until:    uint,   ;; block height when tokens unlock
    voting-power:  uint    ;; veQV minted = amount * multiplier
  }
)

;; Proposal storage
(define-map proposals
  { proposal-id: uint }
  {
    proposer:       principal,
    title:          (string-ascii 80),
    description:    (string-ascii 256),
    start-block:    uint,
    end-block:      uint,
    executed:       bool,
    ;; quadratic vote tallies per option (0 = against, 1 = for, 2 = abstain)
    votes-for:      uint,
    votes-against:  uint,
    votes-abstain:  uint,
    total-power:    uint   ;; sum of all quadratic costs spent
  }
)

;; Tracks whether a staker has already voted on a given proposal, and
;; how many quadratic-vote units they spent per option
(define-map voter-receipts
  { proposal-id: uint, voter: principal }
  {
    votes-cast:  uint,   ;; number of votes (n); cost was n*n power
    option:      uint    ;; 0 against / 1 for / 2 abstain
  }
)

;; ============================================================
;; private functions
;; ============================================================

;; ------------------------------------
;; Integer square root (floor) via
;; Newton-Raphson iteration.
;; Used to derive the maximum vote count
;; a user can cast from their remaining power.
;; ------------------------------------
(define-private (isqrt (n uint))
  (if (is-eq n u0)
    u0
    (let
      (
        ;; initial estimate
        (x0 n)
        (x1 (/ (+ x0 (/ n x0)) u2))
        (x2 (/ (+ x1 (/ n x1)) u2))
        (x3 (/ (+ x2 (/ n x2)) u2))
        (x4 (/ (+ x3 (/ n x3)) u2))
        (x5 (/ (+ x4 (/ n x4)) u2))
        (x6 (/ (+ x5 (/ n x5)) u2))
        (x7 (/ (+ x6 (/ n x6)) u2))
        (x8 (/ (+ x7 (/ n x7)) u2))
        (x9 (/ (+ x8 (/ n x8)) u2))
        (x10 (/ (+ x9 (/ n x9)) u2))
        (x11 (/ (+ x10 (/ n x10)) u2))
        (x12 (/ (+ x11 (/ n x11)) u2))
        (x13 (/ (+ x12 (/ n x12)) u2))
        (x14 (/ (+ x13 (/ n x13)) u2))
        (x15 (/ (+ x14 (/ n x14)) u2))
        (x16 (/ (+ x15 (/ n x15)) u2))
        (x17 (/ (+ x16 (/ n x16)) u2))
        (x18 (/ (+ x17 (/ n x17)) u2))
        (x19 (/ (+ x18 (/ n x18)) u2))
        (x20 (/ (+ x19 (/ n x19)) u2))
      )
      ;; Return floor result: if x20^2 > n, step back one
      (if (> (* x20 x20) n)
        (- x20 u1)
        x20
      )
    )
  )
)

;; ------------------------------------
;; Compute voting-power multiplier based on lock duration.
;; Scales linearly from 1x (MIN-LOCK-DURATION) to MAX-MULTIPLIER
;; (MAX-LOCK-DURATION). Result expressed as multiplier * 100.
;; ------------------------------------
(define-private (compute-multiplier (lock-duration uint))
  (let
    (
      (clamped (if (< lock-duration MIN-LOCK-DURATION)
                 MIN-LOCK-DURATION
                 (if (> lock-duration MAX-LOCK-DURATION)
                   MAX-LOCK-DURATION
                   lock-duration)))
      (range    (- MAX-LOCK-DURATION MIN-LOCK-DURATION))
      (offset   (- clamped MIN-LOCK-DURATION))
      ;; multiplier * 100 for two decimal places of precision
      ;; multiplier_100 is in [100, 400]
      (multiplier-100 (+ u100
                         (/ (* (- MAX-MULTIPLIER u1) u100 offset)
                            range)))
    )
    multiplier-100
  )
)

;; ------------------------------------
;; Compute veQV (voting power) for a given stake and lock duration.
;; voting-power = amount * multiplier_100 / 100  (integer division)
;; ------------------------------------
(define-private (compute-voting-power (amount uint) (lock-duration uint))
  (let ((m100 (compute-multiplier lock-duration)))
    (/ (* amount m100) u100)
  )
)

;; ------------------------------------
;; Assert that a proposal ID is valid and active at the current block.
;; Returns the proposal map entry or an error.
;; ------------------------------------
(define-private (get-active-proposal (proposal-id uint))
  (match (map-get? proposals { proposal-id: proposal-id })
    proposal
      (if (and
            (>= stacks-block-height (get start-block proposal))
            (<= stacks-block-height (get end-block   proposal))
            (not (get executed proposal))
          )
        (ok proposal)
        ERR-PROPOSAL-NOT-ACTIVE
      )
    ERR-PROPOSAL-NOT-FOUND
  )
)

;; ============================================================
;; public functions
;; ============================================================

;; ------------------------------------
;; stake-tokens
;; Lock `amount` tokens for `lock-duration` blocks.
;; Mints veQV proportional to amount x time-multiplier.
;; A principal may only hold one active escrow at a time.
;; ------------------------------------
(define-public (stake-tokens (amount uint) (lock-duration uint))
  (let
    (
      (caller   tx-sender)
      (existing (map-get? escrow { staker: caller }))
    )
    ;; Validate inputs
    (asserts! (>= amount MIN-STAKE-AMOUNT)           ERR-INVALID-AMOUNT)
    (asserts! (>= lock-duration MIN-LOCK-DURATION)   ERR-INVALID-DURATION)
    (asserts! (<= lock-duration MAX-LOCK-DURATION)   ERR-INVALID-DURATION)
    ;; Only one active position allowed
    (asserts! (is-none existing)                     ERR-ALREADY-STAKED)

    (let
      (
        (vp        (compute-voting-power amount lock-duration))
        (unlock-at (+ stacks-block-height lock-duration))
      )
      ;; Transfer STX from caller to contract as collateral.
      ;; (In a production deployment, replace with a SIP-010 FT transfer.)
      (try! (stx-transfer? amount caller (as-contract tx-sender)))

      ;; Mint veQV to caller
      (try! (ft-mint? veQV vp caller))

      ;; Record escrow
      (map-set escrow
        { staker: caller }
        {
          amount:       amount,
          lock-until:   unlock-at,
          voting-power: vp
        }
      )
      (ok vp)
    )
  )
)

;; ------------------------------------
;; unstake-tokens
;; Withdraw tokens after the lock period has expired.
;; Burns the caller's veQV and returns the staked STX.
;; ------------------------------------
(define-public (unstake-tokens)
  (let
    (
      (caller tx-sender)
      (pos    (unwrap! (map-get? escrow { staker: caller }) ERR-NO-STAKE))
    )
    ;; Lock must be expired
    (asserts! (>= stacks-block-height (get lock-until pos)) ERR-LOCK-NOT-EXPIRED)

    (let
      (
        (amount (get amount       pos))
        (vp     (get voting-power pos))
      )
      ;; Burn remaining veQV (if any - could be partially spent via voting)
      (let ((current-vp (ft-get-balance veQV caller)))
        (if (> current-vp u0)
          (try! (ft-burn? veQV current-vp caller))
          true
        )
      )

      ;; Return STX
      (try! (as-contract (stx-transfer? amount tx-sender caller)))

      ;; Remove escrow record
      (map-delete escrow { staker: caller })
      (ok amount)
    )
  )
)

;; ------------------------------------
;; extend-lock
;; Extend the lock duration of an existing escrow position.
;; Recalculates voting power based on new total duration and
;; mints any additional veQV earned.
;; ------------------------------------
(define-public (extend-lock (additional-blocks uint))
  (let
    (
      (caller tx-sender)
      (pos    (unwrap! (map-get? escrow { staker: caller }) ERR-NO-STAKE))
    )
    (asserts! (> additional-blocks u0) ERR-INVALID-DURATION)

    (let
      (
        (new-unlock   (+ (get lock-until pos) additional-blocks))
        (new-duration (if (>= new-unlock stacks-block-height)
                        (- new-unlock stacks-block-height)
                        u0))
        (old-vp       (get voting-power pos))
        (new-vp       (compute-voting-power (get amount pos) new-duration))
      )
      (asserts! (<= new-duration MAX-LOCK-DURATION) ERR-INVALID-DURATION)

      ;; Mint additional veQV if power increased
      (if (> new-vp old-vp)
        (try! (ft-mint? veQV (- new-vp old-vp) caller))
        true
      )

      ;; Update escrow
      (map-set escrow
        { staker: caller }
        (merge pos {
          lock-until:   new-unlock,
          voting-power: new-vp
        })
      )
      (ok new-vp)
    )
  )
)

;; ------------------------------------
;; create-proposal
;; Any staker with a non-zero veQV balance may submit a proposal.
;; ------------------------------------
(define-public (create-proposal
                  (title       (string-ascii 80))
                  (description (string-ascii 256)))
  (let
    (
      (caller    tx-sender)
      (caller-vp (ft-get-balance veQV caller))
      (pid       (+ (var-get proposal-count) u1))
      (start     stacks-block-height)
      (end       (+ stacks-block-height VOTING-WINDOW))
    )
    ;; Only stakers with voting power may propose
    (asserts! (> caller-vp u0) ERR-NOT-AUTHORIZED)

    (map-set proposals
      { proposal-id: pid }
      {
        proposer:      caller,
        title:         title,
        description:   description,
        start-block:   start,
        end-block:     end,
        executed:      false,
        votes-for:     u0,
        votes-against: u0,
        votes-abstain: u0,
        total-power:   u0
      }
    )
    (var-set proposal-count pid)
    (ok pid)
  )
)

;; ------------------------------------
;; cast-vote
;; Cast `num-votes` quadratic votes on a proposal.
;; Cost = num-votes^2 in voting-power units, deducted from the
;; caller's veQV balance (burned).
;; option: 0 = against, 1 = for, 2 = abstain
;;
;; Quadratic voting: to cast n votes the voter must spend n^2 power.
;; This prevents any single actor from dominating with raw stake.
;; ------------------------------------
(define-public (cast-vote
                  (proposal-id uint)
                  (num-votes   uint)
                  (option      uint))
  (let
    (
      (caller    tx-sender)
      (proposal  (try! (get-active-proposal proposal-id)))
      (receipt   (map-get? voter-receipts { proposal-id: proposal-id, voter: caller }))
      (cost      (* num-votes num-votes))
      (caller-vp (ft-get-balance veQV caller))
    )
    ;; Validate
    (asserts! (is-none receipt)   ERR-ALREADY-VOTED)
    (asserts! (<= option u2)      ERR-INVALID-OPTION)
    (asserts! (> num-votes u0)    ERR-INVALID-AMOUNT)
    (asserts! (>= caller-vp cost) ERR-INSUFFICIENT-POWER)

    ;; Burn the quadratic cost from veQV balance
    (try! (ft-burn? veQV cost caller))

    ;; Record the receipt
    (map-set voter-receipts
      { proposal-id: proposal-id, voter: caller }
      { votes-cast: num-votes, option: option }
    )

    ;; Tally votes
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal {
        votes-for:     (if (is-eq option u1)
                         (+ (get votes-for proposal) num-votes)
                         (get votes-for proposal)),
        votes-against: (if (is-eq option u0)
                         (+ (get votes-against proposal) num-votes)
                         (get votes-against proposal)),
        votes-abstain: (if (is-eq option u2)
                         (+ (get votes-abstain proposal) num-votes)
                         (get votes-abstain proposal)),
        total-power:   (+ (get total-power proposal) cost)
      })
    )
    (ok cost)
  )
)

;; ------------------------------------
;; finalize-proposal
;; Mark a proposal as executed once its voting window has closed
;; and quorum was met. Can be called by anyone.
;; Returns (ok true) if the proposal passed (for > against),
;; (ok false) if it failed.
;; ------------------------------------
(define-public (finalize-proposal (proposal-id uint))
  (let
    (
      (proposal (unwrap! (map-get? proposals { proposal-id: proposal-id })
                         ERR-PROPOSAL-NOT-FOUND))
    )
    ;; Voting must have ended
    (asserts! (> stacks-block-height (get end-block proposal)) ERR-PROPOSAL-STILL-ACTIVE)
    ;; Not already executed
    (asserts! (not (get executed proposal))             ERR-PROPOSAL-NOT-ACTIVE)
    ;; Quorum check
    (asserts! (>= (get total-power proposal) QUORUM-THRESHOLD) ERR-QUORUM-NOT-MET)

    ;; Mark executed
    (map-set proposals
      { proposal-id: proposal-id }
      (merge proposal { executed: true })
    )

    (ok (> (get votes-for proposal) (get votes-against proposal)))
  )
)

;; ============================================================
;; read only functions
;; ============================================================

;; ------------------------------------
;; get-escrow
;; Return the escrow position for a given staker.
;; ------------------------------------
(define-read-only (get-escrow (staker principal))
  (map-get? escrow { staker: staker })
)

;; ------------------------------------
;; get-voting-power
;; Return the current veQV balance (usable voting power) of a principal.
;; ------------------------------------
(define-read-only (get-voting-power (user principal))
  (ft-get-balance veQV user)
)

;; ------------------------------------
;; get-proposal
;; Return full proposal data for a given ID.
;; ------------------------------------
(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals { proposal-id: proposal-id })
)

;; ------------------------------------
;; get-voter-receipt
;; Return the voting receipt for (proposal, voter).
;; ------------------------------------
(define-read-only (get-voter-receipt (proposal-id uint) (voter principal))
  (map-get? voter-receipts { proposal-id: proposal-id, voter: voter })
)

;; ------------------------------------
;; get-proposal-count
;; Return the total number of proposals created.
;; ------------------------------------
(define-read-only (get-proposal-count)
  (var-get proposal-count)
)

;; ------------------------------------
;; max-votes-for-power
;; Given an available voting-power amount, return the maximum number
;; of quadratic votes that can be cast (floor(sqrt(power))).
;; ------------------------------------
(define-read-only (max-votes-for-power (power uint))
  (isqrt power)
)

;; ------------------------------------
;; get-lock-info
;; Convenience function returning key lock metrics for a staker.
;; ------------------------------------
(define-read-only (get-lock-info (staker principal))
  (match (map-get? escrow { staker: staker })
    pos (some {
          amount:           (get amount       pos),
          lock-until:       (get lock-until   pos),
          voting-power:     (get voting-power pos),
          blocks-remaining: (if (>= (get lock-until pos) stacks-block-height)
                               (- (get lock-until pos) stacks-block-height)
                               u0)
        })
    none
  )
)
