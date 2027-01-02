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
        resolved(%(FOO = "foo"), "FOO").should eq %("foo")
      end

      it "returns what an alias stands for" do
        resolved("alias Foo = Bar::Baz", "Foo").should eq "Bar::Baz"
      end

      it "finds a constant of a type by its full name" do
        code = <<-CRYSTAL
          module Foo
            class Bar
              BAZ = 1
            end
          end
          CRYSTAL

        resolved(code, "Foo::Bar::BAZ").should eq "1"
        resolved(code, "::Foo::Bar::BAZ").should eq "1"
      end

      it "finds a constant of a type by a part of its name" do
        code = <<-CRYSTAL
          module Foo
            class Bar
              BAZ = 1
            end
            QUX = 2
          end
          CRYSTAL

        resolved(code, "Bar::BAZ").should eq "1"
        resolved(code, "BAZ").should eq "1"
        resolved(code, "QUX").should eq "2"
      end

      it "doesn't find a constant by a part of its name if there are more of them" do
        code = <<-CRYSTAL
          module Foo
            BAZ = 1
          end

          module Bar
            BAZ = 2
          end
          CRYSTAL

        resolved(code, "BAZ").should eq "BAZ"
        resolved(code, "Bar::BAZ").should eq "2"
      end

      it "doesn't find a constant of a type by a global path to its short name" do
        code = <<-CRYSTAL
          module Foo
            BAR = 1
          end
          CRYSTAL

        resolved(code, "::BAR").should eq "::BAR"
      end

      it "doesn't find a constant of another type" do
        resolved("BAR = 1", "Foo::BAR").should eq "Foo::BAR"
      end

      it "finds a constant assigned by its global path" do
        code = <<-CRYSTAL
          module Foo
            ::BAR = 1

            class ::Baz
              QUX = 2
            end
          end
          CRYSTAL

        resolved(code, "::BAR").should eq "1"
        resolved(code, "::Baz::QUX").should eq "2"
        resolved(code, "::Foo::Baz::QUX").should eq "::Foo::Baz::QUX"
      end

      it "returns the node itself if it's not a known constant" do
        node = as_node("BAR")
        constants("FOO = 1").resolve(node).should be node
      end

      it "returns the node itself if it's not a path" do
        resolved("foo = 1", "foo").should eq "foo"
      end
    end

    describe "#named?" do
      subject = constants <<-CRYSTAL
        alias Client = HTTP::Client
        Clients = Client
        alias WebSocket = ::HTTP::WebSocket
        CRYSTAL

      it "returns true for the name written in full" do
        subject.named?(as_node("HTTP::Client"), "HTTP::Client").should be_true
        subject.named?(as_node("::HTTP::Client"), "HTTP::Client").should be_true
      end

      it "returns true if any of the names matches" do
        subject.named?(as_node("HTTP::Client"), "HTTP::Server", "HTTP::Client").should be_true
        subject.named?(as_node("Client"), "HTTP::Server", "HTTP::Client").should be_true
      end

      it "returns true for an alias" do
        subject.named?(as_node("Client"), "HTTP::Client").should be_true
      end

      it "returns true for an alias of an alias" do
        subject.named?(as_node("Clients"), "HTTP::Client").should be_true
      end

      it "returns true for a path starting with an alias" do
        subject.named?(as_node("Client::Options"), "HTTP::Client::Options").should be_true
      end

      it "replaces the longest part of a path that is an alias" do
        constants = constants <<-CRYSTAL
          alias Foo = Bar
          alias Foo::Baz = Qux
          CRYSTAL

        constants.named?(as_node("Foo::Baz"), "Qux").should be_true
        constants.named?(as_node("Foo::Baz"), "Bar::Baz").should be_false
      end

      it "follows a global alias within a type of the same name" do
        constants = constants <<-CRYSTAL
          alias Foo = ::Bar

          module Baz
            alias Bar = Qux
          end
          CRYSTAL

        constants.named?(as_node("Foo"), "Bar").should be_true
      end

      it "returns false for another path ending the same way" do
        subject.named?(as_node("Other::HTTP::Client"), "HTTP::Client").should be_false
        subject.named?(as_node("Other::Client"), "HTTP::Client").should be_false
      end

      it "returns false for a node that is not a path" do
        subject.named?(as_node("client"), "client").should be_false
        subject.named?(nil, "HTTP::Client").should be_false
      end

      it "returns false if there are no aliases" do
        constants("FOO = 1").named?(as_node("Foo"), "Bar").should be_false
      end

      it "stops following the aliases referring to each other" do
        constants = constants <<-CRYSTAL
          alias Foo = Bar
          alias Bar = Foo
          CRYSTAL

        constants.named?(as_node("Foo"), "Baz").should be_false
      end
    end
  end
end
