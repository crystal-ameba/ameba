require "../../../spec_helper"

private def it_reports_body(body, *, file = __FILE__, line = __LINE__)
  rule = Ameba::Rule::Style::GuardClause.new

  it "reports an issue if method body is if / unless without else", file, line do
    source = expect_issue rule, <<-CRYSTAL, file: file, line: line
      def func
        if something
      # ^^ error: Use a guard clause (`return unless something`) instead of wrapping the code inside a conditional expression
          #{body}
        end
      end

      def func
        unless something
      # ^^^^^^ error: Use a guard clause (`return if something`) instead of wrapping the code inside a conditional expression
          #{body}
        end
      end
      CRYSTAL

    expect_correction source, <<-CRYSTAL, file: file, line: line
      def func
        return unless something
          #{body}
       #{trailing_whitespace}
      end

      def func
        return if something
          #{body}
       #{trailing_whitespace}
      end
      CRYSTAL
  end

  it "reports an issue if method body ends with if / unless without else", file, line do
    source = expect_issue rule, <<-CRYSTAL, file: file, line: line
      def func
        test
        if something
      # ^^ error: Use a guard clause (`return unless something`) instead of wrapping the code inside a conditional expression
          #{body}
        end
      end

      def func
        test
        unless something
      # ^^^^^^ error: Use a guard clause (`return if something`) instead of wrapping the code inside a conditional expression
          #{body}
        end
      end
      CRYSTAL

    expect_correction source, <<-CRYSTAL, file: file, line: line
      def func
        test
        return unless something
          #{body}
       #{trailing_whitespace}
      end

      def func
        test
        return if something
          #{body}
       #{trailing_whitespace}
      end
      CRYSTAL
  end
end

private def it_reports_control_expression(kw, *, file = __FILE__, line = __LINE__)
  rule = Ameba::Rule::Style::GuardClause.new

  it "reports an issue with #{kw} in the if branch", file, line do
    source = expect_issue rule, <<-CRYSTAL, file: file, line: line
      def func
        if something
      # ^^ error: Use a guard clause (`#{kw} if something`) instead of wrapping the code inside a conditional expression
          #{kw}
        else
          puts "hello"
        end
      end
      CRYSTAL

    expect_no_corrections(source, file: file, line: line)
  end

  it "reports an issue with #{kw} in the else branch", file, line do
    source = expect_issue rule, <<-CRYSTAL, file: file, line: line
      def func
        if something
      # ^^ error: Use a guard clause (`#{kw} unless something`) instead of wrapping the code inside a conditional expression
        puts "hello"
        else
          #{kw}
        end
      end
      CRYSTAL

    expect_no_corrections(source, file: file, line: line)
  end

  it "doesn't report an issue if condition has multiple lines", file, line do
    expect_no_issues rule, <<-CRYSTAL, file: file, line: line
      def func
        if something &&
             something_else
          #{kw}
        else
          puts "hello"
        end
      end
      CRYSTAL
  end

  it "does not report an issue if #{kw} is inside elsif", file, line do
    expect_no_issues rule, <<-CRYSTAL, file: file, line: line
      def func
        if something
          a
        elsif something_else
          #{kw}
        end
      end
      CRYSTAL
  end

  it "does not report an issue if #{kw} is inside if..elsif..else..end", file, line do
    expect_no_issues rule, <<-CRYSTAL, file: file, line: line
      def func
        if something
          a
        elsif something_else
          b
        else
          #{kw}
        end
      end
      CRYSTAL
  end

  it "doesn't report an issue if control flow expr has multiple lines", file, line do
    expect_no_issues rule, <<-CRYSTAL, file: file, line: line
      def func
        if something
          #{kw} \\
                "blah blah blah" \\
                "blah blah blah"
        else
          puts "hello"
        end
      end
      CRYSTAL
  end

  it "reports an issue if non-control-flow branch has multiple lines", file, line do
    source = expect_issue rule, <<-CRYSTAL, file: file, line: line
      def func
        if something
      # ^^ error: Use a guard clause (`#{kw} if something`) instead of wrapping the code inside a conditional expression
          #{kw}
        else
          puts "hello" \\
               "blah blah blah"
        end
      end
      CRYSTAL

    expect_no_corrections(source, file: file, line: line)
  end
end

module Ameba::Rule::Style
  describe GuardClause do
    subject = GuardClause.new

    it_reports_body "work"
    it_reports_body "# TODO"

    it "does not report an issue if `else` branch is present but empty" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          if bar = foo
            puts bar
          else
            # nothing
          end
        end
        CRYSTAL
    end

    it "does not report an issue if body is if..elsif..end" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something
            a
          elsif something_else
            b
          end
        end
        CRYSTAL
    end

    it "doesn't report an issue if condition has multiple lines" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something &&
               something_else
            work
          end
        end

        def func
          unless something &&
                   something_else
            work
          end
        end
        CRYSTAL
    end

    it "accepts a method body that is if / unless with else" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something
            work
          else
            test
          end
        end

        def func
          unless something
            work
          else
            test
          end
        end
        CRYSTAL
    end

    it "accepts `|| raise` in the `then` branch" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something
            work || raise("message")
          else
            test
          end
        end
        CRYSTAL
    end

    it "accepts `|| raise` in the `else` branch" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something
            work
          else
            test || raise("message")
          end
        end
        CRYSTAL
    end

    it "accepts `&& return` in the `then` branch" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something
            work && return
          else
            test
          end
        end
        CRYSTAL
    end

    it "accepts `&& return` in the `else` branch" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something
            work
          else
            test && return
          end
        end
        CRYSTAL
    end

    it "accepts a method body that does not end with if / unless" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          if something
            work
          end
          test
        end

        def func
          unless something
            work
          end
          test
        end
        CRYSTAL
    end

    it "accepts a method body that is a modifier if / unless" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          work if something
        end

        def func
          work unless something
        end
        CRYSTAL
    end

    it "accepts a method with empty parentheses as its body" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          ()
        end
        CRYSTAL
    end

    it "does not report an issue when assigning the result of a guard condition with `else`" do
      expect_no_issues subject, <<-CRYSTAL
        def func
          result =
            if something
              work || raise("message")
            else
              test
            end
        end
        CRYSTAL
    end

    it_reports_control_expression "return"
    it_reports_control_expression "next"
    it_reports_control_expression "break"
    it_reports_control_expression %(raise "error")
    it_reports_control_expression %(raise "error", location)

    it "reports an issue for `raise` with named arguments only" do
      expect_issue subject, <<-CRYSTAL
        def func
          if something
        # ^^ error: Use a guard clause (`raise(message: "error") if something`) instead of [...]
            raise(message: "error")
          else
            work
          end
        end
        CRYSTAL
    end

    context "control expression with arguments in parentheses" do
      it "includes the closing parenthesis in the `then` branch example" do
        source = expect_issue subject, <<-CRYSTAL
          def func
            if something
          # ^^ error: Use a guard clause (`return(1) if something`) instead of [...]
              return(1)
            else
              work
            end
          end
          CRYSTAL

        expect_no_corrections source
      end

      it "includes the closing parenthesis in the `else` branch example" do
        expect_issue subject, <<-CRYSTAL
          def func
            if something
          # ^^ error: Use a guard clause (`return( 1, 2 ) unless something`) instead of [...]
              work
            else
              return( 1, 2 )
            end
          end
          CRYSTAL
      end

      it "accepts a short-circuited parenthesized return" do
        expect_no_issues subject, <<-CRYSTAL
          def func
            if something
              work || return(1)
            else
              test
            end
          end
          CRYSTAL
      end

      it "includes empty parentheses" do
        expect_issue subject, <<-CRYSTAL
          def func
            if something
          # ^^ error: Use a guard clause (`return() if something`) instead of [...]
              return()
            else
              work
            end
          end
          CRYSTAL
      end

      it "works with `next` and `break`" do
        expect_issue subject, <<-CRYSTAL
          foo do
            if something
          # ^^ error: Use a guard clause (`next(1) if something`) instead of [...]
              next(1)
            else
              work
            end

            if something
          # ^^ error: Use a guard clause (`break(1) if something`) instead of [...]
              break(1)
            else
              work
            end
          end
          CRYSTAL
      end

      it "doesn't report if the closing parenthesis is on another line" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            if something
              work
              work
            else
              return(1
              )
            end
          end

          def bar
            if something
              work || return(1 # comment
              )
            else
              work
            end
          end

          def baz
            if something
              work
            else
              return(1,
              )
            end
          end
          CRYSTAL
      end

      it "doesn't change examples of expressions in parentheses" do
        expect_issue subject, <<-CRYSTAL
          def func
            if something
          # ^^ error: Use a guard clause (`return (1) if something`) instead of [...]
              return (1)
            else
              work
            end
          end
          CRYSTAL
      end
    end

    context "method in module" do
      it "reports an issue for instance method" do
        source = expect_issue subject, <<-CRYSTAL
          module CopTest
            def test
              if something
            # ^^ error: Use a guard clause (`return unless something`) instead of [...]
                work
              end
            end
          end
          CRYSTAL

        expect_correction source, <<-CRYSTAL
          module CopTest
            def test
              return unless something
                work
             #{trailing_whitespace}
            end
          end
          CRYSTAL
      end

      it "reports an issue for singleton methods" do
        source = expect_issue subject, <<-CRYSTAL
          module CopTest
            def self.test
              if something && something_else
            # ^^ error: Use a guard clause (`return unless something && something_else`) instead of [...]
                work
              end
            end
          end
          CRYSTAL

        expect_correction source, <<-CRYSTAL
          module CopTest
            def self.test
              return unless something && something_else
                work
             #{trailing_whitespace}
            end
          end
          CRYSTAL
      end
    end

    context "negated conditions" do
      it "accepts a trailing `if` with a compound negated condition" do
        expect_no_issues subject, <<-CRYSTAL
          def func
            if a && !b
              work
            end
          end

          def func
            if a || !b
              work
            end
          end

          def func
            if a && (b || !c)
              work
            end
          end

          def func
            if (!a)
              work
            end
          end
          CRYSTAL
      end

      it "accepts `if ... else` when the `else` guard would produce `unless` with a compound negation" do
        expect_no_issues subject, <<-CRYSTAL
          def func
            if a && !b
              work
            else
              return
            end
          end
          CRYSTAL
      end

      it "reports `if ... else` when the `then` guard keeps `if` with a compound negation" do
        source = expect_issue subject, <<-CRYSTAL
          def func
            if a && !b
          # ^^ error: Use a guard clause (`return if a && !b`) instead of [...]
              return
            else
              work
            end
          end
          CRYSTAL

        expect_no_corrections source
      end

      it "falls through to `else` guard in `unless ... else` when `then` would keep a compound negation in `unless`" do
        source = expect_issue subject, <<-CRYSTAL
          def func
            unless a && !b
          # ^^^^^^ error: Use a guard clause (`return 1 if a && !b`) instead of [...]
              return
            else
              return 1
            end
          end

          def func
            if something
          # ^^ error: Use a guard clause (`return if something`) instead of [...]
              return
            else
              return 1
            end
          end
          CRYSTAL

        expect_no_corrections source
      end

      it "rewrites a trailing `if` with a top-level negation to `return if`" do
        source = expect_issue subject, <<-CRYSTAL
          def func
            if !something
          # ^^ error: Use a guard clause (`return if something`) instead of [...]
              work
            end
          end

          def func
            if !!something
          # ^^ error: Use a guard clause (`return if !something`) instead of [...]
              work
            end
          end

          def func
            if !(a || b)
          # ^^ error: Use a guard clause (`return if (a || b)`) instead of [...]
              work
            end
          end

          def func
            # café
            if !foo.!
          # ^^ error: Use a guard clause (`return if foo.!`) instead of [...]
              work
            end
          end
          CRYSTAL

        expect_correction source, <<-CRYSTAL
          def func
            return if something
              work
           #{trailing_whitespace}
          end

          def func
            return if !something
              work
           #{trailing_whitespace}
          end

          def func
            return if (a || b)
              work
           #{trailing_whitespace}
          end

          def func
            # café
            return if foo.!
              work
           #{trailing_whitespace}
          end
          CRYSTAL
      end

      it "reports and does not autocorrect a trailing `if` with postfix negation" do
        source = expect_issue subject, <<-CRYSTAL
          def func
            if foo.bar.!
          # ^^ error: Use a guard clause (`return if foo.bar`) instead of [...]
              work
            end
          end

          def func
            # café
            if (foo || bar).!
          # ^^ error: Use a guard clause (`return if (foo || bar)`) instead of [...]
              work
            end
          end
          CRYSTAL

        source.issues.none?(&.correctable?).should be_true
        expect_no_corrections source
      end

      it "suggests `if` when the `else` guard flips a top-level negated `if`" do
        source = expect_issue subject, <<-CRYSTAL
          def func
            if !something
          # ^^ error: Use a guard clause (`return if something`) instead of [...]
              work
            else
              return
            end
          end
          CRYSTAL

        expect_no_corrections source
      end

      it "suggests `if` when the `then` guard is in `unless` with a top-level negation" do
        source = expect_issue subject, <<-CRYSTAL
          def func
            unless !something
          # ^^^^^^ error: Use a guard clause (`return if something`) instead of [...]
              return
            else
              work
            end
          end
          CRYSTAL

        expect_no_corrections source
      end
    end

    context "trailing flow command without `else`" do
      it "accepts a trailing `if` or `unless` wrapping a single flow command" do
        expect_no_issues subject, <<-'CRYSTAL'
          def check_raise(a, b)
            if a != b
              raise ArgumentError.new("mismatch")
            end
          end

          def check_unless_raise(ok)
            unless ok
              raise "invalid"
            end
          end

          def check_multiline_raise(path)
            if bad?(path)
              raise ArgumentError.new(
                "invalid path: #{path}"
              )
            end
          end

          def check_return(done)
            if done
              return 1
            end
          end

          def check_exit(fatal)
            if fatal
              exit 1
            end
          end

          def check_process_exit(fatal)
            if fatal
              Process.exit(1)
            end
          end

          def check_abort(fatal)
            if fatal
              abort "fatal"
            end
          end
          CRYSTAL
      end

      it "still reports a multi-statement trailing `if` ending in `raise`" do
        source = expect_issue subject, <<-CRYSTAL
          def check(bad)
            if bad
          # ^^ error: Use a guard clause (`return unless bad`) instead of [...]
              log("bad")
              raise "bad"
            end
          end
          CRYSTAL

        expect_correction source, <<-CRYSTAL
          def check(bad)
            return unless bad
              log("bad")
              raise "bad"
           #{trailing_whitespace}
          end
          CRYSTAL
      end
    end
  end
end
