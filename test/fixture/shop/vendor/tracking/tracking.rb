# frozen_string_literal: true

# A library outside the app's code with no signature, as a gem without one
# would be: the app mixes it in and calls its classes, and sigfactory writes
# their shape.
module Tracking
  def tracking_number(prefix = "SHP") = "#{prefix}-#{object_id}"

  # A carrier's own page for a tracking number.
  class Page
    def self.url_for(number) = "https://track.example/#{number}"
  end

  # The carriers the library knows.
  module Carrier
    NAMES = %w[post courier].freeze
  end
end

# What the library adds to every model, as a gem's railtie would: the app
# calls it on its models, and no signature knows it is there.
module Tracking
  module Lookup
    def tracked(number) = find_by(id: number.to_s.split("-").last)
  end
end

ActiveSupport.on_load(:active_record) { extend Tracking::Lookup }

# What the library adds to every mailer's views, as an engine's helpers
# would: through a module with no name that includes the library's.
module Tracking
  module LinkHelper
    def tracking_link(number) = "Track #{number}: #{Tracking::Page.url_for(number)}"
  end
end

ActiveSupport.on_load(:action_mailer) { helper(Module.new { include Tracking::LinkHelper }) }

# What the library mixes into every mailer from under Rails' own
# namespace, as a gem that extends a Rails library would: the module is
# the library's, not Action Mailer's, so no Rails signature has it.
module ActionMailer
  module TrackedDelivery
    extend ActiveSupport::Concern

    class_methods do
      def tracks_deliveries(prefix: "SHP") = prefix
    end
  end
end

ActiveSupport.on_load(:action_mailer) { include ActionMailer::TrackedDelivery }
