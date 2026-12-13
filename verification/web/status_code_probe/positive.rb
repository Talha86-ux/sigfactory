# Calls that return an Integer without a warning in rack 3.2.9.
Rack::Utils.status_code(:not_found) + 1
Rack::Utils.status_code(:ok).succ
Rack::Utils.status_code(404).zero?
Rack::Utils.status_code("404").even?
Rack::Utils.status_code(4.7).odd?
Rack::Utils.status_code(nil).abs
