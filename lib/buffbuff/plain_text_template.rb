require 'mustache'

module Buffbuff
  # Posts are plain text, so values must not be escaped as HTML
  class PlainTextTemplate < Mustache
    def escape(value)
      value.to_s
    end
  end
end
