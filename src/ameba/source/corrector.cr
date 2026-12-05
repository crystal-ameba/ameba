require "./rewriter"

class Ameba::Source
  # This class takes source code and rewrites it based
  # on the different correction actions supplied.
  class Corrector
    # Creates a corrector of the given *code*, with *line_offsets*
    # being the positions at which its lines start.
    def initialize(@code : String, @line_offsets = Source.line_offsets(code))
      @rewriter = Rewriter.new(code)
    end

    # Name the source file is to be renamed to, if any.
    getter basename : String?

    # Keeps the corrections made by the block only if they change the code or
    # rename the source file, and don't conflict with the ones already
    # scheduled. Returns `true` when they were kept.
    def transaction(&) : Bool
      basename = @basename
      rewritten = @rewriter.transaction { yield }

      rewritten || @basename != basename
    end

    # Schedules renaming the source file to *basename*, keeping its directory.
    # A rename scheduled already takes precedence.
    def rename(basename : String) : Nil
      @basename ||= basename
    end

    # Replaces the code of the given range with *content*.
    def replace(location, end_location, content)
      @rewriter.replace(loc_to_pos(location), loc_to_pos(end_location) + 1, content)
    end

    # :ditto:
    def replace(range : Range(Int32, Int32), content)
      begin_pos, end_pos = range_to_pos(range)
      @rewriter.replace(begin_pos, end_pos, content)
    end

    # Inserts the given strings before and after the given range.
    def wrap(location, end_location, insert_before, insert_after)
      @rewriter.wrap(loc_to_pos(location), loc_to_pos(end_location) + 1, insert_before, insert_after)
    end

    # :ditto:
    def wrap(range : Range(Int32, Int32), insert_before, insert_after)
      begin_pos, end_pos = range_to_pos(range)
      @rewriter.wrap(begin_pos, end_pos, insert_before, insert_after)
    end

    # Shortcut for `replace(location, end_location, "")`
    def remove(location, end_location)
      @rewriter.remove(loc_to_pos(location), loc_to_pos(end_location) + 1)
    end

    # Shortcut for `replace(range, "")`
    def remove(range : Range(Int32, Int32))
      begin_pos, end_pos = range_to_pos(range)
      @rewriter.remove(begin_pos, end_pos)
    end

    # Shortcut for `wrap(location, end_location, content, nil)`
    def insert_before(location, end_location, content)
      @rewriter.insert_before(loc_to_pos(location), loc_to_pos(end_location) + 1, content)
    end

    # Shortcut for `wrap(range, content, nil)`
    def insert_before(range : Range(Int32, Int32), content)
      begin_pos, end_pos = range_to_pos(range)
      @rewriter.insert_before(begin_pos, end_pos, content)
    end

    # Shortcut for `wrap(location, end_location, nil, content)`
    def insert_after(location, end_location, content)
      @rewriter.insert_after(loc_to_pos(location), loc_to_pos(end_location) + 1, content)
    end

    # Shortcut for `wrap(range, nil, content)`
    def insert_after(range : Range(Int32, Int32), content)
      begin_pos, end_pos = range_to_pos(range)
      @rewriter.insert_after(begin_pos, end_pos, content)
    end

    # Shortcut for `insert_before(location, location, content)`
    def insert_before(location, content)
      @rewriter.insert_before(loc_to_pos(location), content)
    end

    # Shortcut for `insert_before(pos.., content)`
    def insert_before(pos : Int32, content)
      @rewriter.insert_before(pos, content)
    end

    # Shortcut for `insert_after(location, location, content)`
    def insert_after(location, content)
      @rewriter.insert_after(loc_to_pos(location) + 1, content)
    end

    # Shortcut for `insert_after(...pos, content)`
    def insert_after(pos : Int32, content)
      @rewriter.insert_after(pos, content)
    end

    # Removes *size* characters prior to the source range.
    def remove_preceding(location, end_location, size)
      @rewriter.remove(loc_to_pos(location) - size, loc_to_pos(location))
    end

    # :ditto:
    def remove_preceding(range : Range(Int32, Int32), size)
      begin_pos = range.begin
      @rewriter.remove(begin_pos - size, begin_pos)
    end

    # Removes *size* characters from the beginning of the given range.
    # If *size* is greater than the size of the range, the removed region can
    # overrun the end of the range.
    def remove_leading(location, end_location, size)
      @rewriter.remove(loc_to_pos(location), loc_to_pos(location) + size)
    end

    # :ditto:
    def remove_leading(range : Range(Int32, Int32), size)
      begin_pos = range.begin
      @rewriter.remove(begin_pos, begin_pos + size)
    end

    # Removes *size* characters from the end of the given range.
    # If *size* is greater than the size of the range, the removed region can
    # overrun the beginning of the range.
    def remove_trailing(location, end_location, size)
      @rewriter.remove(loc_to_pos(end_location) + 1 - size, loc_to_pos(end_location) + 1)
    end

    # :ditto:
    def remove_trailing(range : Range(Int32, Int32), size)
      _, end_pos = range_to_pos(range)
      @rewriter.remove(end_pos - size, end_pos)
    end

    # Converts the given range into the begin and (exclusive) end positions.
    private def range_to_pos(range : Range(Int32, Int32))
      end_pos = range.end
      end_pos += 1 unless range.excludes_end?
      {range.begin, end_pos}
    end

    private def loc_to_pos(location : Crystal::Location | {Int32, Int32})
      if location.is_a?(Crystal::Location)
        line, column = location.line_number, location.column_number
      else
        line, column = location
      end
      # Lines past the last one start at the end of the code
      line_offset = @line_offsets[line - 1]? || @code.size
      line_offset + (column - 1)
    end

    # Replaces the code of the given node with *content*.
    def replace(node : Crystal::ASTNode, content)
      replace(location(node), end_location(node), content)
    end

    # Inserts the given strings before and after the given node.
    def wrap(node : Crystal::ASTNode, insert_before, insert_after)
      wrap(location(node), end_location(node), insert_before, insert_after)
    end

    # Shortcut for `replace(node, "")`
    def remove(node : Crystal::ASTNode)
      remove(location(node), end_location(node))
    end

    # Shortcut for `wrap(node, content, nil)`
    def insert_before(node : Crystal::ASTNode, content)
      insert_before(location(node), content)
    end

    # Shortcut for `wrap(node, nil, content)`
    def insert_after(node : Crystal::ASTNode, content)
      insert_after(end_location(node), content)
    end

    # Removes *size* characters prior to the given node.
    def remove_preceding(node : Crystal::ASTNode, size)
      remove_preceding(location(node), end_location(node), size)
    end

    # Removes *size* characters from the beginning of the given node.
    # If *size* is greater than the size of the node, the removed region can
    # overrun the end of the node.
    def remove_leading(node : Crystal::ASTNode, size)
      remove_leading(location(node), end_location(node), size)
    end

    # Removes *size* characters from the end of the given node.
    # If *size* is greater than the size of the node, the removed region can
    # overrun the beginning of the node.
    def remove_trailing(node : Crystal::ASTNode, size)
      remove_trailing(location(node), end_location(node), size)
    end

    private def location(node : Crystal::ASTNode)
      node.location || raise "Missing location"
    end

    private def end_location(node : Crystal::ASTNode)
      node.end_location || raise "Missing end location"
    end

    # Yields each scheduled change, in the order `#process` applies them.
    #
    # See `Rewriter#each_replacement`.
    def each_replacement(& : Int32, Int32, String ->) : Nil
      @rewriter.each_replacement do |begin_pos, end_pos, replacement|
        yield begin_pos, end_pos, replacement
      end
    end

    # Applies all scheduled changes and returns modified source as a new string.
    def process
      @rewriter.process
    end
  end
end
