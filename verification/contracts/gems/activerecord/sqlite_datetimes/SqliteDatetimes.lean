import FiniteDateTime

-- A datetime column, as Rails reads it: a stored time decodes to a Time,
-- or to a TimeWithZone where the model is zone aware, and nothing stored
-- decodes to nil. Either way the time keeps the epoch that was stored.

namespace Sigfactory.SqliteDatetimes

export Sigfactory.FiniteDateTime (DecodedDateTime decodeDateTime epochSeconds datetime_retains_epoch)

end Sigfactory.SqliteDatetimes
