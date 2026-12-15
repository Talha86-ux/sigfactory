-- What one collection of a has_many through says once its interfaces are
-- written. Ruby gives each overload as RBS prints it, with the target's
-- name as `T`, the collection's query as `Q`, and its where-chain as `C`,
-- so the decision does not grow with the length of the application's
-- names. On the collection and on its query, first! gives the target and
-- where gives the query or the where-chain; not on the where-chain gives
-- the query; delete_all on the query gives a count; and neither has a
-- method that writes through the association.
namespace Sigfactory.ThroughCollections

def wheres : List String :=
  ["(T::query_attributes) -> Q", "() -> C", "(::String, *untyped) -> Q",
    "(::Hash[::Symbol, ::Hash[::Symbol, untyped]] | ::Hash[::String, untyped]) -> Q"]

def negations : List String := ["(T::query_attributes) -> Q", "(::String, *untyped) -> Q"]

-- `firsts` and `wheres'` hold the overloads of the collection and then
-- of its query; `writes` the write methods found on either.
def written (firsts wheres' : List (List String)) (joined negation deleteAll writes : List String) : Bool :=
  firsts == [["() -> T"], ["() -> T"]] && wheres' == [wheres, wheres] && negation == (negations ++ joined) &&
    deleteAll == ["() -> ::Integer"] && writes.isEmpty

theorem a_collection_that_writes_is_refused :
    written [["() -> T"], ["() -> T"]] [wheres, wheres] [] negations ["() -> ::Integer"] ["create!"] = false := by decide +kernel

theorem a_query_of_the_target_is_refused :
    written [["() -> T"], ["() -> T"]] [wheres, wheres.map (fun w => if w == "() -> C" then w else "(T::query_attributes) -> T::_Query")]
      [] negations ["() -> ::Integer"] [] = false := by decide +kernel

end Sigfactory.ThroughCollections
