require "compiler/crystal/syntax/*"

private class DocFinder < Crystal::Visitor
  getter type_name : String
  getter doc : String?

  @annotation : Crystal::Annotation?

  def initialize(nodes, @type_name)
    nodes.accept(self)
  end

  # Doc comment preceding the annotations is attached to the first one of them,
  # not to the annotated type.
  def visit(node : Crystal::Annotation)
    @annotation ||= node
    false
  end

  def visit(node : Crystal::ASTNode)
    return false if @doc

    # Annotations apply only to the node directly following them
    first_annotation, @annotation = @annotation, nil

    if node.responds_to?(:name) && (name = node.name).is_a?(Crystal::Path)
      @doc = node.doc || first_annotation.try(&.doc) if name.names.last? == @type_name
    end

    true
  end
end

type_name, path_to_source_file = ARGV

source = File.read(path_to_source_file)
nodes = Crystal::Parser.new(source)
  .tap(&.wants_doc = true)
  .parse

puts DocFinder.new(nodes, type_name).doc
