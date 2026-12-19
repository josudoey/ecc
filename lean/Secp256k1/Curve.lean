/-!
# Elliptic Curve `y^2 = x^3 + 7` & Point Addition Closure

Formalizes the affine chord-and-tangent addition formulas in `PublicKey.prototype.add`
(`secp256k1/public-key.js`) over any field `F` with `char(F) ≠ 2` (`(2 : F) ≠ 0`),
and proves:
1. Closure on the curve (`Point.add_on_curve`): adding or doubling two points on `y^2 = x^3 + 7`
   always produces a point on `y^2 = x^3 + 7`.
2. Identity laws (`Point.add_infinity_left`, `Point.add_infinity_right`).
3. Additive inverse (`Point.neg_on_curve`, `Point.add_neg_self`).
4. Commutativity (`Point.add_comm`).

Note: Operational definitions (`OnCurve`, `Point.neg`, `Point.add`) depend only on arithmetic
operations (`Add`, `Sub`, `Mul`, `Neg`, `Div`, `OfNat`) so that `Secp256k1.Executable` executes
the exact same definitions that the theorems verify over `[Lean.Grind.Field F]`.
-/

namespace Secp256k1

open Lean.Grind

/-- Affine point on an elliptic curve, plus the point at infinity `O`. -/
inductive Point (F : Type) where
  | infinity : Point F
  | affine (x y : F) : Point F
  deriving DecidableEq, Repr

section Operations

variable {F : Type}
  [Add F] [Sub F] [Mul F] [Neg F] [Div F]
  [OfNat F 0] [OfNat F 2] [OfNat F 3] [OfNat F 7]

/-- secp256k1 curve equation: `y^2 = x^3 + 7`. -/
def OnCurve (P : Point F) : Prop :=
  match P with
  | .infinity => True
  | .affine x y => y * y = x * x * x + 7

/-- Decidable check for `OnCurve`, corresponding to `PublicKey.prototype.isOnCurve` in JS. -/
def Point.isOnCurve [DecidableEq F] (P : Point F) : Bool :=
  match P with
  | .infinity => true
  | .affine x y => y * y == x * x * x + 7

/-- Point negation `-(x, y) = (x, -y)`. -/
def Point.neg : Point F → Point F
  | .infinity => .infinity
  | .affine x y => .affine x (-y)

/--
Elliptic curve point addition matching `PublicKey.prototype.add` in
`secp256k1/public-key.js` (handling both `P = infinity`, `Q = infinity`, and `y1 = 0`).
-/
def Point.add [DecidableEq F] (P Q : Point F) : Point F :=
  match P, Q with
  | .infinity, Q => Q
  | P, .infinity => P
  | .affine x1 y1, .affine x2 y2 =>
    if x1 ≠ x2 then
      let s := (y2 - y1) / (x2 - x1)
      let x3 := s * s - x1 - x2
      let y3 := s * (x1 - x3) - y1
      .affine x3 y3
    else if y1 ≠ y2 then
      .infinity
    else if y1 = 0 then
      .infinity
    else
      let s := (3 * (x1 * x1)) / (2 * y1)
      let x3 := s * s - 2 * x1
      let y3 := s * (x1 - x3) - y1
      .affine x3 y3

instance : Zero (Point F) := ⟨.infinity⟩
instance [DecidableEq F] : Add (Point F) := ⟨Point.add⟩
instance : Neg (Point F) := ⟨Point.neg⟩

end Operations

section Proofs

variable {F : Type} [Field F] [DecidableEq F]

theorem Point.isOnCurve_iff (P : Point F) : Point.isOnCurve P = true ↔ OnCurve P := by
  cases P with
  | infinity => simp [Point.isOnCurve, OnCurve]
  | affine x y => simp [Point.isOnCurve, OnCurve]

theorem Point.add_infinity_left (P : Point F) : Point.add .infinity P = P := rfl

theorem Point.add_infinity_right (P : Point F) : Point.add P .infinity = P := by
  cases P <;> rfl

omit [DecidableEq F] in
theorem Point.neg_on_curve {P : Point F} (hP : OnCurve P) : OnCurve (Point.neg P) := by
  cases P with
  | infinity => trivial
  | affine x y =>
    simp only [Point.neg, OnCurve] at *
    grind

theorem Point.add_neg_self (h2 : (2 : F) ≠ 0) (P : Point F) :
    Point.add P (Point.neg P) = .infinity := by
  cases P with
  | infinity => rfl
  | affine x y =>
    simp only [Point.neg, Point.add]
    by_cases h : y = -y
    · have hy0 : y = 0 := by grind
      simp [hy0]
    · simp [h]

theorem Point.add_comm (P Q : Point F) :
    Point.add P Q = Point.add Q P := by
  cases P with
  | infinity =>
    rw [Point.add_infinity_left, Point.add_infinity_right]
  | affine x1 y1 =>
    cases Q with
    | infinity =>
      rw [Point.add_infinity_right, Point.add_infinity_left]
    | affine x2 y2 =>
      simp only [Point.add]
      by_cases hx : x1 = x2
      · subst hx
        by_cases hy : y1 = y2
        · subst hy; simp
        · have hy' : y2 ≠ y1 := Ne.symm hy
          simp [hy, hy']
      · have hx' : x2 ≠ x1 := Ne.symm hx
        simp only [hx, hx', ne_eq, not_false_eq_true, ↓reduceIte]
        congr 1 <;> grind

/--
Main curve closure theorem: for any two points `P` and `Q` on `y^2 = x^3 + 7`
over a field with `2 ≠ 0`, `Point.add P Q` (using the exact chord and tangent
formulas from `PublicKey.prototype.add`) also lies on `y^2 = x^3 + 7`.
-/
theorem Point.add_on_curve (h2 : (2 : F) ≠ 0) {P Q : Point F}
    (hP : OnCurve P) (hQ : OnCurve Q) :
    OnCurve (Point.add P Q) := by
  cases P with
  | infinity => exact hQ
  | affine x1 y1 =>
    cases Q with
    | infinity => exact hP
    | affine x2 y2 =>
      simp only [OnCurve] at hP hQ
      simp only [Point.add]
      split
      · rename_i hx
        simp only [OnCurve]
        have hdx : x2 - x1 ≠ 0 := by grind
        have hs : ((y2 - y1) / (x2 - x1)) * (x2 - x1) = y2 - y1 := by grind
        generalize (y2 - y1) / (x2 - x1) = s at hs ⊢
        have h_diff : (y2 - y1) * (y2 + y1) = (x2 - x1) * (x2 * x2 + x2 * x1 + x1 * x1) := by
          grind
        have h_s2 : s * (y2 + y1) = x2 * x2 + x2 * x1 + x1 * x1 := by
          have : (s * (y2 + y1) - (x2 * x2 + x2 * x1 + x1 * x1)) * (x2 - x1) = 0 := by grind
          grind
        grind
      · split
        · trivial
        · split
          · trivial
          · rename_i _ _ hy0
            simp only [OnCurve]
            have hdy : (2 : F) * y1 ≠ 0 := by grind
            have hs : ((3 * (x1 * x1)) / (2 * y1)) * (2 * y1) = 3 * (x1 * x1) := by grind
            generalize (3 * (x1 * x1)) / (2 * y1) = s at hs ⊢
            grind

end Proofs

end Secp256k1
