/-!
# secp256k1 Concrete Parameters & Generator Verification

Corresponds to constants in:
- `secp256k1/public-key.js` (`k256`, `N`, `gX`, `gY`, `toSec`, `from`)
- `secp256k1/private-key.js` (`N`, `G`)
-/

namespace Secp256k1

/-- Field prime `p = 2^256 - 2^32 - 977` (corresponds to `BN.red('k256')`). -/
def p : Nat := 0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2f

/-- Group order `N` of the generator `G`. -/
def N : Nat := 0xfffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141

/-- Generator x-coordinate `gX` in `secp256k1/public-key.js`. -/
def gX : Nat := 0x79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798

/-- Generator y-coordinate `gY` in `secp256k1/public-key.js`. -/
def gY : Nat := 0x483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8

/-- `p` matches the standard secp256k1 formula `2^256 - 2^32 - 977`. -/
theorem p_eq_formula : p = 2^256 - 2^32 - 977 := by
  decide

/-- `p` is odd (used for SEC1 point compression parity recovery). -/
theorem p_odd : p % 2 = 1 := by
  decide

/-- `p ≡ 3 (mod 4)`, enabling direct modular square root via `a^((p + 1) / 4) mod p`. -/
theorem p_mod_4 : p % 4 = 3 := by
  decide

/-- `N` is positive and less than `p`. -/
theorem N_pos_lt_p : 0 < N ∧ N < p := by
  decide

/-- Generator coordinates lie strictly within the prime field `[0, p)`. -/
theorem G_in_field : gX < p ∧ gY < p := by
  decide

/--
Concrete verification that the generator `G = (gX, gY)` hardcoded in
`secp256k1/public-key.js` lies on the secp256k1 curve:
`gY^2 ≡ gX^3 + 7 (mod p)`.
-/
theorem G_on_curve : (gY * gY) % p = (gX * gX * gX + 7) % p := by
  decide

/-!
## SEC1 Point Compression / Decompression Correctness

Corresponds to `PublicKey.prototype.toSec` and `PublicKey.from` in `secp256k1/public-key.js`.
When decompressing a point with prefix `02` (even y) or `03` (odd y),
we compute a square root `y'` of `x^3 + 7 (mod p)`.
If `y'`'s parity does not match the prefix, we negate it to `p - y'`.
-/

/-- Decompression parity selector matching `PublicKey.from` (`02`/`03` branches). -/
def selectByParity (wantOdd : Bool) (y' : Nat) : Nat :=
  if (y' % 2 == 1) == wantOdd then y' else p - y'

/-- Compression parity bit matching `PublicKey.prototype.toSec`. -/
def isOddNat (y : Nat) : Bool :=
  y % 2 == 1

/--
Theorem: If `y` is a valid non-zero y-coordinate (`0 < y < p`) and `y'` is either
`y` or its modular negation `p - y` (the two square roots of `y^2 mod p`),
then `selectByParity (isOddNat y) y'` uniquely recovers `y`.
-/
theorem sec1_decompression_roundtrip
    (y y' : Nat)
    (hy_pos : 0 < y) (hy_lt : y < p)
    (hsqrt : y' = y ∨ y' = p - y) :
    selectByParity (isOddNat y) y' = y := by
  have hp_odd : p % 2 = 1 := p_odd
  unfold selectByParity isOddNat
  rcases hsqrt with rfl | rfl
  · simp
  · have h_opp_nat : (p - y) % 2 ≠ y % 2 := by
      omega
    have h_beq : (((p - y) % 2 == 1) == (y % 2 == 1)) = false := by
      have h1 : (p - y) % 2 = 0 ∨ (p - y) % 2 = 1 := by omega
      have h2 : y % 2 = 0 ∨ y % 2 = 1 := by omega
      rcases h1 with h1 | h1 <;> rcases h2 with h2 | h2 <;> simp_all
    rw [h_beq]
    simp
    omega

end Secp256k1
