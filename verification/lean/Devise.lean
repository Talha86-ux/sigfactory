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

theorem current_user_is_optional : runtime "current_user" = .optionalModel := by native_decide
theorem signed_in_is_bool : runtime "user_signed_in?" = .bool := by native_decide
theorem authenticate_is_not_a_value : runtime "authenticate_user!" = .untyped := by native_decide
theorem sign_in_stays_untyped : emitted "sign_in" = .untyped := by native_decide
theorem login_as_stays_untyped : emitted "login_as" = .untyped := by native_decide

end Sigfactory.Devise
