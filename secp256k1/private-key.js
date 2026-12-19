const crypto = require('crypto')
const PublicKey = require('./public-key')
const BN = require('bn.js')
const Ber = require('asn1').Ber
const N = new BN('fffffffffffffffffffffffffffffffebaaedce6af48a03bbfd25e8cd0364141', 'hex')
const redN = BN.red(N)
const G = PublicKey.G

class PrivateKey {
  constructor (secret) {
    this.secret = new BN(secret, 'hex')
    this.publicKey = G(this.secret)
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
    const privateKey = new PrivateKey(reader.readString(Ber.OctetString, true))

    reader.readSequence()
    if (reader.peek() !== Ber.OID) {
      return privateKey
    }
    // see https://oid-info.com/get/1.3.132.0.10
    reader.readOID() // 1.3.132.0.10 (ansip256k1)
    reader.readSequence()
    if (reader.peek() !== Ber.BitString) {
      return privateKey
    }

    const publicKeyString = reader.readString(Ber.BitString, true)
    const publicKey = PublicKey.from(
      publicKeyString.slice(1)
    )

    if (privateKey.getPublic().toSec() !== publicKey.toSec()) {
      throw new Error('invalid private key')
    }
    return privateKey
  }

  toPEM () {
    const privateKey = this.secret.toBuffer()
    const publicKey = Buffer.concat(
      [Buffer.from([0x00]), this.getPublic().toBuffer(false)]
    )

    const writer = new Ber.Writer()
    writer.startSequence()
    writer.writeInt(1, Ber.Integer) // version
    writer.writeBuffer(privateKey, Ber.OctetString)

    writer.startSequence(0xa0) // OPTIONAL 0
    writer.writeOID('1.3.132.0.10', Ber.OID)
    writer.endSequence()

    writer.startSequence(0xa1) // OPTIONAL 1
    writer.writeBuffer(publicKey, Ber.BitString)
    writer.endSequence()

    writer.endSequence()

    const base64text = writer.buffer.toString('base64').split(/(.{64})/g).filter(v => v).join('\n')
    return `-----BEGIN EC PRIVATE KEY-----\n${base64text}\n-----END EC PRIVATE KEY-----\n`
  }

  getPublic () {
    return this.publicKey
  }

  getPublicKey () {
    return Buffer.from(this.publicKey.toBuffer(false), 'hex')
  }

  /**
   * Computes the ECDH shared x-coordinate `(secret * otherPublicKey).x`.
   * Symmetry `a * (b * G) = b * (a * G)` verified in `lean/Secp256k1/Crypto.lean`
   * (`CurveGroup.ecdh_shared_secret_eq`); `PublicKey.from` enforces `OnCurve` to prevent
   * invalid-curve attacks.
   */
  ecdhSecret (otherPublicKey) {
    const hex = Buffer.isBuffer(otherPublicKey) ? otherPublicKey.toString('hex') : String(otherPublicKey)
    const otherKey = PublicKey.from(hex)
    const sharedPoint = otherKey.mul(this.secret)
    if (sharedPoint.isInfinity()) {
      throw new Error('invalid ECDH shared point at infinity')
    }
    return sharedPoint.x.toString('hex', 64)
  }

  /**
   * ECDSA signature generation: `s = (r * e + z) * k^-1 (mod N)`.
   * Verified in `lean/Secp256k1/Crypto.lean` (`ecdsa_sign_verify_correct`, `ecdsa_recover_correct`).
   * Enforces Lean preconditions `k != 0`, `r != 0`, `s != 0` (re-sampling random `k` if needed).
   */
  sign (msgHash, options) {
    const eRaw = this.secret.umod(N)
    if (eRaw.isZero()) {
      throw new Error('invalid zero private key')
    }
    const e = eRaw.toRed(redN)
    const z = new BN(msgHash, 'hex').umod(N).toRed(redN)
    const fixedK = options && options.k

    while (true) {
      const kRaw = fixedK
        ? new BN(fixedK, 'hex').umod(N)
        : new BN(crypto.randomBytes(32).toString('hex'), 'hex').umod(N)
      if (kRaw.isZero()) {
        if (fixedK) throw new Error('invalid zero nonce k')
        continue
      }

      const k = kRaw.toRed(redN)
      const kG = G(kRaw)
      if (kG.isInfinity()) {
        if (fixedK) throw new Error('nonce produced point at infinity')
        continue
      }

      const rRaw = kG.x.umod(N)
      if (rRaw.isZero()) {
        if (fixedK) throw new Error('invalid zero r')
        continue
      }

      const r = rRaw.toRed(redN)
      const s = r.redMul(e).redAdd(z).redMul(k.redInvm())
      if (s.fromRed().isZero()) {
        if (fixedK) throw new Error('invalid zero s')
        continue
      }

      const recoveryParam = (kG.y.isOdd() ? 1 : 0) | (kG.x.gte(N) ? 2 : 0)
      return {
        r: r.toString('hex', 64),
        s: s.toString('hex', 64),
        recoveryParam: recoveryParam
      }
    }
  }
}

exports = module.exports = PrivateKey
