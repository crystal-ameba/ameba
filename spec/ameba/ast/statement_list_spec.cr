require "../../spec_helper"

module Ameba::AST
  describe StatementList do
    nodes = as_node(<<-CRYSTAL).as(Crystal::Expressions)
      a = 1
      b(c) if d
      e
      CRYSTAL
    first, second, third = nodes.expressions
    list = StatementList.new(nodes)

    describe "#in_order?" do
      it "is true if the first node belongs to an earlier statement" do
        list.in_order?(first, second).should be_true
        list.in_order?(first, third).should be_true
        list.in_order?(second, third).should be_true
      end

      it "is true for the nodes nested within the statements" do
        list.in_order?(first.as(Crystal::Assign).value, second.as(Crystal::If).then).should be_true
      end

      it "is false if the first node belongs to a later statement" do
        list.in_order?(third, first).should be_false
      end

      it "is false if both nodes belong to the same statement" do
        list.in_order?(second, second.as(Crystal::If).cond).should be_false
      end

      it "is false if any of the nodes doesn't belong to the list" do
        list.in_order?(first, as_node("e")).should be_false
        list.in_order?(as_node("a = 1"), third).should be_false
      end
    end
  end
end
