# Each line is a mistake the contract must refuse.
Rack::Utils.status_code(:nope) # ArgumentError at run time
Rack::Utils.status_code(:unprocessable_entity) # an obsolete name: warns
Rack::Utils.status_code("not_found".to_sym) # any Symbol may raise
Rack::Utils.status_code(Object.new) # NoMethodError: no to_i
Rack::Utils.status_code(:not_found).upcase # an Integer has no upcase
