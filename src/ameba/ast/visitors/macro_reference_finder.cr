module Ameba::AST
  # Finds references to a (runtime) variable within the macros of a node.
  #
  # NOTE: Identifiers within the macro code (`{{ ... }}`, `{% ... %}`) refer
  # to the macro variables, never to the runtime ones, hence the macro code
  # can reference a variable only via an identifier built from a string or
  # a symbol (i.e. `{{ "foo".id }}`), while the rest of the macro body
  # is a plain code (i.e. `{% if flag?(:foo) %} foo {% end %}`).
  class MacroReferenceFinder < MacroCodeMatcher
    # Collects the values of string and symbol literals, which might end up
    # being an identifier (i.e. via `#id` method)
    private class StringValues < Crystal::Visitor
      # Comparison operators, returning either a boolean or a number
      COMPARISON_OPERATORS = %w[== != =~ !~ < <= > >= === <=>]

      getter values = [] of String

      def initialize(node)
        node.accept(self)
      end

      def visit(node : Crystal::StringLiteral | Crystal::SymbolLiteral)
        @values << node.value
        false
      end

      # Skips the calls to predicates (i.e. `flag?(:foo)`) and comparisons
      # (i.e. `x == "foo"`), as their results can't be an identifier
      def visit(node : Crystal::Call)
        !(node.name.ends_with?('?') || node.name.in?(COMPARISON_OPERATORS))
      end

      def visit(node : Crystal::ASTNode)
        true
      end
    end

    def initialize(node, @reference : String)
      super(node)
    end

    # Built on the first read, as most of the nodes have no macros at all
    private getter regex : Regex do
      # Matches the reference as a whole identifier, so that i.e. `b` isn't
      # found within `blk`, `@b`, or `b?`, but still within `b.foo` or `b != c`.
      #
      # Method names (`a.b`, `a&.b`, `def b`, `macro b`), named arguments
      # (`a(b: 1)`) and named-tuple keys (`{b: 1}`) are skipped, while
      # ranges (`1..b`) and paths (`b::C`) aren't.
      /
        (?<![\p{L}\p{N}_@$]|[^.]\.|^\.|\bdef\s|\bmacro\s)
        #{Regex.escape(@reference)}
        (?![\p{L}\p{N}_?]|!(?![=~])|:(?!:))
        /x
    end

    # Returns `true` if the variable is referenced within the node
    def references? : Bool
      matches?
    end

    # Returns `true` if the macro code *node* references the variable
    protected def macro_code_matches?(node : Crystal::ASTNode) : Bool
      StringValues.new(node).values.any?(&.matches?(regex))
    end
  end
end
