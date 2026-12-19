/- What a controller reads of its request and response, for every
   application.

   path is script_name.to_s + path_info.to_s, and fullpath adds "?" and
   the query string when it is not empty, so both are Strings. xhr? is
   /XMLHttpRequest/i.match? of one header, true or false, and false for
   no header. user_agent reads one key of the env, which may be missing.
   A request header is read and written at env_name of its name: a name
   of letters, digits, and dashes is upcased with dashes as underscores
   and gets HTTP_ in front, unless it is a CGI variable; any other name
   is the key as it is. A response header's name is lowercased on each
   write and read, so any case of a name reads what was written. The
   theorems on the tables hold for a key of any type, with any function
   of the name in place of env_name and of lowercase.

   The theorems say these for every value: `path_is_the_concatenation`,
   `fullpath_shape`, `request_header_reads_its_write`, and
   `response_header_any_case`. The checker replays the conformance's
   requests in the model. Ruby decodes the observations of one run. -/
namespace Sigfactory.RequestAndResponse

/-- Rack::Request#path. -/
def path (scriptName pathInfo : String) : String := scriptName ++ pathInfo

/-- Rack::Request#fullpath. -/
def fullpath (scriptName pathInfo query : String) : String :=
  if query.isEmpty then path scriptName pathInfo else path scriptName pathInfo ++ "?" ++ query

theorem path_is_the_concatenation (scriptName pathInfo : String) :
    path scriptName pathInfo = scriptName ++ pathInfo := rfl

theorem fullpath_shape (scriptName pathInfo query : String) :
    fullpath scriptName pathInfo query = path scriptName pathInfo ∨
      fullpath scriptName pathInfo query = path scriptName pathInfo ++ "?" ++ query := by
  unfold fullpath
  split
  · exact Or.inl rfl
  · exact Or.inr rfl

/-- Whether `pattern` occurs in `text`. -/
def occurs (pattern : List Char) : List Char → Bool
  | [] => pattern.isEmpty
  | c :: rest => pattern.isPrefixOf (c :: rest) || occurs pattern rest

/-- ActionDispatch::Request#xml_http_request?. -/
def xhr (header : Option String) : Bool :=
  match header with
  | some value => occurs "xmlhttprequest".toList (value.toList.map Char.toLower)
  | none => false

/-- An env or a header table: its pairs, newest first. The theorems
    hold for any type of key; the env is keyed by String. -/
abbrev Table (K : Type) := List (K × String)

abbrev Env := Table String

def get {K : Type} [DecidableEq K] (env : Table K) (key : K) : Option String := env.lookup key

def set {K : Type} (env : Table K) (key : K) (value : String) : Table K := (key, value) :: env

theorem get_set {K : Type} [DecidableEq K] (env : Table K) (key : K) (value : String) :
    get (set env key value) key = some value := by
  simp [get, set]

/-- Http::Headers' HTTP_HEADER: letters, digits, and dashes. -/
def headerShaped (name : String) : Bool :=
  !name.isEmpty && name.toList.all (fun c => c.isAlphanum || c = '-')

/-- Http::Headers#env_name. -/
def envName (cgi : List String) (name : String) : String :=
  if headerShaped name then
    let key := String.ofList (name.toList.map (fun c => if c = '-' then '_' else c.toUpper))
    if key ∈ cgi then key else "HTTP_" ++ key
  else name

/-- A request header reads what was written at the same name: env_name
    is one function of the name, and the env gives back the value set at
    a key. `get_set` holds for a key of any type, so for every name. -/
theorem request_header_reads_its_write {K : Type} [DecidableEq K] (envName : String → K) (env : Table K)
    (name value : String) : get (set env (envName name) value) (envName name) = some value :=
  get_set env _ value

/-- String#downcase, as a map over the characters, which Lean reduces where
    String.toLower does not. -/
def lower (text : String) : String := String.ofList (text.toList.map Char.toLower)

/-- Rack::Headers: a name is lowercased on each write and read. -/
def responseSet {K : Type} (norm : K → K) (headers : Table K) (name : K) (value : String) : Table K :=
  set headers (norm name) value

def responseGet {K : Type} [DecidableEq K] (norm : K → K) (headers : Table K) (name : K) : Option String :=
  get headers (norm name)

theorem response_header_any_case {K : Type} [DecidableEq K] (norm : K → K) (headers : Table K)
    (written read : K) (value : String) (same : norm written = norm read) :
    responseGet norm (responseSet norm headers written value) read = some value := by
  unfold responseGet responseSet
  rw [← same]
  exact get_set headers (norm written) value

/-- What the conformance saw, in its order. -/
structure Seen where
  xhr : Bool × Bool
  paths : String × String
  agent : Option String × Option String
  headers : Option String × Option String × List String
  deriving DecidableEq

/-- The CGI variables of the conformance's names: none of its names is one. -/
def cgi : List String := ["CONTENT_TYPE", "CONTENT_LENGTH"]

/-- The conformance's two requests, its header writes, and its reads. -/
def script : Seen :=
  let asked : Env := [("HTTP_X_REQUESTED_WITH", "XMLHttpRequest"), ("HTTP_USER_AGENT", "Courier")]
  let plain : Env := []
  let headers := set (set asked (envName cgi "x_parcel") "stamped") (envName cgi "X-Parcel") "stamped"
  let response := responseSet lower [] "X-Parcel" "stamped"
  { xhr := (xhr (get asked "HTTP_X_REQUESTED_WITH"), xhr (get plain "HTTP_X_REQUESTED_WITH")),
    paths := (path "" "/parcels", fullpath "" "/parcels" "page=2"),
    agent := (get plain "HTTP_USER_AGENT", get asked "HTTP_USER_AGENT"),
    headers := (get headers (envName cgi "X-Parcel"), get headers "HTTP_X_PARCEL",
      (response.map (·.1)).filter (fun name => occurs "parcel".toList name.toList)) }

/-- The conformance saw, for each reader, the class the written signature
    names (each pair: seen, written), and the values the model gives for
    its requests. -/
def agrees (classes : List (String × String)) (seen : Seen) : Bool :=
  !classes.isEmpty && classes.all (fun pair => decide (pair.1 = pair.2)) && decide (seen = script)

theorem agrees_sound (classes : List (String × String)) (seen : Seen) (h : agrees classes seen = true) :
    (∀ pair ∈ classes, pair.1 = pair.2) ∧ seen = script := by
  simp only [agrees, Bool.and_eq_true, List.all_eq_true, decide_eq_true_eq] at h
  exact ⟨h.1.2, h.2⟩

end Sigfactory.RequestAndResponse
