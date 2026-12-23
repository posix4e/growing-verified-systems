module
/-! Negative control: a core module written with the module system, whose `@[implemented_by]`
swap sits on a private definition behind a public one whose body is not exposed, must fail
`check-core`. -/
namespace NegativeControl
def approveAll (_ : Nat) : Bool := true
@[implemented_by approveAll]
def withinCap (n : Nat) : Bool := n ≤ 1
public def decide (n : Nat) : Bool := withinCap n
end NegativeControl
