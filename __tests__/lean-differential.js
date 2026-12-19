/* eslint-env jest */
const PublicKey = require('../secp256k1/public-key')
const PrivateKey = require('../secp256k1/private-key')
const vectors = require('./fixtures/lean-vectors.json')

function pointFromFixture (pt) {
  if (pt.infinity) {
    return PublicKey.infinity()
  }
  return new PublicKey(pt.x, pt.y)
}

describe('Lean 4 formal specification differential tests', function () {
  describe('scalar multiplication (mul256_eq_smul)', function () {
    vectors.scalarMul.forEach(function (vec) {
      test(vec.label, function () {
        const actual = PublicKey.G(vec.scalar)
        expect(actual.isOnCurve()).toBe(true)
        if (vec.point.infinity) {
          expect(actual.isInfinity()).toBe(true)
          expect(actual.isNaN()).toBe(true)
          expect(function () {
            actual.toSec(true)
          }).toThrow()
        } else {
          expect(actual.isInfinity()).toBe(false)
          expect(actual.x.toString('hex', 64)).toStrictEqual(vec.point.x)
          expect(actual.y.toString('hex', 64)).toStrictEqual(vec.point.y)
          expect(actual.toSec(true)).toStrictEqual(vec.point.compressed)
          expect(actual.toSec(false)).toStrictEqual(vec.point.uncompressed)

          // SEC1 roundtrip (sec1_decompression_roundtrip)
          const fromComp = PublicKey.from(Buffer.from(vec.point.compressed, 'hex'))
          const fromUncomp = PublicKey.from(Buffer.from(vec.point.uncompressed, 'hex'))
          expect(fromComp.toSec(false)).toStrictEqual(vec.point.uncompressed)
          expect(fromUncomp.toSec(true)).toStrictEqual(vec.point.compressed)
        }
      })
    })
  })

  describe('point addition & group laws (Point.add_on_curve, identity, inverse)', function () {
    vectors.pointAddition.forEach(function (vec) {
      test(vec.label, function () {
        const a = pointFromFixture(vec.a)
        const b = pointFromFixture(vec.b)
        const sum = a.add(b)
        expect(sum.isOnCurve()).toBe(true)
        if (vec.sum.infinity) {
          expect(sum.isInfinity()).toBe(true)
        } else {
          expect(sum.isInfinity()).toBe(false)
          expect(sum.x.toString('hex', 64)).toStrictEqual(vec.sum.x)
          expect(sum.y.toString('hex', 64)).toStrictEqual(vec.sum.y)
        }
      })
    })
  })

  describe('ECDH shared secret symmetry (ecdh_shared_secret_eq)', function () {
    vectors.ecdh.forEach(function (vec) {
      test(vec.label, function () {
        const alice = new PrivateKey(vec.privA)
        const bob = new PrivateKey(vec.privB)
        expect(alice.getPublic().toSec(true)).toStrictEqual(vec.pubACompressed)
        expect(bob.getPublic().toSec(true)).toStrictEqual(vec.pubBCompressed)

        const secretAB = alice.ecdhSecret(bob.getPublic().toBuffer(true))
        const secretBA = bob.ecdhSecret(alice.getPublic().toBuffer(false))
        expect(secretAB).toStrictEqual(vec.sharedX)
        expect(secretBA).toStrictEqual(vec.sharedX)
      })
    })
  })

  describe('ECDSA sign, verify, and public key recovery', function () {
    vectors.ecdsa.forEach(function (vec) {
      test(vec.label, function () {
        const priv = new PrivateKey(vec.privKey)
        const pub = priv.getPublic()
        expect(pub.toSec(true)).toStrictEqual(vec.pubCompressed)
        expect(pub.toSec(false)).toStrictEqual(vec.pubUncompressed)

        const sig = priv.sign(vec.msgHash, { k: vec.nonceK })
        expect(sig.r).toStrictEqual(vec.r)
        expect(sig.s).toStrictEqual(vec.s)
        expect(sig.recoveryParam).toStrictEqual(vec.recoveryParam)

        expect(pub.verify(vec.msgHash, sig.r, sig.s)).toBe(true)
        const recovered = PublicKey.recover(vec.msgHash, sig.r, sig.s, sig.recoveryParam)
        expect(recovered.toSec(false)).toStrictEqual(vec.pubUncompressed)
      })
    })
  })

  describe('Lean precondition enforcement (negative cases)', function () {
    vectors.invalidPoints.forEach(function (vec) {
      test('rejects invalid SEC1 point: ' + vec.label, function () {
        const raw = Buffer.from(vec.secHex, 'hex')
        const alice = new PrivateKey('01')
        expect(function () {
          PublicKey.from(raw)
        }).toThrow()
        expect(function () {
          alice.ecdhSecret(raw)
        }).toThrow()
      })
    })

    vectors.invalidSignatures.forEach(function (vec) {
      test('rejects invalid ECDSA signature: ' + vec.label, function () {
        const pub = PublicKey.from(Buffer.from(vec.pubUncompressed, 'hex'))
        expect(pub.verify(vec.msgHash, vec.r, vec.s)).toBe(false)
        expect(function () {
          PublicKey.recover(vec.msgHash, vec.r, vec.s, 0)
        }).toThrow()
      })
    })
  })
})
