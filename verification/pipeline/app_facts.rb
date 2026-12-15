# frozen_string_literal: true

# Reads, in the booted application of the run, the facts that a contract
# writes for and that only the application holds, and prints them as JSON:
# the values of each expansion the gem reads (Sigfactory::Reflect's
# EXPANSIONS), such as the classes each delegated_type lists.
#
#   cd <application> && RAILS_ENV=test bundle exec ruby app_facts.rb
#
# It is the gem's own reader, run once for the pipeline, so a contract
# never reads the same fact a second way. It is no conformance: it opens
# no database of its own and loads no record. A conformance that needed
# the application and a database of its own could not run on an
# application whose bundle has no sqlite3 (contracts.rb refuses one).

require "json"
require File.expand_path("config/environment")
require_relative "../../lib/sigfactory/reflect"

Rails.application.eager_load!
rows = Sigfactory::Reflect::EXPANSIONS.keys.map { { "expands" => _1 } }
puts JSON.pretty_generate({ "expansions" => Sigfactory::Reflect.expansions(rows) })
