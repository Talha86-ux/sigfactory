-- A timestamp column of Postgres, as Rails reads it. Postgres keeps
-- infinity and -infinity in a timestamp column, and its type reads them
-- as a Float before the Rails codec sees a time. A finite value decodes
-- as any datetime column does: a Time, or a TimeWithZone where the model
-- is zone aware, with the epoch that was stored.
--
-- The finite decoding is a copy of the one in SqliteDatetimes.lean,
-- because a folder model imports no file outside its folder.

namespace Sigfactory.PostgresTimestamps

inductive DecodedDateTime where
  | plain (epoch : Int)
  | zoned (epoch : Int)

def decodeDateTime (stored : Option Int) (zoned : Bool) : Option DecodedDateTime :=
  stored.map (if zoned then .zoned else .plain)

def epochSeconds : DecodedDateTime → Int
  | .plain epoch | .zoned epoch => epoch

inductive StoredTimestamp where
  | finite (epoch : Int)
  | infinity
  | negativeInfinity

inductive PostgresDateTime where
  | time (decoded : DecodedDateTime)
  | float (positive : Bool)

def decodePostgresDateTime (stored : Option StoredTimestamp) (zoned : Bool) : Option PostgresDateTime :=
  stored.map fun
    | .finite epoch => .time (if zoned then .zoned epoch else .plain epoch)
    | .infinity => .float true
    | .negativeInfinity => .float false

theorem postgres_finite_datetime_is_rails_datetime (stored : Option Int) (zoned : Bool) :
    decodePostgresDateTime (stored.map .finite) zoned = (decodeDateTime stored zoned).map .time := by
  cases stored <;> cases zoned <;> rfl

theorem datetime_retains_epoch (stored : Option Int) (zoned : Bool) :
    (decodeDateTime stored zoned).map epochSeconds = stored := by
  cases stored <;> cases zoned <;> rfl

-- This restates the definition of decodePostgresDateTime; postgres_timestamps.rb invokes it by name.
theorem postgres_infinity_is_float (zoned : Bool) :
    decodePostgresDateTime (some .infinity) zoned = some (.float true) := rfl

-- This restates the definition of decodePostgresDateTime; postgres_timestamps.rb invokes it by name.
theorem postgres_negative_infinity_is_float (zoned : Bool) :
    decodePostgresDateTime (some .negativeInfinity) zoned = some (.float false) := rfl

end Sigfactory.PostgresTimestamps
