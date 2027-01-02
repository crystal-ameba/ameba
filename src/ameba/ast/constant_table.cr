module Ameba::AST
  # The constants assigned and the aliases declared within a node,
  # kept by their full names.
  #
  # ```
  # constants = AST::ConstantTable.new(source.ast)
  # constants.resolve(path)            # => value of the constant
  # constants.named?(path, "Foo::Bar") # => true if the path stands for `Foo::Bar`
  # ```
  class ConstantTable < Crystal::Visitor
    # Number of aliases followed, one after another, for a single path.
    MAX_ALIASES = 8

    @values = {} of String => Crystal::ASTNode
    @namespace = [] of String
    @collected = false
    @aliased = false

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

    # Returns `true` if the *node* is a path with the given *name*,
    # either written in full or through the aliases.
    #
    # ```
    # # alias Client = HTTP::Client
    # constants.named?(path, "HTTP::Client") # => true for `Client` and `HTTP::Client`
    # ```
    def named?(node : Crystal::ASTNode?, name : String) : Bool
      return false unless node.is_a?(Crystal::Path)

      joined?(node.names, name) || joined?(unaliased(node), name)
    end

    # :nodoc:
    def visit(node : Crystal::ClassDef | Crystal::ModuleDef)
      @namespace.concat(node.name.names)
      true
    end

    # :nodoc:
    def end_visit(node : Crystal::ClassDef | Crystal::ModuleDef)
      @namespace.pop(node.name.names.size)
    end

    # :nodoc:
    def visit(node : Crystal::Assign)
      if (target = node.target).is_a?(Crystal::Path)
        store(target, node.value)
      end
      true
    end

    # :nodoc:
    def visit(node : Crystal::Alias)
      store(node.name, node.value)
      true
    end

    # :nodoc:
    def visit(node : Crystal::ASTNode)
      true
    end

    private def store(path : Crystal::Path, value : Crystal::ASTNode) : Nil
      names = path.global? ? path.names : @namespace + path.names

      @values[names.join("::")] = value
      @aliased = true if value.is_a?(Crystal::Path)
    end

    private def values : Hash(String, Crystal::ASTNode)
      unless @collected
        @collected = true
        @node.accept(self)
      end
      @values
    end

    # Returns the names of the *path* with the aliases replaced
    # by what they stand for.
    private def unaliased(path : Crystal::Path) : Array(String)
      names = path.names
      return names if values.empty? || !@aliased

      global = path.global?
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

    # A path that isn't global can leave out the namespace of the constant.
    private def lookup(names : Array(String), global : Bool) : Crystal::ASTNode?
      values = self.values
      return if values.empty?

      name = names.join("::")
      return values[name]? if global || values.has_key?(name)

      suffix = "::#{name}"
      found = nil
      values.each { |key, value| found = value if key.ends_with?(suffix) }
      found
    end

    # Compares the sizes first, since they differ for most of the names.
    private def joined?(names : Array(String), name : String) : Bool
      names.sum(&.bytesize) + 2 * (names.size - 1) == name.bytesize &&
        names.join("::") == name
    end
  end
end
