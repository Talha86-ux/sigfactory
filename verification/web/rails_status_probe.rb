# Calls of `head` that rails_status_callers.rb adds to a target's controllers.
class RailsStatusProbe < ActionController::Base
  def correct
    head :not_found or head :unprocessable_entity or head 404 or head nil
  end

  def typo = head(:not_foud)
  def obsolete = head(:payload_too_large)
  def any_symbol = head("not_found".to_sym)
  def hash = head({ status: :ok })
end
