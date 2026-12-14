# frozen_string_literal: true

ENV["DATABASE_URL"] = "sqlite3::memory:"
require_relative "../../test/fixture/shop/config/environment"
require "action_controller"
require "rack/mock"
raise unless ActiveRecord::Base.connection_db_config.database == ":memory:"
ActiveRecord::Schema.verbose = false
load Rails.root.join("db/schema.rb")
record = Customer.create!(name: "Test")

class DispatchProbeController < ActionController::Base
  def show
    render plain: (@record ? "found" : "empty")
  end
  alias index show
end

seen = []
STDIN.each_line do |line|
  mode, name, bang, hit, performed, expected = line.split
  seen << [mode, name, bang, hit, performed]
  options = { "all" => {}, "only" => { only: :show }, "except" => { except: [:show] } }.fetch(mode)
  controller = Class.new(DispatchProbeController) do
    before_action :load_record, **options
    define_method(:load_record) do
      id = hit == "true" ? record.id : -1
      @record = bang == "true" ? Customer.find_by!(id:) : Customer.find_by(id:)
      head :no_content if performed == "true"
    end
    private :load_record
  end
  actual = begin
    status, _, body = controller.action(name).call(Rack::MockRequest.env_for("/"))
    begin
      raise unless [200, 204].include?(status)
      status == 204 ? "stopped" : body.each.to_a.join
    ensure
      body.close if body.respond_to?(:close)
    end
  rescue ActiveRecord::RecordNotFound
    "raised"
  end
  raise "#{line.strip} got #{actual}" unless actual == expected
end
flags = %w[false true]
raise unless seen.sort == %w[all only except].product(%w[show index], flags, flags, flags).sort
puts "#{seen.size} dispatch cases matched Rails"
