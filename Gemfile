# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "minitest", "6.0.6"

# hegeltest needs Ruby 3.4; CI runs the property tests there only.
group :hegel do
  gem "hegeltest", "0.5.8"
end

# CI checks lib/ with Steep against the signatures rbs-inline writes. Steep
# is also the runtime dependency; this pins the version the tests run.
group :types do
  gem "steep", "2.1.0", require: false
  gem "rbs-inline", "0.14.0", require: false
end

# scarp checks what Steep checks, sooner, and has a binary for some
# platforms only, so sigfactory uses it where it is installed and does not
# depend on it. The tests run with it where the bundle holds it.
group :scarp do
  gem "scarp", "0.1.0", require: false
end
