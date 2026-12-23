/-! # VouchCore.Hmac: Pure, total FIPS 180-4 SHA-256 and RFC 2104 HMAC-SHA256

Zero imports outside `Init`, zero `IO`, zero `partial`/`unsafe`/`extern`/`implemented_by`.
Used in Stage 1 to compute and verify real 256-bit HMAC-SHA256 approval tags over full,
non-truncated wire payloads until Part IV upgrades the co-signer to constant-time Ed25519. -/

namespace VouchCore

/-- Stage 1 development symmetric key shared between `VouchApp` and the localhost `vouch-cosigner`.
Part IV replaces this symmetric MAC with asymmetric constant-time Ed25519 keys. -/
def defaultMacKey : List UInt8 :=
  "vouch-stage1-cosigner-hmac-key01".toUTF8.data.toList

private def sha256H0 : Array UInt32 :=
  #[ 0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a
   , 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19 ]

private def sha256K : Array UInt32 :=
  #[ 0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5
   , 0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174
   , 0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da
   , 0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967
   , 0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85
   , 0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070
   , 0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3
   , 0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2 ]

@[inline] private def rotr32 (x n : UInt32) : UInt32 :=
  (x >>> n) ||| (x <<< (32 - n))

@[inline] private def ch32 (x y z : UInt32) : UInt32 :=
  (x &&& y) ^^^ ((~~~x) &&& z)

@[inline] private def maj32 (x y z : UInt32) : UInt32 :=
  (x &&& y) ^^^ (x &&& z) ^^^ (y &&& z)

@[inline] private def bigSigma0 (x : UInt32) : UInt32 :=
  rotr32 x 2 ^^^ rotr32 x 13 ^^^ rotr32 x 22

@[inline] private def bigSigma1 (x : UInt32) : UInt32 :=
  rotr32 x 6 ^^^ rotr32 x 11 ^^^ rotr32 x 25

@[inline] private def smallSigma0 (x : UInt32) : UInt32 :=
  rotr32 x 7 ^^^ rotr32 x 18 ^^^ (x >>> 3)

@[inline] private def smallSigma1 (x : UInt32) : UInt32 :=
  rotr32 x 17 ^^^ rotr32 x 19 ^^^ (x >>> 10)

private def readBE32 (buf : ByteArray) (off : Nat) : UInt32 :=
  let b0 := (buf.get! off).toUInt32
  let b1 := (buf.get! (off + 1)).toUInt32
  let b2 := (buf.get! (off + 2)).toUInt32
  let b3 := (buf.get! (off + 3)).toUInt32
  (b0 <<< 24) ||| (b1 <<< 16) ||| (b2 <<< 8) ||| b3

private def padSha256 (msg : ByteArray) : ByteArray := Id.run do
  let len := msg.size
  let zeroPad := (56 + 64 - ((len + 1) % 64)) % 64
  let total := len + 1 + zeroPad + 8
  let mut out : Array UInt8 := Array.mkEmpty total
  for i in [0:len] do
    out := out.push (msg.get! i)
  out := out.push 0x80
  for _ in [0:zeroPad] do
    out := out.push 0x00
  let bitLen : UInt64 := UInt64.ofNat (len * 8)
  for shift in [56, 48, 40, 32, 24, 16, 8, 0] do
    out := out.push ((bitLen >>> UInt64.ofNat shift) &&& 0xff).toUInt8
  return ByteArray.mk out

private def compressBlock (state : Array UInt32) (padded : ByteArray) (blockOff : Nat) :
    Array UInt32 := Id.run do
  let mut w : Array UInt32 := Array.replicate 64 0
  for i in [0:16] do
    w := w.set! i (readBE32 padded (blockOff + i * 4))
  for i in [16:64] do
    let v := smallSigma1 (w[i - 2]!) + w[i - 7]! + smallSigma0 (w[i - 15]!) + w[i - 16]!
    w := w.set! i v
  let mut a := state[0]!
  let mut b := state[1]!
  let mut c := state[2]!
  let mut d := state[3]!
  let mut e := state[4]!
  let mut f := state[5]!
  let mut g := state[6]!
  let mut h := state[7]!
  for i in [0:64] do
    let t1 := h + bigSigma1 e + ch32 e f g + sha256K[i]! + w[i]!
    let t2 := bigSigma0 a + maj32 a b c
    h := g
    g := f
    f := e
    e := d + t1
    d := c
    c := b
    b := a
    a := t1 + t2
  return #[ state[0]! + a, state[1]! + b, state[2]! + c, state[3]! + d
          , state[4]! + e, state[5]! + f, state[6]! + g, state[7]! + h ]

/-- FIPS 180-4 SHA-256 returning a 32-byte digest. -/
def sha256 (msg : ByteArray) : ByteArray := Id.run do
  let padded := padSha256 msg
  let numBlocks := padded.size / 64
  let mut state := sha256H0
  for blk in [0:numBlocks] do
    state := compressBlock state padded (blk * 64)
  let mut out : Array UInt8 := Array.mkEmpty 32
  for i in [0:8] do
    let word := state[i]!
    out := out.push ((word >>> 24) &&& 0xff).toUInt8
    out := out.push ((word >>> 16) &&& 0xff).toUInt8
    out := out.push ((word >>> 8) &&& 0xff).toUInt8
    out := out.push (word &&& 0xff).toUInt8
  return ByteArray.mk out

/-- RFC 2104 HMAC-SHA256 returning a 32-byte authentication tag. -/
def hmacSha256 (key msg : ByteArray) : ByteArray := Id.run do
  let k0 := if key.size > 64 then sha256 key else key
  let mut ipad : Array UInt8 := Array.mkEmpty 64
  let mut opad : Array UInt8 := Array.mkEmpty 64
  for i in [0:64] do
    let kb : UInt8 := if i < k0.size then k0.get! i else 0
    ipad := ipad.push (kb ^^^ 0x36)
    opad := opad.push (kb ^^^ 0x5c)
  let inner := sha256 (ByteArray.mk ipad ++ msg)
  return sha256 (ByteArray.mk opad ++ inner)

/-- Decode a big-endian `ByteArray` into an arbitrary-precision `Nat`. -/
def bytesToNatBE (b : ByteArray) : Nat := Id.run do
  let mut acc : Nat := 0
  for i in [0:b.size] do
    acc := acc * 256 + (b.get! i).toNat
  return acc

/-- Lowercase hexadecimal rendering of a `ByteArray`. -/
def bytesToHex (b : ByteArray) : String := Id.run do
  let digits : Array Char :=
    #['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f']
  let mut chars : Array Char := Array.mkEmpty (b.size * 2)
  for i in [0:b.size] do
    let byte := (b.get! i).toNat
    chars := chars.push (digits[byte / 16]?.getD '0')
    chars := chars.push (digits[byte % 16]?.getD '0')
  return String.ofList chars.toList

/-- Render a 256-bit `Nat` as 64 lowercase hexadecimal digits (left-padded with `'0'`). -/
def natToHex64 (n : Nat) : String :=
  let digits : Array Char :=
    #['0', '1', '2', '3', '4', '5', '6', '7', '8', '9', 'a', 'b', 'c', 'd', 'e', 'f']
  let chars := (List.range 64).map fun i =>
    let shift := (63 - i) * 4
    let nib := (n >>> shift) &&& 15
    digits[nib]?.getD '0'
  String.ofList chars

end VouchCore
