require "../../../spec_helper"

module Ameba::Rule::Lint
  describe UselessAssign do
    subject = UselessAssign.new

    it "does not report used assignments" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          foo = 2
          foo
        end
        CRYSTAL
    end

    it "reports a useless assignment in a method" do
      expect_issue subject, <<-CRYSTAL
        def method
          foo = 2
        # ^^^ error: Useless assignment to variable `foo`
        end
        CRYSTAL
    end

    it "reports a useless assignment in a proc" do
      expect_issue subject, <<-CRYSTAL
        -> {
          foo = 2
        # ^^^ error: Useless assignment to variable `foo`
        }
        CRYSTAL
    end

    it "reports a useless assignment in a proc passed as an argument to a call" do
      expect_issue subject, <<-CRYSTAL
        foo -> {
          bar = 1
        # ^^^ error: Useless assignment to variable `bar`
        }
        CRYSTAL
    end

    it "reports a useless assignment in a proc passed as a named argument to a call" do
      expect_issue subject, <<-CRYSTAL
        foo bar: -> {
          baz = 1
        # ^^^ error: Useless assignment to variable `baz`
        }
        CRYSTAL
    end

    it "reports a useless assignment nested within an argument to a call" do
      expect_issue subject, <<-CRYSTAL
        foo Proc(Nil).new do
          bar %w[foo bar].map do |v|
            baz = 1
          # ^^^ error: Useless assignment to variable `baz`
          end
        end
        CRYSTAL
    end

    it "reports a useless assignment nested within an argument to a call (2)" do
      expect_issue subject, <<-CRYSTAL
        foo Proc(Nil).new do
          bar(%w[foo bar].map do |v|
            baz = 1
          # ^^^ error: Useless assignment to variable `baz`
          end)
        end
        CRYSTAL
    end

    it "reports a useless assignment in a block" do
      expect_issue subject, <<-CRYSTAL
        def method
          3.times do
            foo = 1
          # ^^^ error: Useless assignment to variable `foo`
          end
        end
        CRYSTAL
    end

    it "reports a useless assignment in a proc inside def" do
      expect_issue subject, <<-CRYSTAL
        def method
          -> {
            foo = 2
          # ^^^ error: Useless assignment to variable `foo`
          }
        end
        CRYSTAL
    end

    it "does not report ignored assignments" do
      expect_no_issues subject, <<-CRYSTAL
        payload, _header = decode
        puts payload
        CRYSTAL
    end

    it "reports a useless assignment in a proc inside a block" do
      expect_issue subject, <<-CRYSTAL
        def method
          3.times do
            -> {
              foo = 2
            # ^^^ error: Useless assignment to variable `foo`
            }
          end
        end
        CRYSTAL
    end

    it "does not report if variable is used by bare super" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(bar)
          bar = super
          bar
        end
        CRYSTAL
    end

    it "does not report if variable is used by bare previous_def" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(bar)
          bar = previous_def
          bar
        end
        CRYSTAL
    end

    it "reports if variable is not used by a call to a global method" do
      expect_issue subject, <<-CRYSTAL
        def foo(bar)
          bar = 1
        # ^^^ error: Useless assignment to variable `bar`
          ::super
        end

        def baz(bar)
          bar = 1
        # ^^^ error: Useless assignment to variable `bar`
          ::previous_def
        end
        CRYSTAL
    end

    it "does not report if variable is used by bare super in a block" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(bar)
          bar = 1
          [1].each { super }
        end
        CRYSTAL
    end

    context "inner scopes" do
      it "reports if variable is reassigned before being referenced in a block" do
        expect_issue subject, <<-CRYSTAL
          def foo
            a = 1
          # ^ error: Useless assignment to variable `a`
            a = 2
            [1].each { puts a }
          end

          def bar
            a = 1
          # ^ error: Useless assignment to variable `a`
            a = 2
            spawn { puts a }
          end
          CRYSTAL
      end

      it "doesn't report if variable is reassigned after being referenced in a block" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            a = 1
            on_event { puts a }
            a = 2
          end

          def bar
            a = 1
            callback = -> { puts a }
            a = 2
            callback.call
          end

          def baz
            callbacks = [] of ->
            while rand > 0.5
              a = 1
              callbacks << -> { puts a }
              a = 2
            end
            callbacks
          end
          CRYSTAL
      end

      it "doesn't report if variable is reassigned within a block" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            a = 1
            [1].each { a = 2 }
            puts a
          end
          CRYSTAL
      end
    end

    context "pointers" do
      it "does not report if variable is reassigned after its address is taken" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            a = 1
            ptr = pointerof(a)
            a = 2
            ptr.value
          end

          def bar
            ptr = Pointer(Int32).null
            a = 0
            while rand > 0.5
              ptr = pointerof(a)
              a = 1
            end
            ptr.value
          end
          CRYSTAL
      end

      it "reports if variable is reassigned before its address is taken" do
        expect_issue subject, <<-CRYSTAL
          def foo
            a = 1
          # ^ error: Useless assignment to variable `a`
            a = 2
            ptr = pointerof(a)
            ptr.value
          end
          CRYSTAL
      end
    end

    it "reports useless assignment before super with explicit args" do
      expect_issue subject, <<-CRYSTAL
        def foo(bar)
          baz = 1
        # ^^^ error: Useless assignment to variable `baz`
          super(42)
        end
        CRYSTAL
    end

    it "does not report assignment in a class body to a top level variable read afterwards" do
      expect_no_issues subject, <<-CRYSTAL
        x = 1
        puts x

        class Foo
          x = 2
        end

        puts x
        CRYSTAL
    end

    it "does not report useless assignment of instance var" do
      expect_no_issues subject, <<-CRYSTAL
        class Cls
          def initialize(@name)
          end
        end
        CRYSTAL
    end

    it "does not report if assignment used in the inner block scope" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          var = true
          3.times { var = false }
        end
        CRYSTAL
    end

    it "reports if assigned is not referenced in the inner block scope" do
      expect_issue subject, <<-CRYSTAL
        def method
          var = true
        # ^^^ error: Useless assignment to variable `var`
          3.times {}
        end
        CRYSTAL
    end

    it "doesn't report if assignment in referenced in inner block" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          two = true

          3.times do
            mutex.synchronize do
              two = 2
            end
          end

          two.should be_true
        end
        CRYSTAL
    end

    it "reports if first assignment is useless" do
      expect_issue subject, <<-CRYSTAL
        def method
          var = true
        # ^^^ error: Useless assignment to variable `var`
          var = false
          var
        end
        CRYSTAL
    end

    it "reports if variable reassigned and not used" do
      expect_issue subject, <<-CRYSTAL
        def method
          var = true
        # ^^^ error: Useless assignment to variable `var`
          var = false
        # ^^^ error: Useless assignment to variable `var`
        end
        CRYSTAL
    end

    it "does not report if variable used in a condition" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          a = 1
          if a
            nil
          end
        end
        CRYSTAL
    end

    it "reports second assignment as useless" do
      expect_issue subject, <<-CRYSTAL
        def method
          a = 1
          a = a + 1
        # ^ error: Useless assignment to variable `a`
        end
        CRYSTAL
    end

    it "does not report if variable is referenced in other assignment" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          if f = get_something
            @f = f
          end
        end
        CRYSTAL
    end

    it "does not report if variable is referenced in a setter" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          foo = 2
          table[foo] ||= "bar"
        end
        CRYSTAL
    end

    it "does not report if variable is reassigned but not referenced" do
      expect_issue subject, <<-CRYSTAL
        def method
          foo = 1
          puts foo
          foo = 2
        # ^^^ error: Useless assignment to variable `foo`
        end
        CRYSTAL
    end

    it "does not report if variable is referenced in a call" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          if f = FORMATTER
            @formatter = f.new
          end
        end
        CRYSTAL
    end

    it "does not report if a setter is invoked with operator assignment" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          obj = {} of Symbol => Int32
          obj[:name] = 3
        end
        CRYSTAL
    end

    context "block unpacking" do
      it "does not report if the first arg is transformed and not used" do
        expect_no_issues subject, <<-CRYSTAL
          collection.each do |(a, b)|
            puts b
          end
          CRYSTAL
      end

      it "does not report if the second arg is transformed and not used" do
        expect_no_issues subject, <<-CRYSTAL
          collection.each do |(a, b)|
            puts a
          end
          CRYSTAL
      end

      it "does not report if all transformed args are not used in a block" do
        expect_no_issues subject, <<-CRYSTAL
          collection.each do |(foo, bar), (baz, _qux), index, object|
          end
          CRYSTAL
      end
    end

    it "does not report if assignment is referenced in a proc" do
      expect_no_issues subject, <<-CRYSTAL
        def method
          called = false
          -> { called = true }
          called
        end
        CRYSTAL
    end

    it "reports if variable is shadowed in inner scope" do
      expect_issue subject, <<-CRYSTAL
        def method
          i = 1
        # ^ error: Useless assignment to variable `i`
          3.times do |i|
            i + 1
          end
        end
        CRYSTAL
    end

    it "does not report if parameter is referenced after the branch" do
      expect_no_issues subject, <<-CRYSTAL
        def method(param)
          3.times do
            param = 3
          end
          param
        end
        CRYSTAL
    end

    describe "is aware of separate variable scopes (#623)" do
      it "def" do
        expect_issue subject, <<-CRYSTAL
          x = 1

          def bar
            x = 2
          # ^ error: Useless assignment to variable `x`
          end

          puts x
          CRYSTAL
      end

      it "fun" do
        expect_issue subject, <<-CRYSTAL
          x = 1

          fun bar
            x = 2
          # ^ error: Useless assignment to variable `x`
          end

          puts x
          CRYSTAL
      end

      it "macro" do
        expect_no_issues subject, <<-CRYSTAL
          x = 1

          macro bar
            x = 2
          end

          puts x
          CRYSTAL
      end

      context "assigns" do
        it "does not report outer variable used after const initializer (#632)" do
          expect_no_issues subject, <<-CRYSTAL
            x = 1
            BAR = begin
              42
            end
            puts x
            CRYSTAL
        end

        it "path" do
          expect_issue subject, <<-CRYSTAL
            x = 1

            BAR = begin
              x = 2
            # ^ error: Useless assignment to variable `x`
            end

            puts x
            CRYSTAL
        end

        it "ivar" do
          expect_issue subject, <<-CRYSTAL
            class Foo
              x = 1

              @bar = begin
                x = 2
              # ^ error: Useless assignment to variable `x`
              end

              puts x
            end
            CRYSTAL
        end

        it "ivar in def" do
          expect_issue subject, <<-CRYSTAL
            class Foo
              def foo
                x = 1
              # ^ error: Useless assignment to variable `x`

                @bar = begin
                  x = 2
                end

                puts x
              end
            end
            CRYSTAL
        end

        it "cvar" do
          expect_issue subject, <<-CRYSTAL
            class Foo
              x = 1

              @@bar = begin
                x = 2
              # ^ error: Useless assignment to variable `x`
              end

              puts x
            end
            CRYSTAL
        end

        it "cvar in def" do
          expect_issue subject, <<-CRYSTAL
            class Foo
              def foo
                x = 1
              # ^ error: Useless assignment to variable `x`

                @@bar = begin
                  x = 2
                end

                puts x
              end
            end
            CRYSTAL
        end

        it "does not report inner variable used within initializer" do
          expect_no_issues subject, <<-CRYSTAL
            BAR = begin
              x = 2
              x + 1
            end
            CRYSTAL
        end

        it "path in class body" do
          expect_issue subject, <<-CRYSTAL
            class Foo
              x = 1

              BAR = begin
                x = 2
              # ^ error: Useless assignment to variable `x`
              end

              puts x
            end
            CRYSTAL
        end

        it "does not report unrelated variables" do
          expect_issue subject, <<-CRYSTAL
            x = 1
            y = 2

            BAR = begin
              x = 3
            # ^ error: Useless assignment to variable `x`
            end

            puts x
            puts y
            CRYSTAL
        end

        it "ivar type declaration in class body" do
          expect_issue subject, <<-CRYSTAL
            class Foo
              x = 1
            # ^ error: Useless assignment to variable `x`

              @bar : Int32 = begin
                x = 2
                x
              end
            end
            CRYSTAL
        end

        it "cvar op-assign" do
          expect_issue subject, <<-CRYSTAL
            class Foo
              x = 1

              @@bar ||= begin
                x = 2
              # ^ error: Useless assignment to variable `x`
              end

              puts x
            end
            CRYSTAL
        end
      end
    end

    context "op assigns" do
      it "does not report if variable is referenced below the op assign" do
        expect_no_issues subject, <<-CRYSTAL
          def method
            a = 1
            a += 1
            a
          end
          CRYSTAL
      end

      it "does not report if variable is referenced in op assign few times" do
        expect_no_issues subject, <<-CRYSTAL
          def method
            a = 1
            a += 1
            a += 1
            a = a + 1
            a
          end
          CRYSTAL
      end

      it "reports if variable is not referenced below the op assign" do
        expect_issue subject, <<-CRYSTAL
          def method
            a = 1
            a += 1
          # ^ error: Useless assignment to variable `a`
          end
          CRYSTAL
      end
    end

    context "multi assigns" do
      it "does not report if all assigns are referenced" do
        expect_no_issues subject, <<-CRYSTAL
          def method
            a, b = {1, 2}
            a + b
          end
          CRYSTAL
      end

      it "reports if one assign is not referenced" do
        expect_issue subject, <<-CRYSTAL
          def method
            a, b = {1, 2}
             # ^ error: Useless assignment to variable `b`
            a
          end
          CRYSTAL
      end

      it "reports if both assigns are reassigned and useless" do
        expect_issue subject, <<-CRYSTAL
          def method
            a, b = {1, 2}
          # ^ error: Useless assignment to variable `a`
             # ^ error: Useless assignment to variable `b`
            a, b = {3, 4}
          # ^ error: Useless assignment to variable `a`
             # ^ error: Useless assignment to variable `b`
          end
          CRYSTAL
      end

      it "reports if a splat assign is not referenced" do
        expect_issue subject, <<-CRYSTAL
          def method
            a, *b = 1, 2, 3
              # ^ error: Useless assignment to variable `b`
            a
          end
          CRYSTAL
      end

      it "reports if a splat assign is reassigned before being referenced" do
        expect_issue subject, <<-CRYSTAL
          def method
            a, *b = 1, 2, 3
              # ^ error: Useless assignment to variable `b`
            b = [] of Int32
            a + b.size
          end
          CRYSTAL
      end

      it "does not report if a splat assign is referenced" do
        expect_no_issues subject, <<-CRYSTAL
          def method
            a, *b = 1, 2, 3
            a + b.size
          end
          CRYSTAL
      end

      it "reports if both assigns are not referenced" do
        expect_issue subject, <<-CRYSTAL
          def method
            a, b = {1, 2}
          # ^ error: Useless assignment to variable `a`
             # ^ error: Useless assignment to variable `b`
          end
          CRYSTAL
      end
    end

    context "top level" do
      it "reports if assignment is not referenced" do
        expect_issue subject, <<-CRYSTAL
          a = 1
          # ^{} error: Useless assignment to variable `a`
          a = 2
          # ^{} error: Useless assignment to variable `a`
          CRYSTAL
      end

      it "doesn't report if assignments are referenced" do
        expect_no_issues subject, <<-CRYSTAL
          a = 1
          a += 1
          a

          b, c = {1, 2}
          b
          c
          CRYSTAL
      end

      it "doesn't report if assignment is captured by block" do
        expect_no_issues subject, <<-CRYSTAL
          a = 1

          3.times do
            a = 2
          end
          CRYSTAL
      end

      it "doesn't report if assignment initialized and captured by block" do
        expect_no_issues subject, <<-CRYSTAL
          a : String? = nil

          1.times do
            a = "Fotis"
          end
          CRYSTAL
      end

      it "doesn't report record declaration" do
        expect_no_issues subject, <<-CRYSTAL
          record Foo, foo : String
          record Foo, foo = "foo"
          CRYSTAL
      end

      it "doesn't report record declarations (generics)" do
        expect_no_issues subject, <<-CRYSTAL
          record Foo(T), foo : T
          record Foo(T), foo = T.new
          CRYSTAL
      end

      it "doesn't report type declaration as a call argument" do
        expect_no_issues subject, <<-CRYSTAL
          foo Foo(T), foo : T
          foo Foo, foo : Nil
          foo foo : String
          foo foo : String, bar : Int32?, baz : Bool
          foo bar : String = ""
          foo bar : String = baz
          foo bar = baz
          foo bar = ""
          CRYSTAL
      end

      it "doesn't report if variable is used in a value of type declaration as a call argument" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            baz = 1
            bar bar : Int32 = baz
          end
          CRYSTAL
      end

      it "doesn't report if variable is used inside an array literal in a call" do
        expect_no_issues subject, <<-CRYSTAL
          def method
            source = get_source
            run([source])
          end
          CRYSTAL
      end

      it "doesn't report special variables like $~" do
        expect_no_issues subject, <<-CRYSTAL
          class Regex
            def ===(other)
              value = self === other.raw
              $~ = $~
              value
            end
          end
          CRYSTAL
      end

      it "doesn't report accessor declarations" do
        accessor_macros = %w[setter class_setter]
        %w[getter class_getter property class_property].each do |name|
          accessor_macros << name
          accessor_macros << "#{name}?"
          accessor_macros << "#{name}!"
        end
        accessor_macros.each do |accessor|
          expect_no_issues subject, <<-CRYSTAL
            class Foo
              #{accessor} foo : String?
              #{accessor} bar = "bar"
            end
            CRYSTAL
        end
      end

      it "does not report if assignment is referenced after the record declaration" do
        expect_no_issues subject, <<-CRYSTAL
          foo = 2
          record Bar, foo = 3 # foo = 3 is not parsed as assignment
          puts foo
          CRYSTAL
      end

      it "reports if assignment is not referenced after the record declaration" do
        expect_issue subject, <<-CRYSTAL
          foo = 2
          # ^ error: Useless assignment to variable `foo`
          record Bar, foo = 3
          CRYSTAL
      end

      it "doesn't report if type declaration assigned inside module and referenced" do
        expect_no_issues subject, <<-CRYSTAL
          module A
            foo : String? = "foo"

            bar do
              foo = "bar"
            end

            p foo
          end
          CRYSTAL
      end

      it "reports if type declaration assigned inside class" do
        expect_issue subject, <<-CRYSTAL
          class A
            foo : String? = "foo"
          # ^^^ error: Useless assignment to variable `foo`

            def method
              foo = "bar"
            # ^^^ error: Useless assignment to variable `foo`
            end
          end
          CRYSTAL
      end
    end

    context "branching" do
      context "if-then-else" do
        it "reports initial assignment as dead when overwritten in all branches" do
          expect_issue subject, <<-CRYSTAL
            def method
              a = 0
            # ^ error: Useless assignment to variable `a`
              if something
                a = 1
              else
                a = 2
              end
              a
            end
            CRYSTAL
        end

        it "doesn't report if assignment is in one branch" do
          expect_no_issues subject, <<-CRYSTAL
            def method
              a = 0
              if something
                a = 1
              else
                nil
              end
              a
            end
            CRYSTAL
        end

        it "doesn't report if assignment is in one line branch" do
          expect_no_issues subject, <<-CRYSTAL
            def method
              a = 0
              a = 1 if something
              a
            end
            CRYSTAL
        end

        it "doesn't report if assignment is referenced within a method call" do
          expect_no_issues subject, <<-CRYSTAL
            if v = rand
              puts(v = 1)
            end
            v
            CRYSTAL

          expect_no_issues subject, <<-CRYSTAL
            puts v = 1 unless v = rand
            v
            CRYSTAL
        end

        it "reports if assignment is useless in the branch" do
          expect_issue subject, <<-CRYSTAL
            def method(a)
              if a
                a = 2
              # ^ error: Useless assignment to variable `a`
              end
            end
            CRYSTAL
        end

        it "reports if only last assignment is referenced in a branch" do
          expect_issue subject, <<-CRYSTAL
            def method(a)
              a = 1
              if a
                a = 2
              # ^ error: Useless assignment to variable `a`
                a = 3
              end
              a
            end
            CRYSTAL
        end

        it "does not report of assignments are referenced in all branches" do
          expect_no_issues subject, <<-CRYSTAL
            def method
              if matches
                matches = owner.lookup_matches signature
              else
                matches = owner.lookup_matches signature
              end
              matches
            end
            CRYSTAL
        end

        it "reports initial assignment as dead when overwritten in all branches" do
          expect_issue subject, <<-CRYSTAL
            def method
              has_newline = false
            # ^^^^^^^^^^^ error: Useless assignment to variable `has_newline`

              if something
                do_something unless false
                has_newline = false
              else
                do_something if true
                has_newline = true
              end

              has_newline
            end
            CRYSTAL
        end
      end

      context "unless-then-else" do
        it "reports initial assignment as dead when overwritten in all branches" do
          expect_issue subject, <<-CRYSTAL
            def method
              a = 0
            # ^ error: Useless assignment to variable `a`
              unless something
                a = 1
              else
                a = 2
              end
              a
            end
            CRYSTAL
        end

        it "reports if there is a useless assignment in a branch" do
          expect_issue subject, <<-CRYSTAL
            def method
              a = 0
            # ^ error: Useless assignment to variable `a`
              unless something
                a = 1
              # ^ error: Useless assignment to variable `a`
                a = 2
              else
                a = 2
              end
              a
            end
            CRYSTAL
        end
      end

      context "case" do
        context "when" do
          it "does not report if assignment is referenced" do
            expect_no_issues subject, <<-CRYSTAL
              def method(a)
                case
                when a = foo
                when a = bar
                end
                puts a
              end
              CRYSTAL
          end

          it "reports if assignment is useless" do
            expect_issue subject, <<-CRYSTAL
              def method(a)
                case
                when a = foo
                   # ^ error: Useless assignment to variable `a`
                when a = bar
                   # ^ error: Useless assignment to variable `a`
                end
              end
              CRYSTAL
          end
        end

        it "does not report if assignment is referenced" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              case a
              when /foo/
                a = 1
              when /bar/
                a = 2
              end
              puts a
            end
            CRYSTAL
        end

        it "reports if assignment is useless" do
          expect_issue subject, <<-CRYSTAL
            def method(a)
              case a
              when /foo/
                a = 1
              # ^ error: Useless assignment to variable `a`
              when /bar/
                a = 2
              # ^ error: Useless assignment to variable `a`
              end
            end
            CRYSTAL
        end

        it "doesn't report if assignment is referenced in cond" do
          expect_no_issues subject, <<-CRYSTAL
            def method
              a = 2
              case a
              when /foo/
              end
            end
            CRYSTAL
        end
      end

      context "select" do
        context "when" do
          it "does not report if assignment is referenced" do
            expect_no_issues subject, <<-CRYSTAL
              def method(a)
                select
                when a = foo
                when a = bar
                end
                puts a
              end
              CRYSTAL
          end

          it "reports if assignment is useless" do
            expect_issue subject, <<-CRYSTAL
              def method(a)
                select
                when a = foo
                   # ^ error: Useless assignment to variable `a`
                when a = bar
                   # ^ error: Useless assignment to variable `a`
                end
              end
              CRYSTAL
          end
        end
      end

      context "binary operator" do
        it "does not report if assignment is referenced" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              (a = 1) && (b = 1)
              a + b
            end
            CRYSTAL
        end

        it "reports if assignment is useless" do
          expect_issue subject, <<-CRYSTAL
            def method(a)
              (a = 1) || (b = 1)
                        # ^ error: Useless assignment to variable `b`
              a
            end
            CRYSTAL
        end
      end

      context "while" do
        it "does not report if assignment is referenced" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              while a < 10
                a = a + 1
              end
              a
            end
            CRYSTAL
        end

        it "reports if assignment is useless" do
          expect_issue subject, <<-CRYSTAL
            def method(a)
              while a < 10
                b = a
              # ^ error: Useless assignment to variable `b`
              end
            end
            CRYSTAL
        end

        it "does not report if assignment is referenced in a loop" do
          expect_no_issues subject, <<-CRYSTAL
            def method
              a = 3
              result = 0

              while result < 10
                result += a
                a = a + 1
              end
              result
            end
            CRYSTAL
        end

        it "does not report if assignment is referenced as param in a loop" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              result = 0

              while result < 10
                result += a
                a = a + 1
              end
              result
            end
            CRYSTAL
        end

        it "does not report if assignment is referenced in loop and inner branch" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              result = 0

              while result < 10
                result += a
                if result > 0
                  a = a + 1
                else
                  a = 3
                end
              end
              result
            end
            CRYSTAL
        end

        it "works properly if there is branch with blank node" do
          expect_no_issues subject, <<-CRYSTAL
            def visit
              count = 0
              while true
                break if count == 1
                case something
                when :any
                else
                  :anything_else
                end
                count += 1
              end
            end
            CRYSTAL
        end

        it "reports if assignment is overwritten before the only break of infinite loop" do
          expect_issue subject, <<-CRYSTAL
            def method
              found = false
            # ^^^^^ error: Useless assignment to variable `found`
              while true
                if something
                  found = true
                  break
                end
              end
              found
            end
            CRYSTAL
        end

        it "does not report if assignment is used after break" do
          expect_no_issues subject, <<-CRYSTAL
            def method
              found = false
              while true
                break if something
                found = true
              end
              found
            end
            CRYSTAL
        end

        it "does not report if assignment before next is used in next iteration" do
          expect_no_issues subject, <<-CRYSTAL
            def method
              atomic = parse_atomic
              while true
                if @token.instance_var?
                  atomic = parse_ivar(atomic)
                  next
                end
                break
              end
              atomic
            end
            CRYSTAL
        end
      end

      context "until" do
        it "does not report if assignment is referenced" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              until a > 10
                a = a + 1
              end
              a
            end
            CRYSTAL
        end

        it "reports if assignment is useless" do
          expect_issue subject, <<-CRYSTAL
            def method(a)
              until a > 10
                b = a + 1
              # ^ error: Useless assignment to variable `b`
              end
            end
            CRYSTAL
        end
      end

      context "exception handler" do
        it "does not report if assignment is referenced in body" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              a = 2
            rescue
              a
            end
            CRYSTAL
        end

        it "doesn't report if assignment is referenced in ensure" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              a = 2
            ensure
              a
            end
            CRYSTAL
        end

        it "doesn't report if assignment is referenced in else" do
          expect_no_issues subject, <<-CRYSTAL
            def method(a)
              a = 2
            rescue
            else
              a
            end
            CRYSTAL
        end

        it "reports if assignment is useless" do
          expect_issue subject, <<-CRYSTAL
            def method(a)
            rescue
              a = 2
            # ^ error: Useless assignment to variable `a`
            end
            CRYSTAL
        end

        it "does not report if variable is referenced in rescue with break in body" do
          expect_no_issues subject, <<-'CRYSTAL'
            3.times do
              start = Time.instant
              begin
                perform_foo
                break
              rescue IO::TimeoutError
                puts "Timeout [#{start.elapsed.to_i}s]"
              end
            end
            CRYSTAL
        end
      end
    end

    context "typeof" do
      it "reports useless assignments in typeof" do
        expect_issue subject, <<-CRYSTAL
          typeof(begin
            foo = 1
          # ^^^ error: Useless assignment to variable `foo`
            bar = 2
          # ^^^ error: Useless assignment to variable `bar`
          end)
          CRYSTAL
      end
    end

    context "macro" do
      it "doesn't report if assignment is referenced in macro" do
        expect_no_issues subject, <<-CRYSTAL
          def method
            a = 2
            {% if flag?(:bits64) %}
              a.to_s
            {% else %}
              a
            {% end %}
          end
          CRYSTAL
      end

      it "doesn't report referenced assignments in macro literal" do
        expect_no_issues subject, <<-CRYSTAL
          def method
            a = 2
            {% if flag?(:bits64) %}
              a = 3
            {% else %}
              a = 4
            {% end %}
            puts a
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in macro def" do
        expect_no_issues subject, <<-CRYSTAL
          macro macro_call
            puts x
          end

          def foo
            x = 1
            macro_call
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in a macro below" do
        expect_no_issues subject, <<-CRYSTAL
          class Foo
            def foo
              a = 1
              macro_call
            end

            macro macro_call
              puts a
            end
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in a macro defined in an outer namespace" do
        expect_no_issues subject, <<-CRYSTAL
          module Foo
            macro macro_call
              puts a
            end

            class Bar
              def bar
                a = 1
                macro_call
              end
            end
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in an inherited macro" do
        expect_no_issues subject, <<-CRYSTAL
          class Foo
            macro macro_call
              puts a
            end
          end

          class Bar < Foo
            def bar
              a = 1
              macro_call
            end
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in an included macro" do
        expect_no_issues subject, <<-CRYSTAL
          module Foo
            macro macro_call
              puts a
            end
          end

          class Bar
            include Foo

            def bar
              a = 1
              macro_call
            end
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in a macro called with a receiver" do
        expect_no_issues subject, <<-CRYSTAL
          class Foo
            def foo
              a = 1
              Bar.macro_call
            end
          end

          class Bar
            macro macro_call
              puts a
            end
          end
          CRYSTAL
      end

      it "reports if assignment is referenced only as a parameter of a macro" do
        expect_issue subject, <<-CRYSTAL
          macro def_getter(name)
            def {{ name.id }}
              @{{ name.id }}
            end
          end

          def foo
            name = 1
          # ^^^^ error: Useless assignment to variable `name`
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced as a string in a macro with a parameter of the same name" do
        expect_no_issues subject, <<-CRYSTAL
          macro print_name(name)
            puts {{ "name".id }}
          end

          def foo
            name = 1
            print_name(:bar)
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in a macro defined within a macro code" do
        expect_no_issues subject, <<-CRYSTAL
          class Foo
            {% if true %}
              {% begin %}
                macro macro_call
                  puts a
                end
              {% end %}
            {% end %}

            def foo
              a = 1
              macro_call
            end
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in a macro defined by a macro loop" do
        expect_no_issues subject, <<-CRYSTAL
          class Foo
            {% for name in %w[foo bar] %}
              macro print_{{ name.id }}
                puts a
              end
            {% end %}

            def foo
              a = 1
              print_foo
            end
          end
          CRYSTAL
      end

      it "reports if assignment is referenced only in a macro code not defining macros" do
        expect_issue subject, <<-CRYSTAL
          class Foo
            {% for name in %w[foo bar] %}
              def print_{{ name.id }}
                puts a
              end
            {% end %}

            def foo
              a = 1
            # ^ error: Useless assignment to variable `a`
            end
          end
          CRYSTAL
      end

      it "reports if assignment is referenced only as a symbol in a macro condition" do
        expect_issue subject, <<-CRYSTAL
          def foo
            debug = 1
          # ^^^^^ error: Useless assignment to variable `debug`
            {% if flag?(:debug) %}
              puts "debug"
            {% end %}
          end
          CRYSTAL
      end

      it "reports if assignment is referenced only in a macro code mentioning a macro in a comment" do
        expect_issue subject, <<-CRYSTAL
          class Foo
            {% for name in %w[foo bar] %}
              # Defines a method, not a macro print_{{ name.id }}
              def print_{{ name.id }}
                puts a
              end
            {% end %}

            def foo
              a = 1
            # ^ error: Useless assignment to variable `a`
            end
          end
          CRYSTAL
      end

      it "reports if assignment is referenced in a macro code of a different method" do
        expect_issue subject, <<-CRYSTAL
          def foo
            a = 1
          # ^ error: Useless assignment to variable `a`
          end

          def bar
            # a
            {{ "a".id }}
          end
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in a macro expression as string" do
        expect_no_issues subject, <<-CRYSTAL
          foo = 1
          puts {{ "foo".id }}
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in for macro in exp" do
        expect_no_issues subject, <<-CRYSTAL
          foo = 22

          {% for x in %w[foo] %}
            add({{ x.id }})
          {% end %}
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in for macro in body" do
        expect_no_issues subject, <<-CRYSTAL
          foo = 22

          {% for x in %w[bar] %}
            puts {{ "foo".id }}
          {% end %}
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in if macro in cond" do
        expect_no_issues subject, <<-CRYSTAL
          foo = 22

          {% if "foo".id %}
          {% end %}
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in if macro in then" do
        expect_no_issues subject, <<-CRYSTAL
          foo = 22

          {% if true %}
             puts {{ "foo".id }}
          {% end %}
          CRYSTAL
      end

      it "doesn't report if assignment is referenced in if macro in else" do
        expect_no_issues subject, <<-CRYSTAL
          foo = 22

          {% if true %}
          {% else %}
             puts {{ "foo".id }}
          {% end %}
          CRYSTAL
      end
    end

    it "does not report if variable is referenced and there is a deep level scope" do
      expect_no_issues subject, <<-CRYSTAL
        response = JSON.build do |json|
          json.object do
            json.object do
              json.object do
                json.object do
                  json.object do
                    json.object do
                      json.object do
                        json.object do
                          json.object do
                            json.object do
                              json.object do
                                json.object do
                                  json.object do
                                    json.object do
                                      json.object do
                                        anything
                                      end
                                    end
                                  end
                                end
                              end
                            end
                          end
                        end
                      end
                    end
                  end
                end
              end
            end
          end
        end

        response = JSON.parse(response)
        response
        CRYSTAL
    end

    context "type declaration" do
      it "doesn't report if it's not referenced at a top level" do
        expect_no_issues subject, <<-CRYSTAL
          a : String?
          CRYSTAL
      end

      it "doesn't report if it's not referenced at a top level + in a method" do
        expect_no_issues subject, <<-CRYSTAL
          a : String?

          def foo
            b : String?
          end
          CRYSTAL
      end

      it "doesn't report if it's not referenced in a method" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            a : String?
          end
          CRYSTAL
      end

      it "doesn't report if it's not referenced in a class" do
        expect_no_issues subject, <<-CRYSTAL
          class Foo
            a : String?
          end
          CRYSTAL
      end

      it "doesn't report if it's referenced in a lib" do
        expect_no_issues subject, <<-CRYSTAL
          lib LibFoo
            struct Foo
              a : Int32
            end
          end
          CRYSTAL
      end

      it "doesn't report if it's referenced" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            a : String?
            a
          end
          CRYSTAL
      end

      it "doesn't report if it's used after conditional assignment" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            a : Foo?

            if bar?
              a = Foo.new
            else
              a = nil
            end

            puts a
          end
          CRYSTAL
      end

      it "reports if type declaration with value is not referenced" do
        expect_issue subject, <<-CRYSTAL
          def foo
            a : String? = "foo"
          # ^ error: Useless assignment to variable `a`
          end
          CRYSTAL
      end
    end

    context "uninitialized" do
      it "reports if uninitialized assignment is not referenced at a top level" do
        expect_issue subject, <<-CRYSTAL
          a = uninitialized U
          # ^{} error: Useless assignment to variable `a`
          CRYSTAL
      end

      it "reports if uninitialized assignment is not referenced at a top level + in a method" do
        expect_issue subject, <<-CRYSTAL
          a = uninitialized U
          # ^{} error: Useless assignment to variable `a`

          def foo
            b = uninitialized U
          # ^ error: Useless assignment to variable `b`
          end
          CRYSTAL
      end

      it "reports if uninitialized assignment is not referenced in a method" do
        expect_issue subject, <<-CRYSTAL
          def foo
            a = uninitialized U
          # ^ error: Useless assignment to variable `a`
          end
          CRYSTAL
      end

      it "doesn't report if uninitialized assignment is referenced" do
        expect_no_issues subject, <<-CRYSTAL
          def foo
            a = uninitialized U
            a
          end
          CRYSTAL
      end
    end
  end
end
