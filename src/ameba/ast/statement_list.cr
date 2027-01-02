module Ameba::AST
  # Tells the order of the nodes within the statements of
  # a `Crystal::Expressions` node: a statement always runs before
  # the ones following it within the same list.
  #
  # NOTE: The nodes are numbered once, on the first question asked.
  class StatementList < Crystal::Visitor
    @positions : Hash(UInt64, Int32)?
    @position = 0

    # Creates a new list of the statements of the given *node*.
    def initialize(@node : Crystal::Expressions)
    end

    # Returns `true` if the *first* node belongs to a statement which is
    # located before the statement the *second* node belongs to.
    #
    # ```
    # foo = 1         # statement 0
    # bar(foo) if baz # statement 1
    # ```
    def in_order?(first : Crystal::ASTNode, second : Crystal::ASTNode) : Bool
      positions = @positions || number_nodes

      return false unless earlier = positions[first.object_id]?
      return false unless later = positions[second.object_id]?

      earlier < later
    end

    # :nodoc:
    def visit(node : Crystal::ASTNode) : Bool
      @positions.try(&.[]=(node.object_id, @position))
      true
    end

    private def number_nodes : Hash(UInt64, Int32)
      positions = @positions = {} of UInt64 => Int32

      @node.expressions.each_with_index do |statement, position|
        @position = position
        statement.accept(self)
      end
      positions
    end
  end
end
