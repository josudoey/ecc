/-!
# Scalar Multiplication, ECDH, and ECDSA Sign / Verify / Recover Proofs

Formalizes and proves the cryptographic correctness of:
- `PublicKey.prototype.mul` (`secp256k1/public-key.js`)
- `PrivateKey.prototype.ecdhSecret` (`secp256k1/private-key.js`)
- `PrivateKey.prototype.sign` (`secp256k1/private-key.js`)
- `PublicKey.prototype.verify` (`secp256k1/public-key.js`)
- `PublicKey.recover` (`secp256k1/public-key.js`)

Operational definitions (`doubleAndAddLoop`, `mul256`, `ecdsaSignS`, `ecdsaVerifyPoint`,
`ecdsaRecoverPoint`) require only basic arithmetic / `Zero` / `Add` / `SMul` operations so
`Secp256k1.Executable` executes the exact verified algorithms without code duplication.
-/

namespace Secp256k1

open Lean.Grind

/-!
## 1. Operational Definitions (Shared by Proofs & Executable)
-/

/-- Recursive model of the LSB-first double-and-add loop for `bits` iterations. -/
def doubleAndAddLoop {G : Type} [Add G] : Nat → Nat → G → G → G
  | 0, _, _, acc => acc
  | bits + 1, k, now, acc =>
    let acc' := if k % 2 == 1 then acc + now else acc
    let now' := now + now
    doubleAndAddLoop bits (k / 2) now' acc'

/-- 256-bit scalar multiplication matching `PublicKey.prototype.mul`. -/
def mul256 {G : Type} [Zero G] [Add G] (P : G) (k : Nat) : G :=
  doubleAndAddLoop 256 k P 0

/--
ECDSA Signing (`PrivateKey.prototype.sign` in `secp256k1/private-key.js`):
  `s = (r * e + z) / k`
-/
def ecdsaSignS {S : Type} [Add S] [Mul S] [Div S] (e z k r : S) : S :=
  (r * e + z) / k

/--
ECDSA Verification point (`PublicKey.prototype.verify` in `secp256k1/public-key.js`):
  `u = z / s`, `v = r / s`, returns `u • G + v • P`.
-/
def ecdsaVerifyPoint {S G : Type} [Div S] [Add G] [SMul S G] (base P : G) (z r s : S) : G :=
  let u := z / s
  let v := r / s
  (u • base) + (v • P)

/--
ECDSA Public Key Recovery (`PublicKey.recover` in `secp256k1/public-key.js`):
  `P_rec = (s / r) • R + (-z / r) • G`.
-/
def ecdsaRecoverPoint {S G : Type} [Neg S] [Div S] [Add G] [SMul S G]
    (base R : G) (z r s : S) : G :=
  ((s / r) • R) + (((-z) / r) • base)

/-!
## 2. Group Law & Double-and-Add / ECDH Proofs
-/

/-- Additive abelian group representing the elliptic curve group `(E(F_p), +, O)`. -/
class CurveGroup (G : Type) extends Zero G, Add G, Neg G where
  add_assoc : ∀ a b c : G, (a + b) + c = a + (b + c)
  add_comm : ∀ a b : G, a + b = b + a
  zero_add : ∀ a : G, 0 + a = a
  add_neg_cancel : ∀ a : G, a + (-a) = 0

namespace CurveGroup

variable {G : Type} [CurveGroup G]

theorem add_zero (a : G) : a + 0 = a := by
  rw [add_comm, zero_add]

/-- Mathematical scalar multiplication `n · P` by a natural number `n`. -/
def smul : Nat → G → G
  | 0, _ => 0
  | n + 1, P => P + smul n P

theorem smul_zero (P : G) : smul 0 P = 0 := rfl

theorem smul_one (P : G) : smul 1 P = P := by
  simp [smul, add_zero]

theorem smul_add_nat (m n : Nat) (P : G) :
    smul (m + n) P = smul m P + smul n P := by
  induction m with
  | zero =>
    simp [smul, zero_add]
  | succ k ih =>
    calc smul (k + 1 + n) P
        = smul (k + n + 1) P := by rw [Nat.succ_add]
      _ = P + smul (k + n) P := rfl
      _ = P + (smul k P + smul n P) := by rw [ih]
      _ = (P + smul k P) + smul n P := by rw [add_assoc]
      _ = smul (k + 1) P + smul n P := rfl

theorem smul_two (P : G) : smul 2 P = P + P := by
  simp [smul, add_zero]

theorem smul_mul_nat (m n : Nat) (P : G) :
    smul (m * n) P = smul m (smul n P) := by
  induction m with
  | zero =>
    simp [smul]
  | succ k ih =>
    calc smul ((k + 1) * n) P
        = smul (k * n + n) P := by rw [Nat.succ_mul]
      _ = smul (n + k * n) P := by rw [Nat.add_comm]
      _ = smul n P + smul (k * n) P := smul_add_nat n (k * n) P
      _ = smul n P + smul k (smul n P) := by rw [ih]
      _ = smul (k + 1) (smul n P) := rfl

/-- Loop invariant for `doubleAndAddLoop`: for any `k < 2^bits`, it computes `acc + k · now`. -/
theorem doubleAndAddLoop_correct (bits : Nat) :
    ∀ (k : Nat) (now acc : G), k < 2 ^ bits →
      doubleAndAddLoop bits k now acc = acc + smul k now := by
  induction bits with
  | zero =>
    intro k now acc hk
    have hk0 : k = 0 := by omega
    subst hk0
    simp [doubleAndAddLoop, smul, add_zero]
  | succ b ih =>
    intro k now acc hk
    have hk_half : k / 2 < 2 ^ b := by
      have hpow : 2 ^ (b + 1) = 2 * 2 ^ b := by
        rw [Nat.pow_succ, Nat.mul_comm]
      omega
    simp only [doubleAndAddLoop]
    rw [ih (k / 2) (now + now) _ hk_half]
    have h_double : smul (k / 2) (now + now) = smul (2 * (k / 2)) now := by
      rw [← smul_two now, ← smul_mul_nat (k / 2) 2 now, Nat.mul_comm]
    rw [h_double]
    by_cases hodd : k % 2 = 1
    · have hbeq : (k % 2 == 1) = true := by simp [hodd]
      rw [hbeq]
      simp only [↓reduceIte]
      have hk_eq : k = 1 + 2 * (k / 2) := by omega
      calc (acc + now) + smul (2 * (k / 2)) now
          = acc + (now + smul (2 * (k / 2)) now) := add_assoc acc now _
        _ = acc + (smul 1 now + smul (2 * (k / 2)) now) := by rw [smul_one]
        _ = acc + smul (1 + 2 * (k / 2)) now := by rw [← smul_add_nat]
        _ = acc + smul k now := by rw [← hk_eq]
    · have hbeq : (k % 2 == 1) = false := by
        have : k % 2 = 0 := by omega
        simp [this]
      rw [hbeq]
      simp only [Bool.false_eq_true, ↓reduceIte]
      have hk_eq : k = 2 * (k / 2) := by omega
      rw [← hk_eq]

/--
Theorem: `mul256 P k` (the exact 256-bit double-and-add loop in `PublicKey.prototype.mul`)
equals the mathematical scalar multiplication `smul k P` for all 256-bit scalars `k < 2^256`.
-/
theorem mul256_eq_smul (P : G) (k : Nat) (hk : k < 2 ^ 256) :
    mul256 P k = smul k P := by
  unfold mul256
  rw [doubleAndAddLoop_correct 256 k P 0 hk, zero_add]

/--
ECDH Shared Secret Correctness (`PrivateKey.prototype.ecdhSecret`):
Alice (`a`) and Bob (`b`) derive the exact same shared curve point `a · (b · G) = b · (a · G)`.
-/
theorem ecdh_shared_secret_eq (base : G) (a b : Nat) (ha : a < 2 ^ 256) (hb : b < 2 ^ 256) :
    let pubA := mul256 base a
    let pubB := mul256 base b
    mul256 pubB a = mul256 pubA b := by
  simp only
  rw [mul256_eq_smul _ a ha, mul256_eq_smul _ b hb,
      mul256_eq_smul _ a ha, mul256_eq_smul _ b hb]
  rw [← smul_mul_nat, ← smul_mul_nat, Nat.mul_comm]

end CurveGroup

/-!
## 3. ECDSA Sign, Verify, and Public Key Recovery Proofs
-/

/-- Scalar field `S` (representing `F_N`) acting on the curve group `G`. -/
class ScalarModule (S : Type) (G : Type) [Field S] [CurveGroup G] extends SMul S G where
  smul_one : ∀ P : G, (1 : S) • P = P
  smul_add : ∀ (a b : S) (P : G), (a + b) • P = (a • P) + (b • P)
  smul_mul : ∀ (a b : S) (P : G), (a * b) • P = a • (b • P)

section ECDSA

variable {S G : Type} [Field S] [CurveGroup G] [ScalarModule S G]

open ScalarModule

/--
Main ECDSA Sign/Verify Correctness Theorem:
If `P = e • G` is the public key, `R = k • G` is the nonce point (`k ≠ 0`),
and `s = (r * e + z) / k` is the signature (`s ≠ 0`), then the verification point
`u • G + v • P` equals `R = k • G` (and therefore its x-coordinate mod `N` equals `r`).
-/
theorem ecdsa_sign_verify_correct
    (base : G) (e z k r : S)
    (hk : k ≠ 0)
    (hs : ecdsaSignS e z k r ≠ 0) :
    let P := e • base
    let R := k • base
    let s := ecdsaSignS e z k r
    ecdsaVerifyPoint base P z r s = R := by
  simp only [ecdsaVerifyPoint, ecdsaSignS] at hs ⊢
  rw [← smul_mul, ← smul_add]
  have h_scalar : z / ((r * e + z) / k) + (r / ((r * e + z) / k)) * e = k := by
    grind
  rw [h_scalar]

/--
Main ECDSA Public Key Recovery Correctness Theorem:
Given the nonce point `R = k • G` (reconstructed from `r` and `recoveryParam`),
`PublicKey.recover` computes `(s / r) • R + (-z / r) • G`, which is guaranteed
to equal the signer's exact public key `P = e • G`.
-/
theorem ecdsa_recover_correct
    (base : G) (e z k r : S)
    (hk : k ≠ 0) (hr : r ≠ 0) :
    let P := e • base
    let R := k • base
    let s := ecdsaSignS e z k r
    ecdsaRecoverPoint base R z r s = P := by
  simp only [ecdsaRecoverPoint, ecdsaSignS]
  rw [← smul_mul, ← smul_add]
  have h_scalar : (((r * e + z) / k) / r) * k + (-z) / r = e := by
    grind
  rw [h_scalar]

end ECDSA

end Secp256k1
