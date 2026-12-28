require "./base"

module Ameba::Rule::Performance
  # This rule is used to identify usage of `to_a`, `to_h` and `to_set` calls
  # that follow `map`. These methods accept a block, which allows to skip
  # the intermediate collection (or iterator) allocation.
  #
  # For example, this is considered inefficient:
  #
  # ```
  # (1..3).map(&.to_s).to_a
  # (1..3).map { |i| {i, i.to_s} }.to_h
  # (1..3).map(&.to_s).to_set
  # ```
  #
  # And can be written as this:
  #
  # ```
  # (1..3).to_a(&.to_s)
  # (1..3).to_h { |i| {i, i.to_s} }
  # (1..3).to_set(&.to_s)
  # ```
  #
  # NOTE: `to_h` with a block requires it to return a 2-element `Tuple`, while
  # `to_h` without one accepts other types (like `Array`) as well. Therefore,
  # the `to_h` issues are autocorrected only if the block ends with
  # a 2-element tuple literal:
  #
  # ```
  # %w[a=b].map(&.split('=')).to_h # => {"a" => "b"}
  # %w[a=b].to_h(&.split('='))     # fails to compile
  # ```
  #
  # NOTE: `times.map { ... }.to_a` calls are handled by the
  # `Performance/TimesMap` rule.
  #
  # YAML configuration example:
  #
  # ```
  # Performance/ConversionAfterMap:
  #   Enabled: true
  #   CallNames:
  #     - to_a
  #     - to_h
  #     - to_set
  # ```
  class ConversionAfterMap < Base
    include AST::Util

    properties do
      since_version "1.8.0"
      description "Identifies usage of conversion calls that follow `map`"
      call_names %w[to_a to_h to_set]
    end

    MSG = "Use `%1$s {...}` instead of `map {...}.%1$s`"

    def test(source)
      AST::NodeVisitor.new(self, source, skip: :macro)
    end

    def test(source, node : Crystal::Call)
      return unless node.name.in?(call_names)
      return unless map_call = map_call(node)
      return if node.name == "to_a" && times_call?(map_call.obj)

      return unless name_location = name_location(map_call)
      return unless name_end_location = name_end_location(map_call)
      return unless end_location = name_end_location(node)

      message = MSG % node.name

      if conversion_range = conversion_range(source, node, map_call)
        issue_for(name_location, end_location, message) do |corrector|
          corrector.replace(name_location, name_end_location, node.name)
          corrector.remove(conversion_range)
        end
      else
        issue_for(name_location, end_location, message)
      end
    end

    # Returns the `map` call of a `map { ... }.to_*` call chain.
    private def map_call(node) : Crystal::Call?
      return if has_arguments?(node) || has_block?(node)
      return unless (obj = node.obj).is_a?(Crystal::Call)

      obj if obj.name == "map" && has_block?(obj) && !has_arguments?(obj)
    end

    # Returns `true` if the *node* is a call handled by `Performance/TimesMap`.
    private def times_call?(node) : Bool
      node.is_a?(Crystal::Call) &&
        node.name == "times" &&
        !!node.obj &&
        !has_arguments?(node) &&
        !has_block?(node)
    end

    # Returns the range of the code following the `map` call, or `nil`
    # if the call cannot be safely corrected.
    private def conversion_range(source, node, map_call) : Range(Int32, Int32)?
      return if node.name == "to_h" && !returns_pair?(map_call.block)
      return unless map_end_location = map_call.end_location
      return unless end_location = node.end_location

      range = source.pos(map_end_location, end: true)...source.pos(end_location, end: true)

      # Anything besides the call itself (comments, heredoc bodies) would be lost
      range if source.code[range].matches?(/\A\s*\.\s*#{node.name}(\(\s*\))?\z/)
    end

    # Returns `true` if the *block* ends with a 2-element tuple literal.
    private def returns_pair?(block) : Bool
      return false unless block

      body = block.body
      body = body.expressions.last? if body.is_a?(Crystal::Expressions)

      body.is_a?(Crystal::TupleLiteral) &&
        body.elements.size == 2 &&
        body.elements.none?(Crystal::Splat)
    end
  end
end
