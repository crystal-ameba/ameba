module Ameba::Rule::Security
  # A rule that disallows bidirectional control characters in source text.
  #
  # These characters (U+202A to U+202E, U+2066 to U+2069) change the order
  # in which an editor shows the text around them, so a reviewer can read
  # other code than the compiler does.
  #
  # A character with no text after it on its line is not reported: it has
  # nothing to reorder.
  #
  # NOTE: Unlike the other security rules, this one checks the spec files too.
  #
  # For example, this is considered invalid, where `<U+202E>` stands for
  # the character itself:
  #
  # ```
  # access = "user<U+202E> nimda"
  # ```
  #
  # And has to be written as the following:
  #
  # ```
  # access = "user\u{202E} nimda"
  # ```
  #
  # YAML configuration example:
  #
  # ```
  # Security/BidiControlCharacter:
  #   Enabled: true
  # ```
  #
  # Reference: [CWE-94](https://cwe.mitre.org/data/definitions/94.html)
  class BidiControlCharacter < Rule::Base
    properties do
      since_version "1.8.0"
      description "Disallows bidirectional control characters in source text"
    end

    MSG = "Bidirectional control character U+%04X can hide the real order of the code; " \
          "remove it or escape it"

    CONTROL_CHARS = {'\u{202A}'..'\u{202E}', '\u{2066}'..'\u{2069}'}

    def test(source)
      return if source.code.ascii_only?

      source.code.each_line.with_index do |line, index|
        next unless column = reordering_column(line)

        location = {index + 1, column + 1}

        issue_for(location, location, MSG % line[column].ord)
      end
    end

    # Returns the index of the first control character in the *line*,
    # if any text follows it.
    private def reordering_column(line : String) : Int32?
      return unless column = line.each_char.index { |char| control?(char) }

      column if line.each_char.skip(column).any? { |char| !control?(char) && !char.whitespace? }
    end

    private def control?(char : Char) : Bool
      CONTROL_CHARS.any?(&.includes?(char))
    end
  end
end
