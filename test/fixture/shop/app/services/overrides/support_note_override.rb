# frozen_string_literal: true

# A note for support on the errors a customer may see, mixed into two of
# Active Record's errors: its self is the class they share.
module SupportNote
  def support_note
    "#{self.class.name}: #{message}"
  end
end

ActiveRecord::RecordNotFound.include SupportNote
ActiveRecord::RecordInvalid.include SupportNote
