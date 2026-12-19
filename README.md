# ECC 實作範例（secp256k1）

本專案旨在幫助理解橢圓曲線加密（Elliptic Curve Cryptography, ECC）的實作，以常見的 secp256k1 曲線為例，這也是比特幣與以太坊等區塊鏈常用的密碼學基礎。

## 目標

- 了解 ECC 的基本原理與運算
- 實作私鑰、公鑰、簽章與驗證
- 學習比特幣、以太坊地址的產生方式
- 透過單元測試驗證每個步驟

## 專案結構

```
secp256k1/
  ├── public-key.js          # 公鑰運算、SEC1 解碼、簽章驗證與公鑰還原
  ├── private-key.js         # 私鑰產生、ECDSA 簽章、ECDH 共享密鑰
  ├── signature.js           # DER 格式簽章編解碼
  ├── bitcoin/public-key.js  # 比特幣地址產生
  └── ethereum/public-key.js # 以太坊地址產生
lean/
  ├── Secp256k1/Params.lean      # 曲線常數驗證 (G 在曲線上) 與 SEC1 奇偶還原證明
  ├── Secp256k1/Curve.lean       # 仿射曲線 y^2 = x^3 + 7 點加法封閉性與群性質證明
  ├── Secp256k1/Crypto.lean      # 256-bit Double-and-Add、ECDH、ECDSA 簽章/驗章/還原證明
  ├── Secp256k1/Executable.lean  # 零 Mathlib 可執行參考模型 (直接執行受證明函數)
  └── ExportVectors.lean         # 匯出差分測試黃金向量 (lake exe export-vectors)
__tests__/
  ├── fixtures/lean-vectors.json # 由 Lean 模型自動產生的差分測試向量
  ├── lean-differential.js       # Lean 規格 vs JS 實作的差分與邊界防禦測試
  ├── public-key.js              # 公鑰相關測試
  ├── private-key.js             # 私鑰與簽章測試
  ├── bitcoin.js                 # 比特幣地址測試
  └── ethereum.js                # 以太坊地址測試
```


## 如何使用

### 1. 產生私鑰與公鑰

```js
const PrivateKey = require('./secp256k1/private-key')
const key = new PrivateKey('<private hex>')
console.log('public key:', key.getPublic().toSec())
```

### 2. 簽章與驗證

```js
const msgHash = '訊息雜湊hex'
const signature = key.sign(msgHash)
const PublicKey = require('./secp256k1/public-key')
const pub = key.getPublic()
console.log('驗證:', pub.verify(msgHash, signature.r, signature.s))
```

### 3. 比特幣/以太坊地址產生

```js
const BTCKey = require('./secp256k1/bitcoin/public-key')
const ETHKey = require('./secp256k1/ethereum/public-key')
const btcPub = BTCKey.from(pub)
console.log('BTC 地址:', btcPub.toAddress())
const ethPub = ETHKey.from(pub)
console.log('ETH 地址:', ethPub.toAddress())
```

## Lean 4 形式化證明與差分測試（Differential Testing）

本專案採用「**零 Mathlib 的純 Lean 4 形式化證明 + 可執行差分測試**」確保數學規格與 JavaScript 實作一致：

1. **形式化證明（`lean/Secp256k1/`）**：證明生成點 $G$ 在曲線上、SEC1 壓縮奇偶還原唯一性、點加法對 $y^2 = x^3 + 7$ 的封閉性、256-bit Double-and-Add 等價性、ECDH 對稱性，以及 ECDSA 簽章／驗章／公鑰還原正確性。
2. **可執行黃金模型（`Executable.lean` → `lean-vectors.json`）**：直接執行同一套通過型別檢查的 Lean 函數，匯出正常運算與非法邊界（如不在曲線上的點、$r=0$、$s \ge N$ 可延展簽章等）測試向量，交由 Jest 自動對拍。

```bash
# 編譯並驗證所有 Lean 4 定理（需安裝 elan / Lean 4）
pnpm run proof:build

# 重新由 Lean 模型匯出差分測試向量
pnpm run proof:vectors

# 驗證 Lean 證明並檢查測試向量無漂移 + 執行 ESLint 與 Jest
pnpm run proof:check && pnpm run lint && pnpm test
```

## 學習重點

- 橢圓曲線純量加法、橢圓曲線純量乘法
- 私鑰、公鑰、簽章、驗證的數學原理
- 比特幣、以太坊地址的產生流程
- ECDH 共識密鑰產生

## 參考資源

- [secp256k1 curve](https://en.bitcoin.it/wiki/Secp256k1)
- [比特幣開發文件](https://developer.bitcoin.org/devguide/transactions.html#public-key-cryptography)
- [以太坊黃皮書](https://ethereum.github.io/yellowpaper/paper.pdf)
