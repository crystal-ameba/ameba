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

    {% for name in %w[to_a to_set] %}
      it "reports and corrects `map` followed by `{{ name.id }}` call" do
        source = expect_issue subject, <<-CRYSTAL, name: {{ name }}
          (1..3).map(&.to_s).%{name}
               # ^^^^^^^^^^^^^{name} error: Use `%{name} {...}` instead of `map {...}.%{name}`
          (1..3).map(&block).%{name}()
               # ^^^^^^^^^^^^^{name} error: Use `%{name} {...}` instead of `map {...}.%{name}`
          (1..3).map { |i| i * 2 }.%{name}.size
               # ^^^^^^^^^^^^^^^^^^^{name} error: Use `%{name} {...}` instead of `map {...}.%{name}`
          CRYSTAL

        expect_correction source, <<-CRYSTAL
          (1..3).{{ name.id }}(&.to_s)
          (1..3).{{ name.id }}(&block)
          (1..3).{{ name.id }} { |i| i * 2 }.size
          CRYSTAL
      end
    {% end %}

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
         # ^^^^^^^^^^^ error: Use `to_a {...}` instead of `map {...}.to_a`
          .to_a
        CRYSTAL

      expect_correction source, <<-CRYSTAL
        (1..3)
          .to_a(&.to_s)
        CRYSTAL
    end

    it "reports but does not correct if that would lose a comment or a heredoc body" do
      source = expect_issue subject, <<-CRYSTAL
        foo.map(&.to_s) # comment
          # ^^^^^^^^^^^^^^^^^^^^^ error: Use `to_a {...}` instead of `map {...}.to_a`
          .to_a
        foo.map { <<-TEXT }
          # ^^^^^^^^^^^^^^^ error: Use `to_a {...}` instead of `map {...}.to_a`
          abc
          TEXT
            .to_a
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
