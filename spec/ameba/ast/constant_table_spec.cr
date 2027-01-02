require "../../spec_helper"

private def constants(code)
  Ameba::AST::ConstantTable.new(as_node(code))
end

private def resolved(code, path)
  constants(code).resolve(as_node(path)).to_s
end

module Ameba::AST
  describe ConstantTable do
    describe "#resolve" do
      it "returns the value of a constant" do
        resolved(%(A = "aes"), "A").should eq %("aes")
        resolved("A = Foo.new(safe: true)", "A").should eq "Foo.new(safe: true)"
      end

      it "returns the last value assigned" do
        resolved("A = 1\nA = 2", "A").should eq "2"
      end

      it "finds a constant of a namespace by its full and its short name" do
        resolved("module M\n  A = 1\nend", "M::A").should eq "1"
        resolved("module M\n  A = 1\nend", "A").should eq "1"
      end

      it "doesn't find a constant of another namespace" do
        resolved("A = 1", "Other::A").should eq "Other::A"
        resolved("module M\n  A = 1\nend", "::A").should eq "::A"
      end

      it "returns the node itself if it's not a known constant" do
        node = as_node("B")
        constants("A = 1").resolve(node).should be node
      end

      it "returns the node itself if it's not a path" do
        resolved("a = 1", "a").should eq "a"
        resolved("A = 1", %("A")).should eq %("A")
      end
    end

    describe "#named?" do
      subject = constants <<-CRYSTAL
        alias Client = HTTP::Client
        Clients = Client
        CRYSTAL

      it "matches the name written in full" do
        subject.named?(as_node("HTTP::Client"), "HTTP::Client").should be_true
        subject.named?(as_node("::HTTP::Client"), "HTTP::Client").should be_true
      end

      it "matches an alias" do
        subject.named?(as_node("Client"), "HTTP::Client").should be_true
      end

      it "matches a constant that holds a path" do
        subject.named?(as_node("Clients"), "HTTP::Client").should be_true
      end

      it "matches a path that starts with an alias" do
        subject.named?(as_node("Client::Options"), "HTTP::Client::Options").should be_true
      end

      it "doesn't match by the last name" do
        subject.named?(as_node("Other::HTTP::Client"), "HTTP::Client").should be_false
        subject.named?(as_node("Other::Client"), "HTTP::Client").should be_false
      end

      it "doesn't match a node that is not a path" do
        subject.named?(as_node("client"), "client").should be_false
        subject.named?(nil, "HTTP::Client").should be_false
      end

      it "stops following the aliases that refer to each other" do
        constants("alias A = B\nalias B = A").named?(as_node("A"), "C").should be_false
      end
    end
  end
end
