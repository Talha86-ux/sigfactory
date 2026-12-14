-- What a broadcast assertion of Action Cable's test helper does. A count
-- assertion compares the messages that it counts with the number it
-- expects: with a block, only the messages that the block sent. A payload
-- assertion passes when a message carries the data. Each gives true when
-- it passes and fails the test otherwise.
import Std

namespace Sigfactory.CableAssertions

inductive Outcome where
  | passed | failed
  deriving DecidableEq

def assertCount (expected actual : Nat) : Outcome :=
  if expected == actual then .passed else .failed

/-- The messages a block sent: the stream's messages after it, less the ones before. -/
def capturedCount (before after : Nat) : Nat := after - before

theorem delta_does_not_count_prior_messages (prior sent : Nat) :
    capturedCount prior (prior + sent) = sent := by
  simp [capturedCount]

def assertPayload (matching : Nat) : Outcome :=
  if matching > 0 then .passed else .failed

/-- One case that the conformance ran, with what the assertion gave. -/
inductive Row where
  | count (expected before after : Nat) (gave : Outcome)
  | payload (matching : Nat) (gave : Outcome)

def checkRow : Row → Bool
  | .count expected before after gave => assertCount expected (capturedCount before after) == gave
  | .payload matching gave => assertPayload matching == gave

theorem count_passes_exactly (expected before after : Nat) :
    checkRow (.count expected before after .passed) = true ↔ expected = after - before := by
  simp [checkRow, assertCount, capturedCount]

theorem payload_passes_exactly (matching : Nat) :
    checkRow (.payload matching .passed) = true ↔ 0 < matching := by
  simp [checkRow, assertPayload, Nat.pos_iff_ne_zero]

inductive Block where
  | none | optional | required
  deriving DecidableEq

/-- A written assertion gives true, and its block may be left out. -/
def checkWritten (returns : String) (block : Block) : Bool :=
  returns == "true" && block == .optional

theorem a_required_block_is_refused (returns : String) : checkWritten returns .required = false := by
  simp [checkWritten]

end Sigfactory.CableAssertions
