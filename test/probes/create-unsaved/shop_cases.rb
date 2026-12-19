# When an after_create callback raises ActiveRecord::Rollback, the
# transaction rolls back without an error, and create! returns the record
# unsaved: id nil, new_record? true. The bang form says only that nothing
# raised, not that a row was written.
# The values are what Active Record 8.1 gives at run time (created_at
# keeps its value, so it is not a case).
# [name, nil, run-time value, target]
SHOP = {
  "insert" => [
    ["app/models/coupon.rb", "  # A class-level switch", <<~RUBY.gsub(/^(?=.)/, "  ")]
      after_create { raise ActiveRecord::Rollback if percent == 99 }

      def self.u0 = create!(code: "u", percent: 99).id
      def self.u1 = create!(code: "u", percent: 99).new_record?
      def self.u2 = create!(code: "u", percent: 99).persisted?
      def self.u3 = find_or_create_by!(code: "u", percent: 99).id
      def self.u4 = where(code: "u").create!(percent: 99).id
      def self.u5 = where(code: "u").first_or_create!(percent: 99).id
      def self.u6 = new(code: "u", percent: 99).tap(&:save!).id

    RUBY
  ]
}.freeze
CASES = [
  ["u0 create! id", nil, "nil", "Coupon.u0"],
  ["u1 create! new_record?", nil, "true", "Coupon.u1"],
  ["u2 create! persisted?", nil, "false", "Coupon.u2"],
  ["u3 find_or_create_by! id", nil, "nil", "Coupon.u3"],
  ["u4 relation create! id", nil, "nil", "Coupon.u4"],
  ["u5 first_or_create! id", nil, "nil", "Coupon.u5"],
  ["u6 save! id", nil, "nil", "Coupon.u6"]
].freeze
