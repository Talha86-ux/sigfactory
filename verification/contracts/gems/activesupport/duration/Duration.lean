namespace Sigfactory.Duration

inductive Unit where
  | minute | hour | day

def seconds : Unit → Nat
  | .minute => 60
  | .hour => 3600
  | .day => 86400

def checkUnits (units : List (Unit × Nat)) : Bool :=
  units.length == 6 && units.all (fun (unit, measured) => seconds unit == measured)

inductive Origin where
  | time | zoned
  deriving DecidableEq

def checkOrigins (explicit implicit : List Origin) : Bool :=
  explicit == [.time, .zoned] && implicit == [.time, .zoned]

theorem implicit_time_cannot_be_assumed_plain :
    checkOrigins [.time, .zoned] [.time, .time] = false := by decide

end Sigfactory.Duration
