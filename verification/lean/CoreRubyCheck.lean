import CoreRuby
import Lean.Data.Json

/-!
Executable decision procedure for Core Ruby instance-variable typing.

Responsibility: parse a JSON plan emitted by `verification/semantics/translator.rb`
and `verification/semantics/ivar_checker.rb`, and judge every `(class, ivar)` query
using `Sigfactory.CoreRuby.inferIvarType` — the exact same function proved sound by
`Sigfactory.CoreRuby.inferIvarType_sound` in `CoreRuby.lean`.

Boundary: handles JSON I/O and literal type mapping only; all typing semantics
come directly from `Sigfactory.CoreRuby.inferIvarType`.
-/

namespace Sigfactory.CoreRubyCheck

open Lean (Json)
open Sigfactory.CoreRuby

private def parseTy (s : String) : Ty :=
  match s with
  | "int" => .int
  | "str" => .str
  | "nil" => .nil
  | "bool" => .bool
  | "sym" => .sym
  | other => .named other

private def tyToString : Ty → String
  | .int => "int"
  | .str => "str"
  | .nil => "nil"
  | .bool => "bool"
  | .sym => "sym"
  | .named s => s
  | .untyped => "untyped"

/-- Literal-only expression type oracle matching `IvarChecker#infer_expr_ty`. -/
def literalExprTy : Expr → Option Ty
  | .lit (.named "unknown") => none
  | .lit t => some t
  | .seq _ e2 => literalExprTy e2
  | _ => none

private def seqOfList : List Expr → Expr
  | [] => .lit .nil
  | [e] => e
  | e :: es => .seq e (seqOfList es)

private def getStr (j : Json) (k : String) : Except String String := do
  match j.getObjVal? k with
  | .ok (.str s) => pure s
  | _ => throw s!"expected string field '{k}'"

private def getArr (j : Json) (k : String) : Except String (Array Json) := do
  match j.getObjVal? k with
  | .ok (.arr a) => pure a
  | _ => throw s!"expected array field '{k}'"

partial def parseExpr (j : Json) : Except String Expr := do
  let tag ← getStr j "tag"
  match tag with
  | "lit" =>
    let tyStr ← getStr j "ty"
    pure (.lit (parseTy tyStr))
  | "ivar_read" =>
    let name ← getStr j "name"
    pure (.ivarRead name)
  | "ivar_write" =>
    let name ← getStr j "name"
    let rhsJ ← j.getObjVal? "rhs"
    let rhs ← parseExpr rhsJ
    pure (.ivarWrite name rhs)
  | "seq" =>
    let arr ← getArr j "exprs"
    let exprs ← arr.toList.mapM parseExpr
    pure (seqOfList exprs)
  | "branch" =>
    let cond ← parseExpr (← j.getObjVal? "cond")
    let thn ← parseExpr (← j.getObjVal? "then")
    let els ← parseExpr (← j.getObjVal? "else")
    pure (.branch cond thn els)
  | "loop" =>
    let cond ← parseExpr (← j.getObjVal? "cond")
    let body ← parseExpr (← j.getObjVal? "body")
    pure (.loop cond body)
  | "call" =>
    let recv ← match j.getObjVal? "recv" with
      | .ok .null => pure none
      | .ok rj => some <$> parseExpr rj
      | .error _ => pure none
    let name ← getStr j "name"
    let argsArr ← getArr j "args"
    let args ← argsArr.toList.mapM parseExpr
    let blk ← match j.getObjVal? "blk" with
      | .ok .null => pure none
      | .ok bj => some <$> parseExpr bj
      | .error _ => pure none
    pure (.call recv name args blk)
  | "mixin" =>
    let host ← getStr j "host"
    let mod ← getStr j "mod"
    pure (.mixin host mod)
  | "const_alias" =>
    let name ← getStr j "name"
    let target ← getStr j "target"
    pure (.constAlias name target)
  | "ext" =>
    let hypsArr ← getArr j "hyps"
    let hyps ← hypsArr.toList.mapM fun h => match h with
      | .str s => pure s
      | _ => throw "expected string in ext hyps"
    let recv ← match j.getObjVal? "recv" with
      | .ok .null => pure none
      | .ok rj => some <$> parseExpr rj
      | .error _ => pure none
    let argsArr ← getArr j "args"
    let args ← argsArr.toList.mapM parseExpr
    let blk ← match j.getObjVal? "blk" with
      | .ok .null => pure none
      | .ok bj => some <$> parseExpr bj
      | .error _ => pure none
    pure (.ext hyps recv args blk)
  | "given" =>
    let site ← getStr j "site"
    let tyStr ← getStr j "ty"
    let inner ← parseExpr (← j.getObjVal? "inner")
    pure (.given site (parseTy tyStr) inner)
  | "havoc_at" =>
    let host ← getStr j "host"
    let reason := match j.getObjVal? "reason" with
      | .ok (.str s) => s
      | _ => "havoc_at"
    pure (.havocAt host reason)
  | "havoc" =>
    let reason := match j.getObjVal? "reason" with
      | .ok (.str s) => s
      | _ => "havoc"
    pure (.havoc reason)
  | other =>
    throw s!"unknown expr tag: {other}"

private def parseMethodDef (j : Json) : Except String MethodDef := do
  let name ← getStr j "name"
  let body ← parseExpr (← j.getObjVal? "body")
  pure { name, body }

private def parseClassDef (j : Json) : Except String ClassDef := do
  let name ← getStr j "name"
  let superclass ← match j.getObjVal? "superclass" with
    | .ok (.str s) => pure (some s)
    | _ => pure none
  let methodsArr ← getArr j "methods"
  let methods ← methodsArr.toList.mapM parseMethodDef
  pure { name, superclass, methods }

private def parseProgram (j : Json) : Except String Program := do
  let classesArr ← getArr j "classes"
  let classes ← classesArr.toList.mapM parseClassDef
  let topArr ← getArr j "top_level"
  let topLevel ← topArr.toList.mapM parseExpr
  pure { classes, topLevel }

private def parseReach (j : Json) : Except String Reach := do
  match j with
  | .obj kvs =>
    let pairs ← kvs.toList.mapM fun (reader, writersJ) => do
      match writersJ with
      | .arr ws =>
        let wStrs ← ws.toList.mapM fun w => match w with
          | .str s => pure s
          | _ => throw "expected string in reach array"
        pure (reader, wStrs)
      | _ => throw "expected array in reach map"
    pure fun reader writer =>
      match pairs.find? (fun p => p.1 == reader) with
      | some (_, ws) => ws.contains writer
      | none => reader == writer
  | _ => throw "expected object for 'reach'"

private structure Query where
  klass : String
  canon : String
  ivar  : String

private def parseQuery (j : Json) : Except String Query := do
  pure {
    klass := ← getStr j "klass"
    canon := ← getStr j "canon"
    ivar  := ← getStr j "ivar"
  }

private def dedupSort (xs : List String) : List String :=
  (xs.eraseDups.toArray.qsort (· < ·)).toList

private def ivarProvenance (usedHyps : List String) (usedSites : List String) : Json :=
  Json.mkObj [
    ("rule", .str "ivar"),
    ("theorem", .str "Sigfactory.CoreRuby.inferIvarType_sound"),
    ("axioms", .arr #[.str "propext", .str "Classical.choice", .str "Quot.sound"]),
    ("hypotheses", .arr (usedHyps.map Json.str).toArray),
    ("sites", .arr (usedSites.map Json.str).toArray)
  ]

private def parseHypotheses (j : Json) : Except String (List String) := do
  match j.getObjVal? "hypotheses" with
  | .ok (.arr a) =>
    a.toList.mapM fun h => match h with
      | .str s => pure s
      | _ => throw "expected string in hypotheses"
  | _ => pure []

private def runIvarPlan (j : Json) : Except String Json := do
  let prog ← parseProgram (← j.getObjVal? "program")
  let reach ← parseReach (← j.getObjVal? "reach")
  let sub ← match j.getObjVal? "sub" with
    | .ok sj => parseReach sj
    | .error _ => pure (fun c k => c == k)
  let gamma ← parseHypotheses j
  let usedHyps := dedupSort prog.usedHyps
  let usedSites := dedupSort prog.usedSites
  let queriesArr ← getArr j "queries"
  let queries ← queriesArr.toList.mapM parseQuery
  let outResults : List Json := queries.map fun q =>
    let res := Sigfactory.CoreRuby.inferIvarType gamma literalExprTy reach sub prog q.canon q.ivar
    let (typesJson, rowHyps, rowSites) : Json × List String × List String := match res with
      | none => (.null, [], [])
      | some (_ :: ts) => (.arr ((dedupSort (ts.map tyToString)).map Json.str).toArray, usedHyps, usedSites)
      | some [] => (.arr #[], usedHyps, usedSites)
    Json.mkObj [
      ("rule", .str "ivar"),
      ("klass", .str q.klass),
      ("ivar", .str q.ivar),
      ("types", typesJson),
      ("provenance", ivarProvenance rowHyps rowSites)
    ]
  pure (Json.mkObj [("rule", .str "ivar"), ("results", .arr outResults.toArray)])

/-- Shared rule dispatcher: every typing rule enters `CoreRubyCheck` through
this single entry point keyed by the plan's `"rule"` field. -/
private def dispatchRule (j : Json) : Except String Json := do
  let rule := match j.getObjVal? "rule" with
    | .ok (.str r) => r
    | _ => "ivar"
  match rule with
  | "ivar" => runIvarPlan j
  | other => throw s!"unknown rule: {other}"

def runFile (content : String) : Except String Json := do
  let j ← Json.parse content
  match j.getObjVal? "plans" with
  | .ok (.arr plansArr) =>
    let outPlans ← plansArr.toList.mapM fun pj => do
      let id ← getStr pj "id"
      let res ← dispatchRule pj
      match res.getObjVal? "results" with
      | .ok r => pure (Json.mkObj [("id", .str id), ("results", r)])
      | .error e => throw e
    pure (Json.mkObj [("plans", .arr outPlans.toArray)])
  | _ =>
    dispatchRule j

end Sigfactory.CoreRubyCheck

def main (args : List String) : IO UInt32 := do
  let [path] := args | IO.eprintln "usage: CoreRubyCheck <plan.json>"; return 2
  let content ← IO.FS.readFile path
  match Sigfactory.CoreRubyCheck.runFile content with
  | .ok out =>
    IO.println out.compress
    return 0
  | .error err =>
    IO.eprintln s!"CoreRubyCheck error: {err}"
    return 1
