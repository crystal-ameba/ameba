require "../../../spec_helper"

module Ameba::Rule::Security
  describe BidiControlCharacter do
    subject = BidiControlCharacter.new
    override = "\u{202E}"
    isolate = "\u{2066}"
    pop_isolate = "\u{2069}"
    msg = BidiControlCharacter::MSG % 0x202E
    isolate_msg = BidiControlCharacter::MSG % 0x2066
    pop_isolate_msg = BidiControlCharacter::MSG % 0x2069

    it "passes if there are no control characters" do
      expect_no_issues subject, %(x = "naïve 日本語")
    end

    it "passes if the character is written as an escape" do
      expect_no_issues subject, %q(x = "a\u{202E}b")
    end

    it "passes if there are other invisible characters" do
      expect_no_issues subject, %(x = "a\u{200B}b\u{202F}c\u{2060}d")
    end

    it "passes if the character ends its line" do
      expect_no_issues subject, "x = 1 # #{override}\ny = 2"
    end

    it "passes if only whitespace follows the characters" do
      expect_no_issues subject, "x = 1 # #{isolate}#{pop_isolate}  "
    end

    it "passes if a template has invalid UTF-8" do
      expect_no_issues subject, "<p>na\xEFve</p>", path: "source.ecr"
    end

    it "fails if there is a character in a string" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = "a#{override}b"
            # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character in a comment" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = 1 # a#{override}b
               # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character in a char literal" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = '#{override}'
           # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character in a heredoc" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = <<-EOS
          a#{override}b
         # ^ error: %{msg}
          EOS
        CRYSTAL
    end

    it "fails if there is a character in a quoted symbol" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = :"a#{override}b"
             # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character in a regex literal" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = /a#{override}b/
            # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character in a percent literal" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = %w[a#{override}b]
              # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character at the end of an identifier" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        foo#{override} = 1
         # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character in a spec file" do
      expect_issue subject, <<-CRYSTAL, msg: msg, path: "source_spec.cr"
        x = "a#{override}b"
            # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is a character in a template" do
      expect_issue subject, <<-ECR, msg: msg, path: "source.ecr"
        <p>a#{override}b</p>
          # ^ error: %{msg}
        ECR
    end

    it "fails if there is an isolate character" do
      expect_issue subject, <<-CRYSTAL, msg: isolate_msg
        x = "a#{isolate}b"
            # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if there is the last character of the range" do
      expect_issue subject, <<-CRYSTAL, msg: pop_isolate_msg
        x = "a#{pop_isolate}b"
            # ^ error: %{msg}
        CRYSTAL
    end

    it "fails if text follows the character after a space" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = 1 # a#{override} b
               # ^ error: %{msg}
        CRYSTAL
    end

    it "reports a line with several characters once, at the first one" do
      expect_issue subject, <<-CRYSTAL, msg: msg
        x = "a#{override}b#{isolate}c#{pop_isolate}d"
            # ^ error: %{msg}
        CRYSTAL
    end

    it "reports each line that has characters" do
      expect_issue subject, <<-CRYSTAL, msg: msg, isolate_msg: isolate_msg
        x = "#{override}#{isolate}"
           # ^ error: %{msg}
        y = "a#{isolate}b#{pop_isolate}"
            # ^ error: %{isolate_msg}
        CRYSTAL
    end
  end
end
