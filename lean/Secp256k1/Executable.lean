import Secp256k1.Params
import Secp256k1.Curve
import Secp256k1.Crypto

/-!
# Executable secp256k1 Reference Model (Zero Mathlib)

Instantiates the verified definitions from `Params.lean`, `Curve.lean`, and `Crypto.lean`
with concrete modular arithmetic over `F_p` and `F_N`:
- Executes the **exact** `Point.add`, `Point.isOnCurve`, `mul256`, `ecdsaSignS`,
  `ecdsaVerifyPoint`, `ecdsaRecoverPoint`, and `selectByParity` functions verified in proofs.
- Powers `lake exe export-vectors` for automated differential testing against JavaScript (`Jest`).
-/

namespace Secp256k1.Executable

/-- Tail-recursive binary modular exponentiation `base ^ exp mod m` in `O(log exp)` steps. -/
partial def powMod (base exp m : Nat) : Nat :=
  if m <= 1 then 0
  else
    let rec loop (b e acc : Nat) : Nat :=
      if e == 0 then acc
      else
        let acc' := if e % 2 == 1 then (acc * b) % m else acc
        loop ((b * b) % m) (e / 2) acc'
    loop (base % m) exp 1

/-- Concrete modular integer `Z / mZ` for executable prime-field arithmetic. -/
structure ZModExec (m : Nat) where
  val : Nat
  deriving DecidableEq, Repr

namespace ZModExec

def ofNat (m : Nat) (n : Nat) : ZModExec m :=
  ⟨n % m⟩

instance (m : Nat) (n : Nat) : OfNat (ZModExec m) n :=
  ⟨ofNat m n⟩

instance (m : Nat) : Add (ZModExec m) :=
  ⟨fun a b => ⟨(a.val + b.val) % m⟩⟩

instance (m : Nat) : Sub (ZModExec m) :=
  ⟨fun a b => ⟨(a.val + m - (b.val % m)) % m⟩⟩

instance (m : Nat) : Neg (ZModExec m) :=
  ⟨fun a => if a.val % m == 0 then ⟨0⟩ else ⟨m - (a.val % m)⟩⟩

instance (m : Nat) : Mul (ZModExec m) :=
  ⟨fun a b => ⟨(a.val * b.val) % m⟩⟩

/-- Modular inverse via Fermat's Little Theorem `a^(m - 2) mod m` (for prime `m`). -/
instance (m : Nat) : Inv (ZModExec m) :=
  ⟨fun a => ⟨powMod a.val (m - 2) m⟩⟩

instance (m : Nat) : Div (ZModExec m) :=
  ⟨fun a b => a * b⁻¹⟩

end ZModExec

/-- Concrete coordinate field `F_p` and scalar field `F_N`. -/
abbrev Fp := ZModExec p
abbrev Fn := ZModExec N

/-- Scalar action of `F_N` on `Point F_p` using the verified 256-bit `mul256` loop. -/
instance : SMul Fn (Point Fp) :=
  ⟨fun s P => mul256 P s.val⟩

/-- Concrete secp256k1 generator `G`. -/
def G : Point Fp :=
  .affine (ZModExec.ofNat p gX) (ZModExec.ofNat p gY)

/--
Format a natural number as a lowercase hex string left-padded to at least 64 hex digits (32 bytes),
preserving all higher hex digits when `n >= 2^256` (e.g. unreduced `r + N` malleability vectors).
-/
def natToHex64 (n : Nat) : String :=
  let hexDigit (d : Nat) : Char :=
    if d < 10 then Char.ofNat ('0'.toNat + d)
    else Char.ofNat ('a'.toNat + (d - 10))
  let rec pad64 : Nat → Nat → List Char → (Nat × List Char)
    | 0, v, acc => (v, acc)
    | k + 1, v, acc => pad64 k (v / 16) (hexDigit (v % 16) :: acc)
  let rec extra : Nat → Nat → List Char → List Char
    | 0, _, acc => acc
    | f + 1, v, acc =>
      if v == 0 then acc
      else extra f (v / 16) (hexDigit (v % 16) :: acc)
  let (rem, baseChars) := pad64 64 n []
  String.ofList (extra 64 rem baseChars)

/-- SEC1 encoding (`02`/`03` compressed or `04` uncompressed) matching `PublicKey.prototype.toSec`. -/
def toSec (P : Point Fp) (compressed : Bool := true) : Option String :=
  match P with
  | .infinity => none
  | .affine x y =>
    if !compressed then
      some ("04" ++ natToHex64 x.val ++ natToHex64 y.val)
    else if isOddNat y.val then
      some ("03" ++ natToHex64 x.val)
    else
      some ("02" ++ natToHex64 x.val)

/--
SEC1 compressed point decompression (`02` / `03`) matching `PublicKey.from`:
1. Requires `xVal < p`.
2. Computes `alpha = x^3 + 7 (mod p)` and candidate root `y' = alpha^((p + 1) / 4) mod p`.
3. Verifies `y'^2 ≡ alpha (mod p)` (rejects x-coordinates not on the curve).
4. Applies verified `selectByParity` from `Params.lean`.
-/
def decompressPoint (wantOdd : Bool) (xVal : Nat) : Option (Point Fp) :=
  if xVal >= p then none
  else
    let x : Fp := ZModExec.ofNat p xVal
    let alpha : Fp := x * x * x + 7
    let yCand : Nat := powMod alpha.val ((p + 1) / 4) p
    if (yCand * yCand) % p != alpha.val then
      none
    else
      let yVal := selectByParity wantOdd yCand
      some (.affine x ⟨yVal⟩)

/-- Validate and construct an uncompressed affine point (`04 || x || y`). -/
def fromUncompressed (xVal yVal : Nat) : Option (Point Fp) :=
  if xVal >= p || yVal >= p then none
  else
    let P : Point Fp := .affine ⟨xVal⟩ ⟨yVal⟩
    if Point.isOnCurve P then some P else none

/-- Concrete deterministic ECDSA signing (given explicit nonce `kNat`) for differential testing. -/
structure SignatureExec where
  r : Fn
  s : Fn
  recoveryParam : Nat
  deriving DecidableEq, Repr

def signWithNonce (privNat msgHashNat kNat : Nat) : Option SignatureExec :=
  let e : Fn := ZModExec.ofNat N privNat
  let z : Fn := ZModExec.ofNat N msgHashNat
  let k : Fn := ZModExec.ofNat N kNat
  if e.val == 0 || k.val == 0 then none
  else
    match (k • G) with
    | .infinity => none
    | .affine rx ry =>
      let r : Fn := ZModExec.ofNat N rx.val
      if r.val == 0 then none
      else
        let s : Fn := ecdsaSignS e z k r
        if s.val == 0 then none
        else
          let recParam := (if isOddNat ry.val then 1 else 0) + (if rx.val >= N then 2 else 0)
          some { r := r, s := s, recoveryParam := recParam }

/-- Concrete ECDSA verification enforcing all Lean preconditions (`OnCurve`, `1 ≤ r, s < N`, `R'.x mod N == r`). -/
def verifyExec (P : Point Fp) (msgHashNat rNat sNat : Nat) : Bool :=
  match P with
  | .infinity => false
  | .affine _ _ =>
    if !Point.isOnCurve P then false
    else if rNat == 0 || rNat >= N || sNat == 0 || sNat >= N then false
    else
      let z : Fn := ZModExec.ofNat N msgHashNat
      let r : Fn := ⟨rNat⟩
      let s : Fn := ⟨sNat⟩
      match ecdsaVerifyPoint G P z r s with
      | .infinity => false
      | .affine rx _ => (rx.val % N) == r.val

/-- Concrete ECDSA public key recovery using `ecdsaRecoverPoint`. -/
def recoverExec (msgHashNat rNat sNat recoveryParam : Nat) : Option (Point Fp) :=
  if rNat == 0 || rNat >= N || sNat == 0 || sNat >= N || recoveryParam >= 4 then none
  else
    let wantOdd := recoveryParam % 2 == 1
    let xVal := if recoveryParam >= 2 then rNat + N else rNat
    match decompressPoint wantOdd xVal with
    | none => none
    | some R =>
      let z : Fn := ZModExec.ofNat N msgHashNat
      let r : Fn := ⟨rNat⟩
      let s : Fn := ⟨sNat⟩
      let P := ecdsaRecoverPoint G R z r s
      match P with
      | .infinity => none
      | .affine _ _ => some P

/-!
## Compile-Time Sanity Guards (`#guard`)
Verified during `lake build` using the executable curve arithmetic.
-/

#guard Point.isOnCurve G == true
#guard (G + (0 : Point Fp)) == G
#guard ((0 : Point Fp) + G) == G
#guard (G + (-G)) == (0 : Point Fp)
#guard mul256 G 2 == (G + G)
#guard mul256 G (N - 1) == (-G)
#guard mul256 G N == (0 : Point Fp)
#guard mul256 G (N + 1) == G
-- `x = 5` has `5^3 + 7 = 132`, which is a quadratic non-residue mod `p`
#guard (decompressPoint false 5).isNone

end Secp256k1.Executable
