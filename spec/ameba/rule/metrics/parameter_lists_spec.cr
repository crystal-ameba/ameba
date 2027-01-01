require "../../../spec_helper"

module Ameba::Rule::Metrics
  describe ParameterLists do
    subject = ParameterLists.new

    it "passes for methods with no parameters" do
      expect_no_issues subject, <<-CRYSTAL
        def foo
        end
        CRYSTAL
    end

    it "passes for methods with the maximum number of parameters" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(a, b, c, d, e)
        end
        CRYSTAL
    end

    it "reports an issue for methods exceeding the maximum number of parameters" do
      expect_issue subject, <<-CRYSTAL
        def foo(a, b, c, d, e, f, g)
              # ^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [7/5]
        end

        def bar(a, b, c, d, e, f, g, h, i)
              # ^^^^^^^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [9/5]
        end

        def baz(a, b, c, d, e, f, gi, hi)
              # ^^^^^^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [8/5]
        end
        CRYSTAL
    end

    it "reports parameter count with correct location for bare splat" do
      expect_issue subject, <<-CRYSTAL
        def foo(*, a, b, c, d, e, f)
                 # ^^^^^^^^^^^^^^^^ error: Parameter count too high [6/5]
        end
        CRYSTAL
    end

    it "passes for methods with the maximum number of optional parameters" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(a = "bar", b = nil, c = 1)
        end
        CRYSTAL
    end

    it "reports an issue for methods exceeding the default maximum number of optional parameters" do
      expect_issue subject, <<-CRYSTAL
        def foo(a = nil, b = nil, c = nil, d = nil)
              # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Optional parameter count too high [4/3]
        end
        CRYSTAL
    end

    it "passes for named and block parameters" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(*, a, &)
        end
        CRYSTAL
    end

    it "doesn't report splat separator" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(a, b, c, d, *, e)
        end

        def bar(*, a = nil)
        end
        CRYSTAL
    end

    it "doesn't report optional args with named optional args" do
      expect_no_issues subject, <<-CRYSTAL
        def foo(a = 1, b = 2, *, c = 3, d = 4)
        end
        CRYSTAL
    end

    it "reports splat and double splat parameters" do
      expect_issue subject, <<-CRYSTAL
        def foo(a, b, c, d, e, f, *args)
              # ^^^^^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [7/5]
        end

        def bar(a, b, c, d, e, f, **opts)
              # ^^^^^^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [7/5]
        end
        CRYSTAL
    end

    it "reports an issue for proc literals exceeding the maximum number of parameters" do
      expect_issue subject, <<-CRYSTAL
        foo = ->(a : Int32, b : Int32, c : Int32, d : Int32, e : Int32, f : Int32, j : Bool) {}
               # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [7/5]
        CRYSTAL
    end

    it "reports an issue when threshold is zero and has a splat" do
      rule = subject.class.new
      rule.max_parameters = 0

      expect_issue rule, <<-CRYSTAL
        def foo(*args)
              # ^^^^^ error: Parameter count too high [1/0]
        end

        def bar(**opts)
              # ^^^^^^ error: Parameter count too high [1/0]
        end
        CRYSTAL
    end

    it "reports an issue for methods exceeding the maximum number of optional parameters" do
      rule = subject.class.new
      rule.max_optional_parameters = 2

      expect_issue rule, <<-CRYSTAL
        def foo(a = nil, b = nil, c = nil)
              # ^^^^^^^^^^^^^^^^^^^^^^^^^ error: Optional parameter count too high [3/2]
        end
        CRYSTAL
    end

    it "doesn't report an issue when only required parameters exceed the optional parameter threshold" do
      rule = subject.class.new
      rule.max_optional_parameters = 2

      expect_no_issues rule, <<-CRYSTAL
        def foo(a, b, c, d)
        end
        CRYSTAL
    end

    it "passes for methods with required and optional parameters within both limits" do
      rule = subject.class.new
      rule.max_parameters = 4
      rule.max_optional_parameters = 2

      expect_no_issues rule, <<-CRYSTAL
        def foo(a, b, c = 1, d = 2)
        end
        CRYSTAL
    end

    it "reports both issues when both parameter limits are exceeded" do
      rule = subject.class.new
      rule.max_parameters = 3
      rule.max_optional_parameters = 1

      expect_issue rule, <<-CRYSTAL
        def foo(a, b = 1, c = 2, d = 3)
                 # ^^^^^^^^^^^^^^^^^^^ error: Optional parameter count too high [3/1]
              # ^^^^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [4/3]
        end
        CRYSTAL
    end

    it "reports an issue for a decreased parameter threshold" do
      rule = subject.class.new
      rule.max_parameters = 2

      expect_issue rule, <<-CRYSTAL
        def hello(a, b, c)
                # ^^^^^^^ error: Parameter count too high [3/2]
        end
        CRYSTAL
    end

    it "doesn't report an issue for an increased parameter threshold" do
      rule = subject.class.new
      rule.max_parameters = 100

      expect_no_issues rule, <<-CRYSTAL
        def foo(a, b, c, d, e, f, g, h, i, j, k, l)
        end
        CRYSTAL
    end

    it "doesn't count named parameters when the option is disabled" do
      rule = subject.class.new
      rule.count_named_parameters = false

      expect_no_issues rule, <<-CRYSTAL
        def foo(a, *, b, c, d, e, f)
        end

        def bar(*, a = 1, b = 2, c = 3, d = 4)
        end
        CRYSTAL
    end

    it "reports an issue for positional parameters exceeding the limits when named parameters are not counted" do
      rule = subject.class.new
      rule.count_named_parameters = false

      expect_issue rule, <<-CRYSTAL
        def foo(a, b, c, d, e, f, *, g)
              # ^^^^^^^^^^^^^^^^^^^^^^ error: Parameter count too high [6/5]
        end

        def bar(a = 1, b = 2, c = 3, d = 4, *, e = 5)
              # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Optional parameter count too high [4/3]
        end
        CRYSTAL
    end
  end
end
