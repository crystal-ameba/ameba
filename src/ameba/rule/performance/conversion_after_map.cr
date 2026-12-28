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
  # NOTE: The `to_a` issues are not autocorrected, since `map` called on
  # an `Array` (and alike) already returns an `Array`. In such case `to_a`
  # is redundant, and dropping it is faster than passing it the block:
  #
  # ```
  # [1, 2, 3].map(&.to_s).to_a # => ["1", "2", "3"]
  # [1, 2, 3].map(&.to_s)      # => ["1", "2", "3"]
  # ```
  #
  # NOTE: `to_h` with a block requires it to return a 2-element `Tuple`, while
  # `to_h` without one accepts other types (like `Array`) as well. Therefore,
  # the `to_h` issues are autocorrected only if the block returns 2-element
  # tuple literals:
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

    MSG      = "Use `%1$s {...}` instead of `map {...}.%1$s`"
    MSG_TO_A = "Use `to_a {...}` instead of `map {...}.to_a`, " \
               "or drop `to_a` if `map` returns an `Array`"

    def test(source)
      AST::NodeVisitor.new(self, source, skip: :macro)
    end

    def test(source, node : Crystal::Call)
      return unless node.name.in?(call_names)
      return unless map_call = map_call(node)
      return if node.name == "to_a" && times_call?(map_call.obj)
      return if recursive?(source, node, map_call)

      return unless name_location = name_location(map_call)
      return unless name_end_location = name_end_location(map_call)
      return unless end_location = name_end_location(node)

      message = node.name == "to_a" ? MSG_TO_A : MSG % node.name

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

    # Returns `true` if passing the block to the conversion method would call
    # the method the *node* is in, e.g. `def to_set(&) map { ... }.to_set end`.
    private def recursive?(source, node, map_call) : Bool
      receiver = map_call.obj
      return false if receiver && !(receiver.is_a?(Crystal::Var) && receiver.name == "self")

      finder = OverloadCallFinder.new(node)
      source.ast.accept(finder)
      finder.found?
    end

    # Returns the range of the code following the `map` call, or `nil`
    # if the call cannot be safely corrected.
    private def conversion_range(source, node, map_call) : Range(Int32, Int32)?
      return unless correctable?(node.name, map_call.block)
      return unless map_end_location = map_call.end_location
      return unless end_location = node.end_location

      range = source.pos(map_end_location, end: true)...source.pos(end_location, end: true)

      # Anything besides the call itself (comments, heredoc bodies) would be lost
      range if source.code[range].matches?(/\A\s*\.\s*#{node.name}(\(\s*\))?\z/)
    end

    # Returns `true` if the *block* of the `map` call can be passed
    # to the conversion method of the given *name* as is.
    private def correctable?(name, block) : Bool
      case name
      when "to_set"
        !block || BlockExits.new(block).breaks.empty?
      when "to_h"
        return false unless block

        body = block.body
        body = body.expressions.last? if body.is_a?(Crystal::Expressions)
        return false unless pair?(body)

        exits = BlockExits.new(block)
        exits.breaks.empty? && exits.nexts.all? { |node| pair?(node.exp) }
      else
        false
      end
    end

    # Returns `true` if the *node* is a 2-element tuple literal.
    private def pair?(node) : Bool
      node.is_a?(Crystal::TupleLiteral) &&
        node.elements.size == 2 &&
        node.elements.none?(Crystal::Splat)
    end

    # Collects the `break` and `next` expressions of the given block,
    # leaving out the ones belonging to the nested blocks and loops.
    #
    # The value given to `break` becomes the result of the whole call,
    # hence it would no longer be converted.
    private class BlockExits < Crystal::Visitor
      getter breaks = [] of Crystal::Break
      getter nexts = [] of Crystal::Next

      def initialize(block : Crystal::Block)
        block.body.accept(self)
      end

      def visit(node : Crystal::Break)
        breaks << node
        true
      end

      def visit(node : Crystal::Next)
        nexts << node
        true
      end

      def visit(node : Crystal::Block | Crystal::ProcLiteral | Crystal::While | Crystal::Until)
        false
      end

      def visit(node : Crystal::ASTNode)
        true
      end
    end

    # Looks for the *call* within the methods of the same name taking a block.
    private class OverloadCallFinder < Crystal::Visitor
      getter? found = false

      @depth = 0

      def initialize(@call : Crystal::Call)
      end

      def visit(node : Crystal::Def)
        @depth += 1 if overload?(node)
        !found?
      end

      def end_visit(node : Crystal::Def)
        @depth -= 1 if overload?(node)
      end

      def visit(node : Crystal::Call)
        @found ||= @depth.positive? && node.same?(@call)
        !found?
      end

      def visit(node : Crystal::ASTNode)
        !found?
      end

      private def overload?(node)
        node.name == @call.name && !!(node.block_arg || node.block_arity)
      end
    end
  end
end
