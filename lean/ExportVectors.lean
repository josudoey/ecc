import Secp256k1

/-!
# Differential Test Vector Exporter (`lake exe export-vectors`)

Executes the verified secp256k1 model (`Secp256k1.Executable`) and emits JSON test vectors
consumed by Jest (`__tests__/lean-differential.js`) to ensure the JavaScript implementation
matches the Lean 4 formal specification on both valid computations and precondition rejections.
-/

open Secp256k1
open Secp256k1.Executable

private def jsonStr (s : String) : String :=
  "\"" ++ s ++ "\""

private def jsonBool (b : Bool) : String :=
  if b then "true" else "false"

private def jsonOptStr : Option String → String
  | none => "null"
  | some s => jsonStr s

private def pointToJson (P : Point Fp) : String :=
  match P with
  | .infinity =>
    "{\"infinity\": true, \"x\": null, \"y\": null, \"compressed\": null, \"uncompressed\": null}"
  | .affine x y =>
    "{\"infinity\": false, \"x\": " ++ jsonStr (natToHex64 x.val) ++
    ", \"y\": " ++ jsonStr (natToHex64 y.val) ++
    ", \"compressed\": " ++ jsonOptStr (toSec P true) ++
    ", \"uncompressed\": " ++ jsonOptStr (toSec P false) ++ "}"

private def renderScalarMul (label : String) (k : Nat) : String :=
  let P := mul256 G k
  -- Note: for `k ≥ 2^256` we never pass such scalars; here all `k < 2^256`
  "    {\"label\": " ++ jsonStr label ++
  ", \"scalar\": " ++ jsonStr (natToHex64 k) ++
  ", \"point\": " ++ pointToJson P ++ "}"

private def renderPointAdd (label : String) (A B : Point Fp) : String :=
  let C := A + B
  "    {\"label\": " ++ jsonStr label ++
  ", \"a\": " ++ pointToJson A ++
  ", \"b\": " ++ pointToJson B ++
  ", \"sum\": " ++ pointToJson C ++ "}"

private def renderEcdh (label : String) (a b : Nat) : String :=
  let pubA := mul256 G a
  let pubB := mul256 G b
  let sharedAB := mul256 pubB a
  let sharedBA := mul256 pubA b
  if sharedAB != sharedBA then
    panic! "ECDH symmetry violation in executable model"
  else
    let sharedX := match sharedAB with
      | .infinity => "null"
      | .affine x _ => jsonStr (natToHex64 x.val)
    "    {\"label\": " ++ jsonStr label ++
    ", \"privA\": " ++ jsonStr (natToHex64 a) ++
    ", \"pubACompressed\": " ++ jsonOptStr (toSec pubA true) ++
    ", \"pubAUncompressed\": " ++ jsonOptStr (toSec pubA false) ++
    ", \"privB\": " ++ jsonStr (natToHex64 b) ++
    ", \"pubBCompressed\": " ++ jsonOptStr (toSec pubB true) ++
    ", \"pubBUncompressed\": " ++ jsonOptStr (toSec pubB false) ++
    ", \"sharedX\": " ++ sharedX ++ "}"

private def renderEcdsa (label : String) (priv msgHash nonceK : Nat) : String :=
  let pubP := mul256 G priv
  match signWithNonce priv msgHash nonceK with
  | none => panic! s!"Invalid ECDSA vector setup for {label}"
  | some sig =>
    if !verifyExec pubP msgHash sig.r.val sig.s.val then
      panic! s!"Lean self-check verifyExec failed for {label}"
    else if recoverExec msgHash sig.r.val sig.s.val sig.recoveryParam != some pubP then
      panic! s!"Lean self-check recoverExec failed for {label}"
    else
      "    {\"label\": " ++ jsonStr label ++
      ", \"privKey\": " ++ jsonStr (natToHex64 priv) ++
      ", \"pubCompressed\": " ++ jsonOptStr (toSec pubP true) ++
      ", \"pubUncompressed\": " ++ jsonOptStr (toSec pubP false) ++
      ", \"msgHash\": " ++ jsonStr (natToHex64 msgHash) ++
      ", \"nonceK\": " ++ jsonStr (natToHex64 nonceK) ++
      ", \"r\": " ++ jsonStr (natToHex64 sig.r.val) ++
      ", \"s\": " ++ jsonStr (natToHex64 sig.s.val) ++
      ", \"recoveryParam\": " ++ toString sig.recoveryParam ++ "}"

private def joinComma (xs : List String) : String :=
  String.intercalate ",\n" xs

def main : IO Unit := do
  let gNeg := -G
  let g2 := mul256 G 2
  let g5 := mul256 G 5
  let g7 := mul256 G 7

  let scalarVectors := [
    renderScalarMul "0 * G = O" 0,
    renderScalarMul "1 * G = G" 1,
    renderScalarMul "2 * G" 2,
    renderScalarMul "3 * G" 3,
    renderScalarMul "7 * G" 7,
    renderScalarMul "1485 * G" 1485,
    renderScalarMul "2^128 * G" (2 ^ 128),
    renderScalarMul "(2^240 + 2^31) * G" (2 ^ 240 + 2 ^ 31),
    renderScalarMul "(N - 1) * G = -G" (N - 1),
    renderScalarMul "N * G = O" N,
    renderScalarMul "(N + 1) * G = G" (N + 1)
  ]

  let addVectors := [
    renderPointAdd "O + O = O" 0 0,
    renderPointAdd "O + G = G (left identity)" 0 G,
    renderPointAdd "G + O = G (right identity)" G 0,
    renderPointAdd "G + (-G) = O (right inverse)" G gNeg,
    renderPointAdd "(-G) + G = O (left inverse)" gNeg G,
    renderPointAdd "G + G = 2G (tangent doubling)" G G,
    renderPointAdd "2G + 5G = 7G (chord addition)" g2 g5,
    renderPointAdd "7G + (-2G) = 5G" g7 (-g2)
  ]

  let ecdhVectors := [
    renderEcdh "small scalars (7, 13)" 7 13,
    renderEcdh "128-bit & 200-bit scalars"
      0x123456789abcdef0123456789abcdef0
      0xfedcba9876543210fedcba9876543210123456789abcdef012,
    renderEcdh "boundary scalars (1, N - 2)" 1 (N - 2)
  ]

  let ecdsaVectors := [
    renderEcdsa "basic message hash (0x0f)"
      0xf000000000000000000000000000000000000000000000000000000000000000
      0x000000000000000000000000000000000000000000000000000000000000000f
      0x3a7f21b9c4e80123456789abcdef0123456789abcdef0123456789abcdef1234,
    renderEcdsa "zero message hash (z = 0)"
      0x0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef
      0x0
      0x7,
    renderEcdsa "message hash >= N (reduced mod N)"
      0xdeadbeefcafebabe0123456789abcdefdeadbeefcafebabe0123456789abcdef
      (N + 42)
      0x2
  ]

  -- Precompute one reference signature for malleability negative vectors
  let refPriv := 0x1
  let refMsg := 0x0f
  let refSig ← match signWithNonce refPriv refMsg 0x7 with
    | some s => pure s
    | none => throw (IO.userError "failed to build refSig")
  let refPubHex := match toSec (mul256 G refPriv) false with
    | some h => h
    | none => ""

  let invalidPoints := [
    "    {\"label\": \"uncompressed off-curve (1, 1)\", \"secHex\": " ++
      jsonStr ("04" ++ natToHex64 1 ++ natToHex64 1) ++ "}",
    "    {\"label\": \"uncompressed perturbed generator (gX, gY + 1)\", \"secHex\": " ++
      jsonStr ("04" ++ natToHex64 gX ++ natToHex64 (gY + 1)) ++ "}",
    "    {\"label\": \"uncompressed x >= p\", \"secHex\": " ++
      jsonStr ("04" ++ natToHex64 p ++ natToHex64 2) ++ "}",
    "    {\"label\": \"compressed quadratic non-residue (x = 5)\", \"secHex\": " ++
      jsonStr ("02" ++ natToHex64 5) ++ "}",
    "    {\"label\": \"compressed x >= p\", \"secHex\": " ++
      jsonStr ("03" ++ natToHex64 p) ++ "}"
  ]

  let invalidSigs := [
    "    {\"label\": \"r = 0\", \"pubUncompressed\": " ++ jsonStr refPubHex ++
      ", \"msgHash\": " ++ jsonStr (natToHex64 0) ++
      ", \"r\": " ++ jsonStr (natToHex64 0) ++
      ", \"s\": " ++ jsonStr (natToHex64 1) ++ "}",
    "    {\"label\": \"s = 0\", \"pubUncompressed\": " ++ jsonStr refPubHex ++
      ", \"msgHash\": " ++ jsonStr (natToHex64 refMsg) ++
      ", \"r\": " ++ jsonStr (natToHex64 refSig.r.val) ++
      ", \"s\": " ++ jsonStr (natToHex64 0) ++ "}",
    "    {\"label\": \"r = N (out of range)\", \"pubUncompressed\": " ++ jsonStr refPubHex ++
      ", \"msgHash\": " ++ jsonStr (natToHex64 refMsg) ++
      ", \"r\": " ++ jsonStr (natToHex64 N) ++
      ", \"s\": " ++ jsonStr (natToHex64 refSig.s.val) ++ "}",
    "    {\"label\": \"s = N (out of range)\", \"pubUncompressed\": " ++ jsonStr refPubHex ++
      ", \"msgHash\": " ++ jsonStr (natToHex64 refMsg) ++
      ", \"r\": " ++ jsonStr (natToHex64 refSig.r.val) ++
      ", \"s\": " ++ jsonStr (natToHex64 N) ++ "}",
    "    {\"label\": \"unreduced r + N (malleable r >= N)\", \"pubUncompressed\": " ++ jsonStr refPubHex ++
      ", \"msgHash\": " ++ jsonStr (natToHex64 refMsg) ++
      ", \"r\": " ++ jsonStr (natToHex64 (refSig.r.val + N)) ++
      ", \"s\": " ++ jsonStr (natToHex64 refSig.s.val) ++ "}",
    "    {\"label\": \"unreduced s + N (malleable s >= N)\", \"pubUncompressed\": " ++ jsonStr refPubHex ++
      ", \"msgHash\": " ++ jsonStr (natToHex64 refMsg) ++
      ", \"r\": " ++ jsonStr (natToHex64 refSig.r.val) ++
      ", \"s\": " ++ jsonStr (natToHex64 (refSig.s.val + N)) ++ "}"
  ]

  let json :=
    "{\n" ++
    "  \"generator\": \"leanprover/lean4:v4.37.1 (Secp256k1.Executable)\",\n" ++
    "  \"params\": {\n" ++
    "    \"p\": " ++ jsonStr (natToHex64 p) ++ ",\n" ++
    "    \"N\": " ++ jsonStr (natToHex64 N) ++ ",\n" ++
    "    \"gX\": " ++ jsonStr (natToHex64 gX) ++ ",\n" ++
    "    \"gY\": " ++ jsonStr (natToHex64 gY) ++ "\n" ++
    "  },\n" ++
    "  \"scalarMul\": [\n" ++ joinComma scalarVectors ++ "\n  ],\n" ++
    "  \"pointAddition\": [\n" ++ joinComma addVectors ++ "\n  ],\n" ++
    "  \"ecdh\": [\n" ++ joinComma ecdhVectors ++ "\n  ],\n" ++
    "  \"ecdsa\": [\n" ++ joinComma ecdsaVectors ++ "\n  ],\n" ++
    "  \"invalidPoints\": [\n" ++ joinComma invalidPoints ++ "\n  ],\n" ++
    "  \"invalidSignatures\": [\n" ++ joinComma invalidSigs ++ "\n  ]\n" ++
    "}"
  IO.println json
