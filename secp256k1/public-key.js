const BN = require('bn.js')
const Ber = require('asn1').Ber

// secp256k1 field prime p = 2^256 - 2^32 - 977 (Lean: `Secp256k1.p`, `Secp256k1.p_eq_formula`)
const P = new BN('fffffffffffffffffffffffffffffffffffffffffffffffffffffffefffffc2f', 'hex')
const k256 = BN.red('k256')
const two = new BN(2).toRed(k256)
const three = new BN(3).toRed(k256)
const seven = new BN(7).toRed(k256)

const square = new BN(2)
const cube = new BN(3)

// Group order N of generator G (Lean: `Secp256k1.N`, `Secp256k1.N_pos_lt_p`)
const N = new BN('fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141', 'hex')
const redN = BN.red(N)

const bitIsTrue = function (hex, bitIndex) {
  const byteIndex = parseInt(bitIndex / 8) + 1
  const byte = parseInt(hex.substr(byteIndex * -2, 2), 16)
  const offset = bitIndex % 8
  return !!(1 << offset & byte)
}

// Generator G = (gX, gY) on y^2 = x^3 + 7 (mod p) (Lean: `Secp256k1.G_on_curve`)
const gX = '79be667ef9dcbbac55a06295ce870b07029bfcdb2dce28d959f2815b16f81798'
const gY = '483ada7726a3c4655da4fbfc0e1108a8fd17b448a68554199c47d08ffb10d4b8'

class PublicKey {
  constructor (bnX, bnY) {
    const isNullCoord = (bnX === null && bnY === null) ||
      (BN.isBN(bnX) && bnX.words === null)
    this._infinity = isNullCoord
    this.x = isNullCoord ? new BN(null, 'hex') : new BN(bnX, 'hex')
    this.y = isNullCoord ? new BN(null, 'hex') : new BN(bnY, 'hex')
  }

  static infinity () {
    return new PublicKey(null, null)
  }

  static fromPEM (pem) {
    const buffer = Buffer.from(pem.split('\n').slice(1, -1).join(''), 'base64')

    // see https://datatracker.ietf.org/doc/html/rfc5915#section-3
    const reader = new Ber.Reader(buffer)
    reader.readSequence()
    if (reader.peek() !== Ber.Integer) {
      return
    }
    reader.readInt(Ber.Integer) // version
    reader.readString(Ber.OctetString, true)

    reader.readSequence()
    if (reader.peek() !== Ber.OID) {
      throw new Error('invalid pem format')
    }
    // see https://oid-info.com/get/1.3.132.0.10
    reader.readOID() // 1.3.132.0.10 (ansip256k1)
    reader.readSequence()
    if (reader.peek() !== Ber.BitString) {
      throw new Error('invalid pem format')
    }

    const publicKeyString = reader.readString(Ber.BitString, true)
    const publicKey = PublicKey.from(
      publicKeyString.slice(1)
    )

    return publicKey
  }

  /**
   * True when this point is the group identity O (point at infinity).
   * Corresponds to `Point.infinity` in `lean/Secp256k1/Curve.lean`.
   */
  isInfinity () {
    return this._infinity === true
  }

  /**
   * Backward-compatible alias for `isInfinity()`.
   */
  isNaN () {
    return this.isInfinity()
  }

  /**
   * Checks the curve invariant `y^2 ≡ x^3 + 7 (mod p)` with `0 <= x, y < p`.
   * Corresponds to `OnCurve` / `Point.isOnCurve` in `lean/Secp256k1/Curve.lean`.
   */
  isOnCurve () {
    if (this.isInfinity()) {
      return true
    }
    if (this.x.isNeg() || this.x.gte(P) || this.y.isNeg() || this.y.gte(P)) {
      return false
    }
    const xRed = this.x.toRed(k256)
    const yRed = this.y.toRed(k256)
    const lhs = yRed.redSqr()
    const rhs = xRed.redPow(cube).redAdd(seven)
    return lhs.fromRed().eq(rhs.fromRed())
  }

  /**
   * Affine elliptic curve point addition on `y^2 = x^3 + 7 (mod p)`.
   * Verified for curve closure, identity, inverse, and commutativity in
   * `lean/Secp256k1/Curve.lean` (`Point.add_on_curve`, `Point.add_comm`,
   * `Point.add_infinity_left`, `Point.add_infinity_right`, `Point.add_neg_self`).
   */
  add (other) {
    if (this.isInfinity()) {
      return other.isInfinity() ? PublicKey.infinity() : new PublicKey(other.x, other.y)
    }
    if (other.isInfinity()) {
      return new PublicKey(this.x, this.y)
    }

    if (!this.x.eq(other.x)) {
      // Chord formula:
      // s = (y2 - y1) / (x2 - x1)
      // x3 = s^2 - x1 - x2
      // y3 = s * (x1 - x3) - y1
      const y1 = this.y.toRed(k256)
      const x1 = this.x.toRed(k256)
      const x2 = other.x.toRed(k256)
      const y2 = other.y.toRed(k256)
      const s = y2.redSub(y1).redMul(x2.redSub(x1).redInvm())
      const x = s.redPow(square).redSub(x1).redSub(x2)
      const y = s.redMul(x1.redSub(x)).redSub(y1)
      return new PublicKey(x.fromRed(), y.fromRed())
    }

    if (!this.y.eq(other.y) || this.y.isZero()) {
      return PublicKey.infinity()
    }

    // Tangent doubling formula (a = 0):
    // s = 3 * x1^2 / (2 * y1)
    // x3 = s^2 - 2 * x1
    // y3 = s * (x1 - x3) - y1
    const y1 = this.y.toRed(k256)
    const x1 = this.x.toRed(k256)
    const s = x1.redPow(square).redMul(three).redMul(y1.redMul(two).redInvm())
    const x = s.redPow(square).redSub(x1.redMul(two))
    const y = s.redMul(x1.redSub(x)).redSub(y1)
    return new PublicKey(x.fromRed(), y.fromRed())
  }

  /**
   * 256-bit LSB-first double-and-add scalar multiplication `coefficient * P`.
   * Verified equivalent to `smul` in `lean/Secp256k1/Crypto.lean` (`CurveGroup.mul256_eq_smul`).
   */
  mul (coefficient) {
    const hex = new BN(coefficient, 'hex').toString('hex', 64)
    let now = this
    let result = PublicKey.infinity()
    for (let i = 0; i < 256; i++) {
      if (bitIsTrue(hex, i)) {
        result = result.add(now)
      }
      now = now.add(now)
    }
    return result
  }

  /**
   * ECDSA signature verification.
   * Enforces Lean preconditions from `ecdsa_sign_verify_correct` & `Executable.verifyExec`:
   * 1. Public key `P` is a valid non-infinity curve point (`OnCurve P`).
   * 2. Signature components satisfy `1 <= r < N` and `1 <= s < N` (`hr`, `hs`).
   * 3. Verification point `R' = (z / s) * G + (r / s) * P` is not `O` and `R'.x mod N == r`.
   */
  verify (msgHash, rHex, sHex) {
    if (this.isInfinity() || !this.isOnCurve()) {
      return false
    }
    const rRaw = new BN(rHex, 'hex')
    const sRaw = new BN(sHex, 'hex')
    if (rRaw.isNeg() || rRaw.isZero() || rRaw.gte(N)) {
      return false
    }
    if (sRaw.isNeg() || sRaw.isZero() || sRaw.gte(N)) {
      return false
    }

    const z = new BN(msgHash, 'hex').umod(N).toRed(redN)
    const r = rRaw.toRed(redN)
    const s = sRaw.toRed(redN)
    const sInv = s.redInvm()

    const u = z.redMul(sInv)
    const v = r.redMul(sInv)
    const point = PublicKey.G(u.fromRed()).add(this.mul(v.fromRed()))
    if (point.isInfinity()) {
      return false
    }
    return point.x.umod(N).eq(rRaw)
  }

  toSec (compressed = true) {
    // see https://www.secg.org/sec1-v2.pdf
    if (this.isInfinity()) {
      throw new Error('cannot encode point at infinity in SEC1 affine format')
    }
    if (!compressed) {
      return `04${this.x.toString('hex', 64)}${this.y.toString('hex', 64)}`
    }

    if (this.y.isOdd()) {
      return `03${this.x.toString('hex', 64)}`
    }

    return `02${this.x.toString('hex', 64)}`
  }

  toBuffer (compressed = true) {
    return Buffer.from(this.toSec(compressed), 'hex')
  }

  toString (compressed = true) {
    return this.toSec(compressed)
  }

  static G (coefficient) {
    const g = new PublicKey(gX, gY)
    return g.mul(coefficient)
  }

  /**
   * Parses a SEC1 compressed (`02`/`03`) or uncompressed (`04`) public key and enforces `OnCurve`.
   * Parity recovery verified in `lean/Secp256k1/Params.lean` (`sec1_decompression_roundtrip`).
   */
  static from (data) {
    const hex = Buffer.isBuffer(data) ? data.toString('hex') : String(data)
    const head = hex.slice(0, 2)
    if (head === '04') {
      if (hex.length !== 130) {
        throw new Error('invalid uncompressed public key length')
      }
      const xRaw = new BN(hex.slice(2, 66), 'hex')
      const yRaw = new BN(hex.slice(66, 130), 'hex')
      const point = new PublicKey(xRaw, yRaw)
      if (!point.isOnCurve()) {
        throw new Error('point is not on secp256k1 curve')
      }
      return point
    }

    if (head === '02' || head === '03') {
      if (hex.length !== 66) {
        throw new Error('invalid compressed public key length')
      }
      const xRaw = new BN(hex.slice(2, 66), 'hex')
      if (xRaw.isNeg() || xRaw.gte(P)) {
        throw new Error('x coordinate out of field range')
      }
      const x = xRaw.toRed(k256)
      // Curve equation: y^2 = x^3 + 7 (mod p)
      const alpha = x.redPow(cube).redAdd(seven)
      const y = alpha.redSqrt()
      if (!y.redSqr().fromRed().eq(alpha.fromRed())) {
        throw new Error('x coordinate is not on secp256k1 curve')
      }
      const wantOdd = head === '03'
      const chosenY = (y.isOdd() === wantOdd) ? y.fromRed() : y.redNeg().fromRed()
      return new PublicKey(xRaw, chosenY)
    }

    throw new Error('invalid format')
  }

  /**
   * Recovers the signer's public key `P = (s / r) * R + (-z / r) * G` from an ECDSA signature.
   * Verified in `lean/Secp256k1/Crypto.lean` (`ecdsa_recover_correct`).
   */
  static recover (msgHash, rHex, sHex, recoverParams) {
    const rRaw = new BN(rHex, 'hex')
    const sRaw = new BN(sHex, 'hex')
    if (rRaw.isNeg() || rRaw.isZero() || rRaw.gte(N)) {
      throw new Error('invalid signature r out of range')
    }
    if (sRaw.isNeg() || sRaw.isZero() || sRaw.gte(N)) {
      throw new Error('invalid signature s out of range')
    }
    const recId = new BN(recoverParams).toNumber()
    if (recId < 0 || recId >= 4) {
      throw new Error('invalid recoveryParam')
    }

    const xCoord = (recId >= 2) ? rRaw.add(N) : rRaw
    if (xCoord.gte(P)) {
      throw new Error('recovered x coordinate out of field range')
    }

    const z = new BN(msgHash, 'hex').umod(N).toRed(redN)
    const r = rRaw.toRed(redN)
    const rInv = r.redInvm()
    const s = sRaw.toRed(redN)
    const isOdd = (recId & 1) === 1
    const kG = PublicKey.from((isOdd ? '03' : '02') + xCoord.toString('hex', 64))
    const u1 = z.redNeg().redMul(rInv).fromRed()
    const u2 = s.redMul(rInv).fromRed()
    const recovered = kG.mul(u2).add(PublicKey.G(u1))
    if (recovered.isInfinity()) {
      throw new Error('recovered point at infinity')
    }
    return recovered
  }
}

exports = module.exports = PublicKey
