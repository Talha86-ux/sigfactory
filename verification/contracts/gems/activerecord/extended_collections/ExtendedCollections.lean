-- The model of the relations of a collection that a module extends. The
-- written collection keeps the target's own methods, such as create! and
-- pluck; where on the collection and on its query gives the extended
-- relation, or the where-chain when it takes no argument; where.not
-- gives the extended relation; and each other step of the query gives
-- it too. The model of the association extension contract proves that
-- an ordinary step keeps the module.
namespace Sigfactory.ExtendedCollections

/-- The returns of where's overloads, in the order the model query stage
writes them: a hash of conditions, no argument, a fragment with binds,
and the rest. -/
def whereReturns (result chain : String) : List String := [result, chain, result, result]

/-- What one written collection says: `plain` pairs the target's own
overloads of a method with the collection's, `wheres` the returns of
where on the collection and on its query, `negation` the returns of
where.not, and `steps` the returns of each other step of the query. -/
def kept (result chain : String) (plain : List (List String × List String)) (wheres : List (List String))
    (inputs copied negation : List String) (steps : List (List String)) : Bool :=
  plain.all (fun pair => decide (pair.1 = pair.2)) &&
    decide (wheres.length = 2) && wheres.all (fun w => decide (w = whereReturns result chain)) &&
    decide (2 ≤ inputs.length) && decide (copied = inputs) && decide (negation = List.replicate inputs.length result) &&
    steps.all (fun returns => !returns.isEmpty && returns.all (fun r => decide (r = result)))

/-- A block's method sums one column: some overload of the target query's
sum takes the column's name and gives what the method is declared to give. -/
def sums (column result : String) (overloads : List (List String × String)) : Bool :=
  overloads.any (fun overload => overload.1.contains column && overload.2 == result)

theorem a_sum_of_another_column_is_refused :
    sums ":total" "::Money" [([":count"], "::Money")] = false := by decide

theorem a_where_that_lost_the_module_is_refused (result chain plain : String) (h : plain ≠ result) :
    kept result chain [] [[plain, chain, result, result], whereReturns result chain] ["query", "fragment"] ["query", "fragment"] [result, result] [] = false := by
  simp [kept, whereReturns, h]

end Sigfactory.ExtendedCollections
