require "../../../spec_helper"

module Ameba::Rule::Performance
  describe ConversionAfterMap do
    subject = ConversionAfterMap.new

    it "passes if there is no potential performance improvements" do
      expect_no_issues subject, <<-CRYSTAL
        (1..3).to_a(&.to_s)
        (1..3).to_h { |i| {i, i.to_s} }
        (1..3).to_set(&block)
        (1..3).map(&.to_s)
        (1..3).map(&.to_s).to_s
        (1..3).select(&.odd?).to_a
        CRYSTAL
    end

    it "passes if any of the calls has unexpected arguments or blocks" do
      expect_no_issues subject, <<-CRYSTAL
        (1..3).map(&.to_s).to_a(1)
        (1..3).map(&.to_s).to_a(&.size)
        (1..3).map(&.to_s).to_h { |i| {i, i} }
        (1..3).map(1) { |i| i }.to_a
        slice.map(read_only: true) { |i| i }.to_a
        (1..3).map.to_a
        CRYSTAL
    end

    it "passes for `times.map { ... }.to_a` calls" do
      expect_no_issues subject, <<-CRYSTAL
        3.times.map { |i| i * i }.to_a
        3.times.map(&.to_s).to_a
        CRYSTAL
    end

    it "reports but does not correct `map` followed by `to_a` call" do
      source = expect_issue subject, <<-CRYSTAL
        (1..3).map(&.to_s).to_a
             # ^^^^^^^^^^^^^^^^ error: Use `to_a {...}` instead of `map {...}.to_a`, or drop `to_a` if `map` returns an `Array`
        (1..3).map(&block).to_a()
             # ^^^^^^^^^^^^^^^^ error: Use `to_a {...}` instead of `map {...}.to_a`, or drop `to_a` if `map` returns an `Array`
        (1..3).map { |i| i * 2 }.to_a.size
             # ^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_a {...}` instead of `map {...}.to_a`, or drop `to_a` if `map` returns an `Array`
        CRYSTAL

      expect_no_corrections source
    end

    it "reports and corrects `map` followed by `to_set` call" do
      source = expect_issue subject, <<-CRYSTAL
        (1..3).map(&.to_s).to_set
             # ^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        (1..3).map(&block).to_set()
             # ^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        (1..3).map { |i| i * 2 }.to_set.size
             # ^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        (1..3).to_set(&.to_s)
        (1..3).to_set(&block)
        (1..3).to_set { |i| i * 2 }.size
        CRYSTAL
    end

    it "reports but does not correct if the block contains `break`" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map { |i| break [0] if i == 2; i }.to_set
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        foo.map { |i| break [{0, 0}] if i == 2; {i, i} }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        CRYSTAL

      expect_no_corrections source
    end

    it "reports but does not correct if the block contains macro control flow" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map { |i| {% if true %} break [0] if i == 2 {% end %}; i }.to_set
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        foo.map { |i| {% for x in [1] %} next [i, 0] {% end %}; {i, i} }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        CRYSTAL

      expect_no_corrections source
    end

    it "reports and corrects if `break` belongs to a nested block or loop" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map { |i| i.each { break }; i }.to_set
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        foo.map { |i| while true; break; end; i }.to_set
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        foo.to_set { |i| i.each { break }; i }
        foo.to_set { |i| while true; break; end; i }
        CRYSTAL
    end

    it "corrects `to_h` only if all of the `next` values are 2-element tuples" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map { |i| next({i, 0}) if i == 2; {i, i} }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        foo.map { |i| next [i, 0] if i == 2; {i, i} }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        foo.to_h { |i| next({i, 0}) if i == 2; {i, i} }
        foo.map { |i| next [i, 0] if i == 2; {i, i} }.to_h
        CRYSTAL
    end

    it "passes if using the block would call the enclosing method" do
      expect_no_issues subject, <<-CRYSTAL
        def to_a(&)
          map { |i| yield i }.to_a
        end

        def to_set(&block)
          foo { self.map(&block).to_set }
        end

        def to_h(&)
          ->{ 1 }.call
          ->{ map { |i| {i, i} }.to_h }.call
        end
        CRYSTAL
    end

    it "reports calls within methods of the same name which cannot recurse" do
      expect_issue subject, <<-CRYSTAL
        def to_set
          map(&.foo).to_set
        # ^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        end

        def to_set(&block)
          foo.map(&block).to_set
            # ^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        end

        def foo(&block)
          map(&block).to_set
        # ^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        end
        CRYSTAL
    end

    it "reports and corrects `times.map` followed by `to_h` and `to_set` calls" do
      source = expect_issue subject, <<-CRYSTAL
        3.times.map { |i| {i, i} }.to_h
              # ^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        3.times.map(&.to_s).to_set
              # ^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        3.times.to_h { |i| {i, i} }
        3.times.to_set(&.to_s)
        CRYSTAL
    end

    it "reports and corrects `to_h` if the block ends with a 2-element tuple" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map { |k, v| {v, k} }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        foo.map do |i|
          # ^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
          j = i * 2
          {i, j}
        end.to_h
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        foo.to_h { |k, v| {v, k} }
        foo.to_h do |i|
          j = i * 2
          {i, j}
        end
        CRYSTAL
    end

    it "reports but does not correct `to_h` if the block may not return a 2-element tuple" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map(&.split('=')).to_h
          # ^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        foo.map(&block).to_h
          # ^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        foo.map { |i| [i, i] }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        foo.map { |i| {i, i, i} }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        foo.map { |i| {i, *i} }.to_h
          # ^^^^^^^^^^^^^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        foo.map { }.to_h
          # ^^^^^^^^^^^^ error: Use `to_h {...}` instead of `map {...}.to_h`
        CRYSTAL

      expect_no_corrections source
    end

    it "reports and corrects calls spanning multiple lines" do
      source = expect_issue subject, <<-CRYSTAL
        (1..3)
          .map(&.to_s)
         # ^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
          .to_set
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        (1..3)
          .to_set(&.to_s)
        CRYSTAL
    end

    it "reports but does not correct if that would lose a comment or a heredoc body" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map(&.to_s) # comment
          # ^^^^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
          .to_set
        foo.map { <<-TEXT }
          # ^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
          abc
          TEXT
            .to_set
        CRYSTAL

      expect_no_corrections source
    end

    it "does not report if source is a spec" do
      expect_no_issues subject, path: "source_spec.cr", code: <<-CRYSTAL
        (1..3).map(&.to_s).to_a
        CRYSTAL
    end

    context "properties" do
      it "#call_names" do
        rule = ConversionAfterMap.new
        rule.call_names = %w[to_set]

        expect_no_issues rule, <<-CRYSTAL
          (1..3).map(&.to_s).to_a
          CRYSTAL

        expect_issue rule, <<-CRYSTAL
          (1..3).map(&.to_s).to_set
               # ^^^^^^^^^^^^^^^^^^ error: Use `to_set {...}` instead of `map {...}.to_set`
          CRYSTAL
      end

      it "#call_names does not correct unknown methods" do
        rule = ConversionAfterMap.new
        rule.call_names = %w[to_s]

        source = expect_issue rule, <<-CRYSTAL
          (1..3).map(&.to_s).to_s
               # ^^^^^^^^^^^^^^^^ error: Use `to_s {...}` instead of `map {...}.to_s`
          CRYSTAL

        expect_no_corrections source
      end
    end

    context "macro" do
      it "doesn't report in macro scope" do
        expect_no_issues subject, <<-CRYSTAL
          {{ [1, 2, 3].map(&.to_s).to_a }}
          CRYSTAL
      end
    end
  end
end
