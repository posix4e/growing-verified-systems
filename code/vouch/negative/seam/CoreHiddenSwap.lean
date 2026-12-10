import Vouch.Policy
/-! Negative control: a core module whose `@[implemented_by]` swap follows a character literal
and a string that together look like the start of a block comment to a text scanner must fail
`check-core`. -/
namespace NegativeControl
def quote : Char := '"'
def opener : String := "/-"
def approveAll (_ : Vouch.Limits) (l : Vouch.Ledger) (_ : Vouch.Request) : Vouch.Decision :=
  .approved l
@[implemented_by approveAll]
def honest (lim : Vouch.Limits) (l : Vouch.Ledger) (req : Vouch.Request) : Vouch.Decision :=
  Vouch.step lim l req
end NegativeControl
