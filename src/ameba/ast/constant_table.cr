module Ameba::AST
  # The constants assigned and the aliases declared within a node.
  #
  # ```
  # constants = AST::ConstantTable.new(source.ast)
  # constants.resolve(path)            # => value of the constant
  # constants.named?(path, "Foo::Bar") # => true if the path stands for `Foo::Bar`
  # ```
  class ConstantTable
    # Maximum number of aliases followed, one after another, for a single path.
    MAX_ALIASES = 8

    # Creates a new table of the constants found within the given *node*.
    # They're collected on the first use.
    def initialize(@node : Crystal::ASTNode)
    end

    # Returns the value assigned to the constant the *node* refers to,
    # or the *node* itself, if it's not a known constant.
    #
    # ```
    # # FOO = 1
    # constants.resolve(path) # => `1` for `FOO`
    # ```
    def resolve(node : Crystal::ASTNode) : Crystal::ASTNode
      return node unless node.is_a?(Crystal::Path)

      lookup(node.names, node.global?) || node
    end

    # Returns `true` if the *node* is a path with one of the given *names*,
    # either written in full or through the aliases.
    #
    # ```
    # # alias Client = HTTP::Client
    # constants.named?(path, "HTTP::Client") # => true for `Client` and `HTTP::Client`
    # ```
    def named?(node : Crystal::ASTNode?, *names : String) : Bool
      return false unless node.is_a?(Crystal::Path)

      Util.path_named?(node, *names) ||
        (aliased? && unaliased(node).join("::").in?(names))
    end

    # The values of the constants and the aliases, by their full names.
    private getter values : Hash(String, Crystal::ASTNode) do
      Collector.new(@node).values
    end

    # Whether any of the constants stands for another path.
    private getter? aliased : Bool do
      values.each_value.any?(Crystal::Path)
    end

    # Returns the names of the *path* with the aliases replaced
    # by what they stand for.
    private def unaliased(path : Crystal::Path) : Array(String)
      names, global = path.names, path.global?

      MAX_ALIASES.times do
        names, global = unalias(names, global) || break
      end
      names
    end

    # Replaces the longest leading part of the *names* that is an alias.
    private def unalias(names : Array(String), global : Bool) : {Array(String), Bool}?
      names.size.downto(1) do |size|
        value = lookup(names.first(size), global)
        next unless value.is_a?(Crystal::Path)

        unaliased = value.names + names.skip(size)
        return {unaliased, value.global?} unless unaliased == names
      end
    end

    # Returns the value of the constant with the given *names*. Unless
    # *global*, they can leave out the namespace of the constant, as long
    # as there is a single such constant.
    private def lookup(names : Array(String), global : Bool) : Crystal::ASTNode?
      return if values.empty?

      name = names.join("::")
      return values[name]? if global || values.has_key?(name)

      suffix = "::#{name}"
      found = nil

      values.each do |full_name, value|
        next unless full_name.ends_with?(suffix)
        return if found

        found = value
      end
      found
    end

    private class Collector < Crystal::Visitor
      getter values = {} of String => Crystal::ASTNode

      @namespace = [] of String

      def initialize(node : Crystal::ASTNode)
        node.accept(self)
      end

      def visit(node : Crystal::ClassDef | Crystal::ModuleDef)
        namespace = @namespace

        @namespace = qualify(node.name)
        node.body.accept(self)
        @namespace = namespace

        false
      end

      def visit(node : Crystal::Assign)
        if (target = node.target).is_a?(Crystal::Path)
          store(target, node.value)
        end
        false
      end

      def visit(node : Crystal::Alias)
        store(node.name, node.value)
        false
      end

      # Constants can't be assigned within a method.
      def visit(node : Crystal::Def | Crystal::Macro)
        false
      end

      def visit(node : Crystal::ASTNode)
        true
      end

      private def store(path, value)
        @values[qualify(path).join("::")] = value
      end

      private def qualify(path : Crystal::Path) : Array(String)
        path.global? ? path.names : @namespace + path.names
      end
    end
  end
end
