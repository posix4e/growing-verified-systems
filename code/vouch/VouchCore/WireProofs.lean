import VouchCore.Proofs
import VouchCore.Wire

/-! # VouchCore.WireProofs: Round-trip and state-preservation proofs for `VouchCore.Wire`

Proves that every `WireReq` and `WireResp` round-trips losslessly through `encodeReq`/`decodeReq`
and `encodeResp`/`decodeResp`, and that malformed wire payloads, unconfigured vaults, and policy
refusals never mutate `CosignerState`. -/

namespace VouchCore

private theorem toUInt8_toNat_lt_256 {m : Nat} (h : m < 256) : m.toUInt8.toNat = m := by
  simp [Nat.toUInt8, Nat.mod_eq_of_lt h]

theorem decodeNatAux_encodeNat (n : Nat) :
    ∀ (fuel : Nat) (rest : List UInt8),
      (encodeNat n).length ≤ fuel →
      decodeNatAux fuel (encodeNat n ++ rest) = some (n, rest) := by
  induction n using Nat.strongRecOn with
  | ind n ih =>
    intro fuel rest hfuel
    rw [encodeNat] at hfuel ⊢
    by_cases hlt : n < 128
    · simp only [hlt, ↓reduceIte, List.length_singleton, List.singleton_append] at hfuel ⊢
      match fuel, hfuel with
      | fuel' + 1, _ =>
        have hv : n.toUInt8.toNat = n := toUInt8_toNat_lt_256 (by omega)
        simp [decodeNatAux, hv, hlt]
    · simp only [hlt, ↓reduceIte, List.length_cons, List.cons_append] at hfuel ⊢
      match fuel, hfuel with
      | fuel' + 1, hfuel =>
        have hfuel' : (encodeNat (n / 128)).length ≤ fuel' := by omega
        have hdiv : n / 128 < n := Nat.div_lt_self (by omega) (by decide)
        have hv : (128 + n % 128).toUInt8.toNat = 128 + n % 128 :=
          toUInt8_toNat_lt_256 (by omega)
        have hge : ¬ ((128 + n % 128) < 128) := by omega
        have hn : 128 + n % 128 - 128 + 128 * (n / 128) = n := by omega
        simp only [decodeNatAux, hv, hge, ↓reduceIte, ih (n / 128) hdiv fuel' rest hfuel']
        -- the goal stated, so that it is the same in LeanCov's instrumented copy, whose probes reduce away
        show some (128 + n % 128 - 128 + 128 * (n / 128), rest) = some (n, rest)
        rw [hn]

@[simp] theorem decodeNat_encodeNat (n : Nat) (rest : List UInt8) :
    decodeNat (encodeNat n ++ rest) = some (n, rest) := by
  unfold decodeNat
  apply decodeNatAux_encodeNat
  simp

@[simp] theorem decodeBool_encodeBool (b : Bool) (rest : List UInt8) :
    decodeBool (encodeBool b ++ rest) = some (b, rest) := by
  cases b <;> rfl

theorem decodeChars_encodeChars (cs : List Char) (rest : List UInt8) :
    decodeChars cs.length (encodeChars cs ++ rest) = some (cs, rest) := by
  induction cs with
  | nil => rfl
  | cons c cs ih =>
    simp only [List.length_cons, encodeChars, List.append_assoc, decodeChars, decodeNat_encodeNat]
    have hval : Nat.isValidChar c.toNat := c.valid
    simp [hval, ih, Char.ofNat_toNat]

@[simp] theorem decodeString_encodeString (s : String) (rest : List UInt8) :
    decodeString (encodeString s ++ rest) = some (s, rest) := by
  simp only [encodeString, List.append_assoc, decodeString, decodeNat_encodeNat,
    decodeChars_encodeChars, String.ofList_toList]

@[simp] theorem decodeLimits_encodeLimits (lim : Limits) (rest : List UInt8) :
    decodeLimits (encodeLimits lim ++ rest) = some (lim, rest) := by
  cases lim
  simp [encodeLimits, decodeLimits, List.append_assoc]

@[simp] theorem decodeRequest_encodeRequest (req : Request) (rest : List UInt8) :
    decodeRequest (encodeRequest req ++ rest) = some (req, rest) := by
  cases req
  simp [encodeRequest, decodeRequest, List.append_assoc]

theorem decodeSpendItems_encodeSpendItems (ss : List Spend) (rest : List UInt8) :
    decodeSpendItems ss.length (encodeSpendItems ss ++ rest) = some (ss, rest) := by
  induction ss with
  | nil => rfl
  | cons s ss ih =>
    cases s
    simp [encodeSpendItems, decodeSpendItems, List.append_assoc, ih]

@[simp] theorem decodeLedger_encodeLedger (l : Ledger) (rest : List UInt8) :
    decodeLedger (encodeLedger l ++ rest) = some (l, rest) := by
  cases l
  simp [encodeLedger, decodeLedger, List.append_assoc, decodeSpendItems_encodeSpendItems]

@[simp] theorem decodeRefusal_encodeRefusal (r : Refusal) (rest : List UInt8) :
    decodeRefusal (encodeRefusal r ++ rest) = some (r, rest) := by
  cases r <;> rfl

theorem decodeReqList_encodeReqList (req : WireReq) :
    decodeReqList (encodeReqList req) = some req := by
  cases req with
  | ping => rfl
  | status => rfl
  | configure vaultName lim =>
    have h1 : decodeString (encodeString vaultName ++ encodeLimits lim) =
        some (vaultName, encodeLimits lim) := decodeString_encodeString vaultName (encodeLimits lim)
    have h2 : decodeLimits (encodeLimits lim) = some (lim, []) := by
      simpa using decodeLimits_encodeLimits lim []
    simp [encodeReqList, decodeReqList, h1, h2]
  | approve req =>
    have h1 : decodeRequest (encodeRequest req) = some (req, []) := by
      simpa using decodeRequest_encodeRequest req []
    simp [encodeReqList, decodeReqList, h1]

theorem decodeRespList_encodeRespList (resp : WireResp) :
    decodeRespList (encodeRespList resp) = some resp := by
  cases resp with
  | pong => rfl
  | state cfg name lim l =>
    have h1 : decodeBool (encodeBool cfg ++ (encodeString name ++ (encodeLimits lim ++ encodeLedger l))) =
        some (cfg, encodeString name ++ (encodeLimits lim ++ encodeLedger l)) :=
      decodeBool_encodeBool cfg _
    have h2 : decodeString (encodeString name ++ (encodeLimits lim ++ encodeLedger l)) =
        some (name, encodeLimits lim ++ encodeLedger l) :=
      decodeString_encodeString name _
    have h3 : decodeLimits (encodeLimits lim ++ encodeLedger l) =
        some (lim, encodeLedger l) :=
      decodeLimits_encodeLimits lim _
    have h4 : decodeLedger (encodeLedger l) = some (l, []) := by
      simpa using decodeLedger_encodeLedger l []
    simp [encodeRespList, decodeRespList, List.append_assoc, h1, h2, h3, h4]
  | approved l tag =>
    have h1 : decodeLedger (encodeLedger l ++ encodeNat tag) = some (l, encodeNat tag) :=
      decodeLedger_encodeLedger l _
    have h2 : decodeNat (encodeNat tag) = some (tag, []) := by
      simpa using decodeNat_encodeNat tag []
    simp [encodeRespList, decodeRespList, h1, h2]
  | refused why l =>
    have h1 : decodeRefusal (encodeRefusal why ++ encodeLedger l) = some (why, encodeLedger l) :=
      decodeRefusal_encodeRefusal why _
    have h2 : decodeLedger (encodeLedger l) = some (l, []) := by
      simpa using decodeLedger_encodeLedger l []
    simp [encodeRespList, decodeRespList, h1, h2]
  | unconfigured => rfl
  | badRequest detail =>
    have h1 : decodeString (encodeString detail) = some (detail, []) := by
      simpa using decodeString_encodeString detail []
    simp [encodeRespList, decodeRespList, h1]

-- #region wire_proofs
/-- Every `WireReq` decodes back to itself after encoding. -/
theorem decodeReq_encodeReq (req : WireReq) :
    decodeReq (encodeReq req) = some req := by
  simpa [decodeReq, encodeReq] using decodeReqList_encodeReqList req

/-- Every `WireResp` decodes back to itself after encoding. -/
theorem decodeResp_encodeResp (resp : WireResp) :
    decodeResp (encodeResp resp) = some resp := by
  simpa [decodeResp, encodeResp] using decodeRespList_encodeRespList resp

/-- A refused spend request over the wire leaves the co-signer state untouched. -/
theorem handleReq_refused_unchanged (st : CosignerState) (req : Request) (why : Refusal)
    (hcfg : st.configured = true) (hstep : step st.limits st.ledger req = .refused why) :
    handleReq st (.approve req) = (st, .refused why st.ledger) := by
  simp [handleReq, hcfg, hstep]

/-- An unconfigured vault refuses to co-sign and leaves state untouched. -/
theorem handleReq_unconfigured_unchanged (st : CosignerState) (req : Request)
    (hun : st.configured = false) :
    handleReq st (.approve req) = (st, .unconfigured) := by
  simp [handleReq, hun]

/-- Malformed request bytes never mutate `CosignerState`. -/
theorem handleBytes_malformed_unchanged (st : CosignerState) (raw : ByteArray)
    (hbad : decodeReq raw = none) :
    handleBytes st raw = (st, encodeResp (.badRequest "malformed wire request")) := by
  simp [handleBytes, hbad]
-- #endregion wire_proofs

end VouchCore
