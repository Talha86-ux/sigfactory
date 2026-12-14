# frozen_string_literal: true

# The untyped declaration that many stages write for the methods a booted
# object answers and no contract types. The application surface contract
# moved to contracts/gems/railties/application_surface/; this part stayed,
# because the library surface, the standard libraries, the gem constants,
# the routes, the integration stage, and other contracts write it too.

module PortableApplication
  # No **untyped: with it, Steep reads a braceless hash such as
  # routing(/x/ => :inbox) as keywords and refuses the non-Symbol key, while
  # a rest of positionals alone takes keywords as a hash.
  UNTYPED = "(*untyped) ?{ (*untyped, **untyped) -> untyped } -> untyped"

  # Declares each listed method untyped, so a closed declaration refuses
  # nothing the booted object answers. Operators and other names RBS cannot
  # spell without quoting are left out; a call to one stays refused.
  def self.untyped(names, declared, prefix = "")
    (names.uniq - declared).grep(/\A[A-Za-z_]\w*[?!=]?\z/).sort.map { "  def #{prefix}#{_1}: #{UNTYPED}\n" }.join
  end
end
