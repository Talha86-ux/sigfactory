import Std

namespace Sigfactory.Devise

inductive Kind where
  | optionalModel | bool | untyped
  deriving DecidableEq

/-- What the locked method body returns.
`current_<scope>` is `warden.authenticate`, the mapping's class or nil.
`<scope>_signed_in?` is that value as a boolean.
`authenticate_<scope>!` throws when nobody is signed in, so the signature
does not name the class. -/
def runtime (method : String) : Kind :=
  if method.endsWith "_signed_in?" then .bool
  else if method.startsWith "current_" then .optionalModel
  else .untyped

/-- What the signature says. `current_<scope>` stays untyped: declaring
the model or nil refuses calls that do not refine nil. `authenticate_!`
throws, and `sign_in` and `login_as` return whatever Warden stores. -/
def emitted (method : String) : Kind :=
  if method.endsWith "_signed_in?" then .bool
  else .untyped

/-- The methods the contract writes, by what each one is. The certificate
names the helper of each written method, so that `decide` works on a
constructor and not on the text of a name, which the kernel does not
reduce. -/
inductive Helper where
  | current | signedIn | authenticate | session | signIn | loginAs
  deriving DecidableEq

/-- The name of a helper for one scope of `devise_for`. -/
def name (scope : String) : Helper → String
  | .current => "current_" ++ scope
  | .signedIn => scope ++ "_signed_in?"
  | .authenticate => "authenticate_" ++ scope ++ "!"
  | .session => scope ++ "_session"
  | .signIn => "sign_in"
  | .loginAs => "login_as"

/-- What the signature says of each helper, as `emitted` says of its name. -/
def kind : Helper → Kind
  | .signedIn => .bool
  | _ => .untyped

/-- The checker of one written return: true only when the signature gives
the helper the kind that `kind` says. -/
def writes (helper : Helper) (written : Kind) : Bool := kind helper == written

theorem writes_is_kind (helper : Helper) (written : Kind) :
    writes helper written = true → written = kind helper := by
  intro h
  simp [writes] at h
  exact h.symm

theorem user_helpers_are_emitted :
    [Helper.current, .signedIn, .authenticate, .session, .signIn, .loginAs].all
      (fun helper => emitted (name "user" helper) == kind helper) = true := by native_decide

theorem current_user_is_optional : runtime "current_user" = .optionalModel := by native_decide
theorem signed_in_is_bool : runtime "user_signed_in?" = .bool := by native_decide
theorem authenticate_is_not_a_value : runtime "authenticate_user!" = .untyped := by native_decide
theorem sign_in_stays_untyped : emitted "sign_in" = .untyped := by native_decide
theorem login_as_stays_untyped : emitted "login_as" = .untyped := by native_decide

end Sigfactory.Devise
