namespace Sigfactory.DependencyCoverage

structure Counts where
  candidates : Nat
  emitted : Nat
  rejected : Nat
  conformanceUnsupported : Nat
  uninferred : Nat
  outsideConformance : Nat
  deriving DecidableEq

def accounts (row : Counts) : Bool :=
  row.candidates == row.emitted + row.rejected + row.conformanceUnsupported + row.uninferred + row.outsideConformance

def aggregate (rows : List Counts) : Counts :=
  rows.foldl (fun total row => ⟨total.candidates + row.candidates, total.emitted + row.emitted,
    total.rejected + row.rejected, total.conformanceUnsupported + row.conformanceUnsupported,
    total.uninferred + row.uninferred, total.outsideConformance + row.outsideConformance⟩) ⟨0, 0, 0, 0, 0, 0⟩

structure StorageCounts where
  candidateClasses : Nat
  emittedClasses : Nat
  unresolvedClasses : Nat
  constructorEntries : Nat
  readerEntries : Nat
  identityChecks : Nat
  deriving DecidableEq

def accountsStorage (row : StorageCounts) : Bool :=
  row.candidateClasses == row.emittedClasses + row.unresolvedClasses &&
  row.constructorEntries == 2 * row.emittedClasses && row.emittedClasses ≤ row.readerEntries &&
  row.readerEntries ≤ row.identityChecks

def aggregateStorage (rows : List StorageCounts) : StorageCounts :=
  rows.foldl (fun total row => ⟨total.candidateClasses + row.candidateClasses,
    total.emittedClasses + row.emittedClasses, total.unresolvedClasses + row.unresolvedClasses,
    total.constructorEntries + row.constructorEntries, total.readerEntries + row.readerEntries,
    total.identityChecks + row.identityChecks⟩) ⟨0, 0, 0, 0, 0, 0⟩

inductive EntrypointDecision where
  | noRubyPath
  | methodObserved
  | fileObserved
  | unseen
  deriving DecidableEq

def entrypointDecision (rubyPath methodSeen fileSeen : Bool) : EntrypointDecision :=
  if !rubyPath then .noRubyPath
  else if methodSeen then .methodObserved
  else if fileSeen then .fileObserved
  else .unseen

theorem observed_file_prevents_suggestion (rubyPath methodSeen : Bool) :
    entrypointDecision rubyPath methodSeen true ≠ .unseen := by
  cases rubyPath <;> cases methodSeen <;> decide

theorem observed_method_prevents_suggestion (rubyPath fileSeen : Bool) :
    entrypointDecision rubyPath true fileSeen ≠ .unseen := by
  cases rubyPath <;> cases fileSeen <;> decide

def checkPreflight (entry : List Bool × Bool) : Bool :=
  entry.1.all id == entry.2

theorem ready_preflight_checks_every_requirement (requirements : List Bool)
    (checked : checkPreflight (requirements, true) = true) :
    ∀ requirement ∈ requirements, requirement = true := by
  unfold checkPreflight at checked
  exact List.all_eq_true.mp (beq_iff_eq.mp checked)

def directEntry (archiveUsable : Bool) (exact candidates : Nat) : Bool :=
  archiveUsable && ((if exact = 0 then candidates else exact) == 1)

def checkDirectEntry : Bool × Nat × Nat × Bool → Bool
  | (usable, exact, candidates, chosen) => directEntry usable exact candidates == chosen

inductive NativeType where
  | integer | boolean | receiver | row | nullableRow

inductive NativeCell where
  | integer | floating | string | null | other
  deriving DecidableEq

inductive NativeValue where
  | integer (value : Int)
  | boolean (value : Bool)
  | receiver (sameObject : Bool)
  | row (cells : List NativeCell)
  | null

def checkNativeValue : NativeType × NativeValue → Bool
  | (.integer, .integer _) | (.boolean, .boolean _) => true
  | (.receiver, .receiver sameObject) => sameObject
  | (.row, .row cells) | (.nullableRow, .row cells) => cells.all (· != .other)
  | (.nullableRow, .null) => true
  | _ => false

def checkNativeCases (entry : NativeType × List NativeValue) : Bool :=
  entry.2.all (fun value => checkNativeValue (entry.1, value))

def checkPrepare (noBlock yieldsStatement returnsBlockValue closesOnReturn closesOnRaise : Bool) : Bool :=
  noBlock && yieldsStatement && returnsBlockValue && closesOnReturn && closesOnRaise

inductive CursorRow where
  | array | hash | exhausted
  deriving DecidableEq

def sqliteCursorNext (hashMode rowAvailable : Bool) : CursorRow :=
  if rowAvailable then (if hashMode then .hash else .array) else .exhausted

theorem hash_mode_is_a_counterexample_to_array_only : sqliteCursorNext true true ≠ .array := by decide

def checkCursor (arrayMode hashMode arrayEof hashEof hashReader : Bool) : Bool :=
  arrayMode && hashMode && arrayEof && hashEof && hashReader

inductive ParseStatus where
  | parsed | recovered

def parseSuccess : ParseStatus → Bool
  | .parsed => true
  | .recovered => false

def parseFailure (status : ParseStatus) : Bool := !parseSuccess status

theorem parse_status_checks_are_complementary (status : ParseStatus) :
    parseSuccess status != parseFailure status := by
  cases status <;> decide

def checkPrism (validTree recoveredTree complementary options invalidInput missingInput : Bool) : Bool :=
  validTree && recoveredTree && complementary && options && invalidInput && missingInput

inductive PrismField where
  | node | optionalNode | nodeList | location | optionalLocation
  | symbol | optionalSymbol | symbolList | integer | byte | uint32 | floating | string
  deriving DecidableEq

def prismFieldType : PrismField → PrismField
  | .byte | .uint32 => .integer
  | kind => kind

def checkPrismField (entry : PrismField × PrismField) : Bool :=
  prismFieldType entry.1 == entry.2

theorem prism_optional_node_cannot_be_declared_required :
    checkPrismField (.optionalNode, .node) = false := by decide

end Sigfactory.DependencyCoverage
