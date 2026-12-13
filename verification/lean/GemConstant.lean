namespace Sigfactory.GemConstant

def checkCounts (rows : List (String × Nat × Nat)) : Bool :=
  rows.all fun (_, inst, sing) => inst >= 0 && sing >= 0

def refuses (name : String) (methods : List String) : Bool :=
  !methods.contains name

theorem misspelled_is_refused :
    refuses "use_cassete" ["use_cassette"] = true := by decide

end Sigfactory.GemConstant
