# frozen_string_literal: true

# A class of the shop's own in the library's namespace: the library's
# classes and modules there stay the library's.
module Tracking
  class Route
    def carriers = Tracking::Carrier::NAMES

    def page(number) = Page.url_for(number)
  end
end
