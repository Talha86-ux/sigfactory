# frozen_string_literal: true
# rbs_inline: enabled

module Sigfactory
  # Turns the text of a symbol or string literal into the name it gives.
  # It knows no Prism, no file, and no Rails.
  module Literal
    # The name a literal's text gives. A string of bytes that are not valid
    # in its encoding, such as an image's magic number, makes String#to_sym
    # raise; its bytes become a binary symbol, which names no method that
    # Ruby source can define, so it matches nothing a caller compares it
    # with. Returning nil instead was refused: each caller reads nil as
    # "not a literal", and a send by such a name would then look like a
    # send by a name the text does not give.
    # @rbs text: String
    #: (String) -> Symbol
    def self.symbol(text)
      text.valid_encoding? ? text.to_sym : text.b.to_sym
    end

    # The text as a piece of a pattern: escaped, or any text where its
    # bytes are not valid in its encoding, since Regexp.new raises on them
    # and a wider pattern only matches more names.
    # @rbs text: String
    #: (String) -> String
    def self.pattern(text)
      text.valid_encoding? ? Regexp.escape(text) : ".*"
    end
  end
end
