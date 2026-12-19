# frozen_string_literal: true
# rbs_inline: enabled

require "prism"

module Sigfactory
  # Pure: a Ruby text in, the same text with every type comment the
  # checker takes as given blanked out. A `#:` assertion, a `# @type` or
  # `# @implements` annotation, and an rbs-inline `# @rbs` comment are
  # premises to the checker: it narrows a value or a variable to what the
  # comment says, and checks only that the two types are related. In a
  # plain project those comments are the author's claims, which no one
  # ran, so body inference reads the text without them and the checker
  # infers from the code alone. It knows Prism and nothing of Steep,
  # files, or Rails.
  #
  # Withholding each def that holds such a comment was refused: it costs
  # every def whose code types without the comment, and a comment in a
  # class body (`# @implements`) reaches defs that hold none.
  module Asserted
    # The comments the checker reads as premises.
    PREMISE = /\A#(?::|\s*@(?:type|implements|rbs)\b)/

    # Each such comment becomes `#` and spaces of the same byte length, so
    # every line and column stays where it was. A string that holds `#:`
    # is no comment and stays.
    # @rbs text: String
    #: (String) -> String
    def self.blank(text)
      return text unless text.include?("#:") || text.include?("@type") || text.include?("@implements") || text.include?("@rbs")

      bytes = text.b
      Prism.parse(text).comments.each do |comment|
        next unless comment.is_a?(Prism::InlineComment)

        place = comment.location
        next unless place.slice.match?(PREMISE)

        bytes[place.start_offset, place.length] = "#" + " " * (place.length - 1)
      end
      bytes.force_encoding(text.encoding)
    end
  end
end
