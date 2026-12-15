import Std

-- A datetime column, as Rails reads it: a stored time decodes to a Time,
-- or to a TimeWithZone where the model is zone aware, and nothing stored
-- decodes to nil. Either way the time keeps the epoch that was stored.

namespace Sigfactory.SqliteDatetimes

inductive DecodedDateTime where
  | plain (epoch : Int)
  | zoned (epoch : Int)

def decodeDateTime (stored : Option Int) (zoned : Bool) : Option DecodedDateTime :=
  stored.map (if zoned then .zoned else .plain)

def epochSeconds : DecodedDateTime → Int
  | .plain epoch | .zoned epoch => epoch

theorem datetime_retains_epoch (stored : Option Int) (zoned : Bool) :
    (decodeDateTime stored zoned).map epochSeconds = stored := by
  cases stored <;> cases zoned <;> rfl

end Sigfactory.SqliteDatetimes
