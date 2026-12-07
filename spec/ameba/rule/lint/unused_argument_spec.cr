require "../../../spec_helper"

module Ameba::Rule::Lint
  describe UnusedArgument do
    subject = UnusedArgument.new
    subject.ignore_defs = false

    it "doesn't report if arguments are used" do
      expect_no_issues subject, <<-CRYSTAL
        def method(a, b, c)
          a + b + c
        end

        3.times do |i|
          i + 1
        end

        -> (i : Int32) { i + 1 }
        CRYSTAL
    end

    it "reports if method argument is unused" do
      source = expect_issue subject, <<-CRYSTAL
        def method(foo, bar, baz : Symbol)
                           # ^^^^^^^^^^^^ error: Unused argument `baz`. [...]
          foo + bar
        end
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        def method(foo, bar, baz _baz : Symbol)
          foo + bar
        end
        CRYSTAL
    end

    it "keeps the external name of the method argument when correcting" do
      source = expect_issue subject, <<-CRYSTAL
        def method(*, foo, **opts)
                    # ^^^ error: Unused argument `foo`. [...]
                           # ^^^^ error: Unused argument `opts`. [...]
        end

        def other_method(*args)
                        # ^^^^ error: Unused argument `args`. [...]
        end
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        def method(*, foo _foo, **_opts)
        end

        def other_method(*_args)
        end
        CRYSTAL
    end

    it "reports if method argument with an external name is unused" do
      # https://github.com/crystal-lang/crystal/pull/17721
      {% if compare_versions(Crystal::VERSION, "1.23.0-dev") >= 0 %}
        source = expect_issue subject, <<-CRYSTAL
          def method(foo, bar baz : Symbol, "qux" quux)
                            # ^^^^^^^^^^^^ error: Unused argument `baz`. [...]
                                                # ^^^^ error: Unused argument `quux`. [...]
            foo
          end
          CRYSTAL

        expect_correction source, <<-CRYSTAL
          def method(foo, bar _baz : Symbol, "qux" _quux)
            foo
          end
          CRYSTAL
      {% else %}
        source = expect_issue subject, <<-CRYSTAL
          def method(foo, bar baz : Symbol, "qux" quux)
                        # ^ error: Unused argument `baz`. [...]
                                          # ^ error: Unused argument `quux`. [...]
            foo
          end
          CRYSTAL

        expect_no_corrections source
      {% end %}
    end

    it "reports if block argument is unused" do
      source = expect_issue subject, <<-CRYSTAL
        [1, 2].each_with_index do |foo, bar|
                                      # ^^^ error: Unused argument `bar`. [...]
          foo
        end
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        [1, 2].each_with_index do |foo, _|
          foo
        end
        CRYSTAL
    end

    it "reports if unpacked block argument is unused" do
      source = expect_issue subject, <<-CRYSTAL
        [{1, {2, 3}}].each do |(foo, (bar, *baz))|
                                          # ^^^ error: Unused argument `baz`. [...]
                              # ^^^ error: Unused argument `foo`. [...]
          bar
        end
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        [{1, {2, 3}}].each do |(_, (bar, *_))|
          bar
        end
        CRYSTAL
    end

    it "doesn't report if unpacked block arguments are used" do
      expect_no_issues subject, <<-CRYSTAL
        [{1, {2, 3}}].each do |(foo, (bar, *baz)), _qux|
          foo + bar + baz.sum
        end
        CRYSTAL
    end

    it "reports if proc argument is unused" do
      source = expect_issue subject, <<-CRYSTAL
        -> (foo : Int32, bar : String) do
                       # ^^^^^^^^^^^^ error: Unused argument `bar`. [...]
          foo += 1
        end
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        -> (foo : Int32, _bar : String) do
          foo += 1
        end
        CRYSTAL
    end

    it "reports multiple unused args" do
      source = expect_issue subject, <<-CRYSTAL
        def method(foo, bar, baz)
                 # ^^^ error: Unused argument `foo`. If it's necessary, use `_foo` as an argument name to indicate that it won't be used.
                      # ^^^ error: Unused argument `bar`. If it's necessary, use `_bar` as an argument name to [...]
                           # ^^^ error: Unused argument `baz`. If it's necessary, use `_baz` as an argument name to [...]
          nil
        end
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        def method(foo _foo, bar _bar, baz _baz)
          nil
        end
        CRYSTAL
    end

    it "doesn't report if it is an instance var argument" do
      expect_no_issues subject, <<-CRYSTAL
        class A
          def method(@name)
          end
        end
        CRYSTAL
    end

    it "doesn't report if a typed argument is used" do
      expect_no_issues subject, <<-CRYSTAL
        def method(x : Int32)
          3.times do
            puts x
          end
        end
        CRYSTAL
    end

    it "doesn't report if an argument with default value is used" do
      expect_no_issues subject, <<-CRYSTAL
        def method(x = 1)
          puts x
        end
        CRYSTAL
    end

    it "doesn't report if argument starts with a _" do
      expect_no_issues subject, <<-CRYSTAL
        def method(_x)
        end
        CRYSTAL
    end

    it "doesn't report if it is a block and used" do
      expect_no_issues subject, <<-CRYSTAL
        def method(&block)
          block.call
        end
        CRYSTAL
    end

    it "doesn't report if block arg is not used" do
      expect_no_issues subject, <<-CRYSTAL
        def method(&block)
        end
        CRYSTAL
    end

    it "doesn't report if unused and there is yield" do
      expect_no_issues subject, <<-CRYSTAL
        def method(&block)
          yield 1
        end
        CRYSTAL
    end

    it "doesn't report if it's an anonymous block" do
      expect_no_issues subject, <<-CRYSTAL
        def method(&)
          yield 1
        end
        CRYSTAL
    end

    it "doesn't report if variable is referenced implicitly" do
      expect_no_issues subject, <<-CRYSTAL
        class Bar < Foo
          def method(a, b)
            super
          end
        end
        CRYSTAL
    end

    it "doesn't report if arg if referenced in case" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(a)
          case a
          when /foo/
          end
        end
        CRYSTAL
    end

    it "doesn't report if enum in a record" do
      expect_no_issues subject, <<-CRYSTAL
        class Class
          record Record do
            enum Enum
              CONSTANT
            end
          end
        end
        CRYSTAL
    end

    context "super" do
      it "doesn't report if variable is referenced implicitly within a block" do
        expect_no_issues subject, <<-CRYSTAL
          class Bar < Foo
            def method(a, b)
              [1].each { super }
              -> { previous_def }
            end
          end
          CRYSTAL
      end

      it "reports if variable is not referenced by super with empty parentheses" do
        expect_issue subject, <<-CRYSTAL
          class Bar < Foo
            def method(foo)
                     # ^^^ error: Unused argument `foo`. [...]
              super()
            end

            def other_method(foo)
                           # ^^^ error: Unused argument `foo`. [...]
              previous_def()
            end
          end
          CRYSTAL
      end

      it "reports if variable is not referenced implicitly by super" do
        source = expect_issue subject, <<-CRYSTAL
          class Bar < Foo
            def method(foo, bar)
                          # ^^^ error: Unused argument `bar`. [...]
              super foo
            end
          end
          CRYSTAL

        expect_correction source, <<-CRYSTAL
          class Bar < Foo
            def method(foo, bar _bar)
              super foo
            end
          end
          CRYSTAL
      end
    end

    context "macro" do
      it "reports if the argument name is only a part of an identifier used in a macro" do
        expect_issue subject, <<-CRYSTAL
          [{1, 2}].each { |a, b| puts a }
                            # ^ error: Unused argument `b`. If it's necessary, use `_` as an argument name to indicate that it won't be used.

          macro foo(&blk)
            {{ blk }}
          end
          CRYSTAL
      end

      it "doesn't report if it is a used macro argument" do
        expect_no_issues subject, <<-CRYSTAL
          macro my_macro(arg)
            {% arg %}
          end
          CRYSTAL
      end

      it "doesn't report if it is a used macro block argument" do
        expect_no_issues subject, <<-CRYSTAL
          macro my_macro(&block)
            {% block %}
          end
          CRYSTAL
      end

      it "doesn't report used macro args with equal names in record" do
        expect_no_issues subject, <<-CRYSTAL
          record X do
            macro foo(a, b)
              {{ a }} + {{ b }}
            end

            macro bar(a, b, c)
              {{ a }} + {{ b }} + {{ c }}
            end
          end
          CRYSTAL
      end

      it "reports unused block args referenced in a macro code of a different method" do
        expect_issue subject, <<-CRYSTAL
          def foo
            [1].each_with_index { |a, i| puts a }
                                    # ^ error: Unused argument `i`. [...]
          end

          def bar
            {% for i in 1..2 %}
              puts {{ i }}
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a macro defined in an outer scope" do
        expect_no_issues subject, <<-CRYSTAL
          macro print_i
            puts i
          end

          def foo
            [1].each_with_index { |a, i| print_i; puts a }
          end
          CRYSTAL
      end

      it "doesn't report block args referenced after a division operator in a macro" do
        expect_no_issues subject, <<-CRYSTAL
          [3].each do |divisor|
            numerator = 12
            {% begin %}
              puts numerator /divisor
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a macro with an interpolated name" do
        expect_no_issues subject, <<-CRYSTAL
          {% for name in %w[emit] %}
            macro {{ name.id }}
              puts value
            end
          {% end %}

          [42].each do |value|
            emit
          end
          CRYSTAL
      end

      it "doesn't report block args referenced after a skipped macro branch" do
        expect_no_issues subject, <<-CRYSTAL
          macro emit
            {% if false %}
              # dangling comment{% end %}puts value
          end

          [42].each do |value|
            emit
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a macro defined after a skipped macro branch" do
        expect_no_issues subject, <<-CRYSTAL
          {% for name in %w[emit] %}
            {% if false %}# dangling comment{% end %}macro {{ name.id }}
              puts value
            end
          {% end %}

          [42].each do |value|
            emit
          end
          CRYSTAL
      end

      it "doesn't report block args referenced after a skipped macro loop" do
        expect_no_issues subject, <<-CRYSTAL
          macro emit
            {% for x in [] of Nil %}
              # dangling comment{% end %}puts value
          end

          [42].each do |value|
            emit
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a regex interpolation in a macro" do
        expect_no_issues subject, <<-'CRYSTAL'
          [6].each do |value|
            {% begin %}
              puts /a#{value}b/
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a multiline regex interpolation in a macro" do
        expect_no_issues subject, <<-'CRYSTAL'
          [6].each do |value|
            {% begin %}
              puts /prefix
              #{value}/
            {% end %}
          end
          CRYSTAL
      end

      it "reports unused block args if a method named `macro` references a local variable" do
        expect_issue subject, <<-CRYSTAL
          {% begin %}
            def macro {% if true %}{% end %}
              value = 1
              puts value
            end
          {% end %}

          [6].each do |value|
                     # ^^^^^ error: Unused argument `value`. [...]
          end
          CRYSTAL
      end

      it "reports unused block args if a method named `macro` with blanks after `def` references a local variable" do
        expect_issue subject, <<-CRYSTAL
          {% begin %}
            def  macro {% if true %}{% end %}
              value = 1
              puts value
            end
          {% end %}

          [6].each do |value|
                     # ^^^^^ error: Unused argument `value`. [...]
          end
          CRYSTAL
      end

      it "reports unused block args commented out by a macro branch with a literal condition" do
        expect_issue subject, <<-CRYSTAL
          [6].each do |value|
                     # ^^^^^ error: Unused argument `value`. [...]
            {% begin %}
              {% if 1 %}# hidden{% end %}puts value
            {% end %}
          end
          CRYSTAL
      end

      it "reports unused block args commented out by a macro loop over a literal" do
        expect_issue subject, <<-CRYSTAL
          [6].each do |value|
                     # ^^^^^ error: Unused argument `value`. [...]
            {% begin %}
              {% for i in [0] %}# hidden{% end %}puts value
            {% end %}
          end
          CRYSTAL
      end

      it "reports unused block args following a skipped macro branch with many lexical states" do
        branches = (0...7).join { |i| "{% if flag?(:foo) %}; puts <<-H#{i}{% end %}" }

        expect_issue subject, <<-CRYSTAL
          [6].each do |value|
                     # ^^^^^ error: Unused argument `value`. [...]
            {% begin %}
              {% if false %}#{branches}{% end %} nil
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a regex interpolation followed by a macro expression" do
        expect_no_issues subject, <<-'CRYSTAL'
          [6].each do |value|
            {% begin %}
              puts /a#{value}{{ "b" }}/
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a regex interpolation following a macro expression" do
        expect_no_issues subject, <<-'CRYSTAL'
          [6].each do |value|
            {% begin %}
              case "a6"
              when /{{ "a" }}#{value}/ then puts 1
              end
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in a percent literal following a macro control in a macro" do
        expect_no_issues subject, <<-'CRYSTAL'
          [6].each do |value|
            {% begin %}
              puts{% if true %}{% end %} %r{a#{value}}
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report block args referenced in an ambiguous regex interpolation in a macro" do
        expect_no_issues subject, <<-'CRYSTAL'
          [6].each do |value|
            {% begin %}
              puts /a#{value} / if true
            {% end %}
          end
          CRYSTAL
      end

      it "reports unused block args following many skipped macro branches" do
        branches = (0...16).join { |i| "{% if false %}; puts <<-H#{i}{% end %}" }

        expect_issue subject, <<-CRYSTAL
          [0].each do |unused|
                     # ^^^^^^ error: Unused argument `unused`. [...]
          {% begin %}nil#{branches}
          {% end %}
          end
          CRYSTAL
      end

      it "doesn't report used args in macro literals" do
        expect_no_issues subject, <<-CRYSTAL
          def print(f : Array(U)) forall U
            f.size.times do |i|
              {% if U == Float64 %}
                puts f[i].round(3)
              {% else %}
                puts f[i]
              {% end %}
            end
          end
          CRYSTAL
      end
    end

    context "properties" do
      describe "#ignore_defs" do
        it "lets the rule to ignore def scopes if true" do
          rule = subject.class.new
          rule.ignore_defs = true

          expect_no_issues rule, <<-CRYSTAL
            def method(foo)
            end
            CRYSTAL
        end

        it "lets the rule not to ignore def scopes if false" do
          rule = subject.class.new
          rule.ignore_defs = false

          expect_issue rule, <<-CRYSTAL
            def method(foo)
                     # ^^^ error: Unused argument `foo`. [...]
            end
            CRYSTAL
        end
      end

      context "#ignore_blocks" do
        it "lets the rule to ignore block scopes if true" do
          rule = subject.class.new
          rule.ignore_blocks = true

          expect_no_issues rule, <<-CRYSTAL
            3.times { |idx| puts "yo!" }
            CRYSTAL
        end

        it "lets the rule not to ignore block scopes if false" do
          rule = subject.class.new
          rule.ignore_blocks = false

          expect_issue rule, <<-CRYSTAL
            3.times { |idx| puts "yo!" }
                     # ^^^ error: Unused argument `idx`. [...]
            CRYSTAL
        end
      end

      context "#ignore_procs" do
        it "lets the rule to ignore proc scopes if true" do
          rule = subject.class.new
          rule.ignore_procs = true

          expect_no_issues rule, <<-CRYSTAL
            -> (foo : Int32) { }
            CRYSTAL
        end

        it "lets the rule not to ignore proc scopes if false" do
          rule = subject.class.new
          rule.ignore_procs = false

          expect_issue rule, <<-CRYSTAL
            -> (foo : Int32) { }
              # ^^^^^^^^^^^ error: Unused argument `foo`. [...]
            CRYSTAL
        end
      end
    end
  end
end
