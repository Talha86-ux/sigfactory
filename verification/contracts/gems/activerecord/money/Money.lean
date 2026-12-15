import Std

-- A money column, as the application's codec reads an integer column
-- of cents. An ungrouped sum decodes the SQL result, so an empty table
-- sums to a Money of 0, but a none relation runs no query and gives the
-- Integer 0. A minimum or maximum of no rows is nil.

namespace Sigfactory.Money

structure Money where
  cents : Int
  deriving DecidableEq

inductive Source where
  | sql (value : Option Int)
  | noneRelation

inductive SumResult where
  | amount (value : Money)
  | rawZero
  deriving DecidableEq

def sum : Source → SumResult
  | .sql value => .amount ⟨value.getD 0⟩
  | .noneRelation => .rawZero

def extreme : Source → Option Money
  | .sql value => value.map Money.mk
  | .noneRelation => none

def add (left right : Money) : Money := ⟨left.cents + right.cents⟩

theorem normal_sql_sum_decodes (cents : Int) :
    sum (.sql (some cents)) = .amount ⟨cents⟩ := rfl

theorem empty_sql_and_none_have_distinct_sum_types :
    sum (.sql none) ≠ sum .noneRelation := by decide

theorem empty_extremes_are_missing :
    extreme (.sql none) = none ∧ extreme .noneRelation = none := by decide

theorem addition_preserves_integer_payload (left right : Money) :
    (add left right).cents = left.cents + right.cents := rfl

end Sigfactory.Money
